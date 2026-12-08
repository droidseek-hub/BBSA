-- v0.4 tournaments (customer decisions 2026-12-08).
--
-- Every tournament has one of seven categories; the public registers a team
-- WITHOUT logging in. Players give a MyKad (age and gender read from it) or,
-- for players from abroad (Brunei, Thailand, Indonesia...), a passport or
-- other ID with country, gender and birth year typed in; officers check those
-- at the venue. The public sees team and player names only, never IDs.
--
--   category        players  rule
--   beregu          2        -
--   triple          3        -
--   triple_mix      3        2 men + 1 woman, or 2 women + 1 man
--   veteran         2        both 45+
--   triple_veteran  3        all 45+
--   veteran_mix     3        exactly one 45+, the other two under 45
--   wanita          2        both women
--
-- 45+ means: tournament year - birth year >= 45 (counted by year).

alter table public.tournaments add column category text
  check (category in ('beregu', 'triple', 'triple_mix', 'veteran', 'triple_veteran',
                      'veteran_mix', 'wanita'));

create or replace function public.category_size(c text) returns int
language sql immutable as $$
  select case when c in ('beregu', 'veteran', 'wanita') then 2
              when c in ('triple', 'triple_mix', 'triple_veteran', 'veteran_mix') then 3 end;
$$;

-- The category decides team size, format and gender for older readers.
create or replace function public.tournaments_category_fields() returns trigger
language plpgsql as $$
begin
  if new.category is not null then
    new.team_size := public.category_size(new.category);
    new.format := 'beregu';
    new.gender := case when new.category = 'wanita' then 'W' else 'any' end;
    new.active_member_only := false;
  end if;
  return new;
end;
$$;
create trigger tournaments_category_fields before insert or update of category on public.tournaments
  for each row execute function public.tournaments_category_fields();

create table public.tournament_entries (
  id             uuid primary key default gen_random_uuid(),
  tournament_id  uuid not null references public.tournaments (id) on delete cascade,
  team_name      text not null,
  contact_phone  text not null,
  club_id        uuid references public.clubs (id) on delete set null,
  status         text not null default 'confirmed' check (status in ('confirmed', 'cancelled')),
  created_at     timestamptz not null default now()
);
create index tournament_entries_tournament on public.tournament_entries (tournament_id);

create table public.entry_players (
  entry_id       uuid not null references public.tournament_entries (id) on delete cascade,
  tournament_id  uuid not null references public.tournaments (id) on delete cascade,
  ord            int not null,
  full_name      text not null,
  id_type        text not null check (id_type in ('mykad', 'other')),
  id_no          text,                       -- cleared 30 days after the tournament
  country        text not null default 'Malaysia',
  birth_year     int not null,
  gender         text not null check (gender in ('L', 'W')),
  primary key (entry_id, ord)
);
create index entry_players_tournament_id on public.entry_players (tournament_id, id_no);

alter table public.tournament_entries enable row level security;
alter table public.entry_players enable row level security;
create policy "officers read entries" on public.tournament_entries for select
  using (public.has_perm('tournaments.manage'));
create policy "officers read players" on public.entry_players for select
  using (public.has_perm('tournaments.manage'));
revoke insert, update, delete on public.tournament_entries, public.entry_players from anon, authenticated;
revoke select on public.tournament_entries, public.entry_players from anon;

-- Public registration. Returns {ok, entry_id} or {ok:false, code, ...}.
create or replace function public.register_entry(p_tournament_id uuid, p_team_name text,
                                                 p_contact_phone text, p_players jsonb)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  t        public.tournaments;
  v_team   text := nullif(regexp_replace(trim(coalesce(p_team_name, '')), '\s+', ' ', 'g'), '');
  v_phone  text := regexp_replace(coalesce(p_contact_phone, ''), '\D', '', 'g');
  v_size   int;
  i        int;
  pl       jsonb;
  v_name   text;
  v_type   text;
  v_id     text;
  v_cty    text;
  v_gender text;
  v_by     int;
  yy       int;
  this_yy  int := extract(year from current_date)::int % 100;
  names    text[] := '{}';
  types    text[] := '{}';
  ids      text[] := '{}';
  ctys     text[] := '{}';
  genders  text[] := '{}';
  years    int[]  := '{}';
  t_year   int;
  n45      int;
  nw       int;
  v_entry  uuid;
begin
  select * into t from public.tournaments where id = p_tournament_id;
  if t.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if t.category is null then
    return jsonb_build_object('ok', false, 'code', 'no_category');
  end if;
  if t.status <> 'upcoming' or t.starts_on < current_date
     or (t.registration_opens is not null and now() < t.registration_opens)
     or (t.registration_closes is not null and now() > t.registration_closes) then
    return jsonb_build_object('ok', false, 'code', 'closed');
  end if;
  if v_team is null then
    return jsonb_build_object('ok', false, 'code', 'team_name_required');
  end if;
  if length(v_phone) < 8 then
    return jsonb_build_object('ok', false, 'code', 'phone_required');
  end if;
  v_size := public.category_size(t.category);
  if p_players is null or jsonb_typeof(p_players) <> 'array'
     or jsonb_array_length(p_players) <> v_size then
    return jsonb_build_object('ok', false, 'code', 'team_size', 'team_size', v_size);
  end if;

  -- One registration at a time per tournament (duplicates and capacity).
  perform pg_advisory_xact_lock(hashtextextended(p_tournament_id::text, 0));

  for i in 0 .. v_size - 1 loop
    pl := p_players -> i;
    v_name := nullif(regexp_replace(trim(coalesce(pl ->> 'full_name', '')), '\s+', ' ', 'g'), '');
    if v_name is null then
      return jsonb_build_object('ok', false, 'code', 'name_required', 'index', i);
    end if;
    v_type := coalesce(nullif(pl ->> 'id_type', ''), 'mykad');
    if v_type = 'mykad' then
      v_id := regexp_replace(coalesce(pl ->> 'id_no', ''), '[\s-]', '', 'g');
      if v_id !~ '^\d{12}$' or substr(v_id, 3, 2)::int not between 1 and 12
         or substr(v_id, 5, 2)::int not between 1 and 31 then
        return jsonb_build_object('ok', false, 'code', 'bad_id', 'index', i);
      end if;
      yy := substr(v_id, 1, 2)::int;
      v_by := case when yy > this_yy then 1900 + yy else 2000 + yy end;
      v_gender := case when substr(v_id, 12, 1)::int % 2 = 1 then 'L' else 'W' end;
      v_cty := 'Malaysia';
    elsif v_type = 'other' then
      v_id := upper(regexp_replace(coalesce(pl ->> 'id_no', ''), '\s', '', 'g'));
      if v_id !~ '^[A-Z0-9-]{4,20}$' then
        return jsonb_build_object('ok', false, 'code', 'bad_id', 'index', i);
      end if;
      v_cty := nullif(regexp_replace(trim(coalesce(pl ->> 'country', '')), '\s+', ' ', 'g'), '');
      if v_cty is null then
        return jsonb_build_object('ok', false, 'code', 'country_required', 'index', i);
      end if;
      v_by := case when coalesce(pl ->> 'birth_year', '') ~ '^\d{4}$'
                   then (pl ->> 'birth_year')::int end;
      if v_by is null or v_by < 1900 or v_by > extract(year from current_date)::int then
        return jsonb_build_object('ok', false, 'code', 'bad_birth_year', 'index', i);
      end if;
      v_gender := upper(coalesce(pl ->> 'gender', ''));
      if v_gender not in ('L', 'W') then
        return jsonb_build_object('ok', false, 'code', 'bad_gender', 'index', i);
      end if;
    else
      return jsonb_build_object('ok', false, 'code', 'bad_id', 'index', i);
    end if;
    if v_id = any (ids) or exists (
         select 1 from public.entry_players ep
           join public.tournament_entries e on e.id = ep.entry_id
          where ep.tournament_id = t.id and e.status = 'confirmed' and ep.id_no = v_id) then
      return jsonb_build_object('ok', false, 'code', 'duplicate_player', 'index', i);
    end if;
    names := names || v_name; types := types || v_type; ids := ids || v_id;
    ctys := ctys || v_cty; genders := genders || v_gender; years := years || v_by;
  end loop;

  t_year := extract(year from t.starts_on)::int;
  select count(*) filter (where t_year - y >= 45) into n45 from unnest(years) y;
  select count(*) filter (where g = 'W') into nw from unnest(genders) g;
  if t.category in ('veteran', 'triple_veteran') and n45 <> v_size then
    return jsonb_build_object('ok', false, 'code', 'category_rule', 'rule', 'veteran_age');
  elsif t.category = 'veteran_mix' and n45 <> 1 then
    return jsonb_build_object('ok', false, 'code', 'category_rule', 'rule', 'veteran_mix');
  elsif t.category = 'triple_mix' and nw not in (1, 2) then
    return jsonb_build_object('ok', false, 'code', 'category_rule', 'rule', 'mix_gender');
  elsif t.category = 'wanita' and nw <> v_size then
    return jsonb_build_object('ok', false, 'code', 'category_rule', 'rule', 'wanita_only');
  end if;

  if t.capacity is not null and (select count(*) from public.tournament_entries
                                  where tournament_id = t.id and status = 'confirmed') >= t.capacity then
    return jsonb_build_object('ok', false, 'code', 'full');
  end if;

  insert into public.tournament_entries (tournament_id, team_name, contact_phone, club_id)
  values (t.id, left(v_team, 80), v_phone, public.my_club_id())
  returning id into v_entry;
  insert into public.entry_players (entry_id, tournament_id, ord, full_name, id_type, id_no,
                                    country, birth_year, gender)
  select v_entry, t.id, k, left(names[k], 120), types[k], ids[k], left(ctys[k], 60), years[k], genders[k]
    from generate_subscripts(names, 1) k;
  return jsonb_build_object('ok', true, 'entry_id', v_entry);
end;
$$;

-- Public list: team and player names only.
create or replace function public.public_entries(p_tournament_id uuid)
returns table (entry_id uuid, team_name text, players text[])
language sql stable security definer set search_path = public as $$
  select e.id, e.team_name, array_agg(p.full_name order by p.ord)
    from public.tournament_entries e
    join public.entry_players p on p.entry_id = e.id
   where e.tournament_id = p_tournament_id and e.status = 'confirmed'
   group by e.id, e.team_name, e.created_at
   order by e.created_at;
$$;

-- Officers: full list with IDs; players with a non-MyKad ID are checked on site.
create or replace function public.entry_list(p_tournament_id uuid)
returns table (entry_id uuid, team_name text, contact_phone text, status text,
               created_at timestamptz, club_no text, check_on_site boolean, players jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_perm('tournaments.manage') then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return query
    select e.id, e.team_name, e.contact_phone, e.status, e.created_at, c.club_no,
           bool_or(p.id_type = 'other'),
           jsonb_agg(jsonb_build_object('full_name', p.full_name, 'id_type', p.id_type,
                     'id_no', p.id_no, 'country', p.country, 'birth_year', p.birth_year,
                     'gender', p.gender, 'check_on_site', p.id_type = 'other') order by p.ord)
      from public.tournament_entries e
      join public.entry_players p on p.entry_id = e.id
      left join public.clubs c on c.id = e.club_id
     where e.tournament_id = p_tournament_id
     group by e.id, c.club_no
     order by e.status, e.created_at;
end;
$$;

create or replace function public.cancel_entry(p_entry_id uuid)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  e public.tournament_entries;
begin
  if not public.has_perm('tournaments.manage') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  update public.tournament_entries set status = 'cancelled'
   where id = p_entry_id returning * into e;
  if e.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  return jsonb_build_object('ok', true, 'entry_id', e.id, 'status', e.status);
end;
$$;

-- Takwim: booked dates of upcoming tournaments and the winners (top 3) of
-- finished ones. Public.
create or replace function public.takwim(p_year int default null)
returns table (tournament_id uuid, title text, category text, starts_on date, ends_on date,
               venue_short text, status text, winners jsonb)
language sql stable security definer set search_path = public as $$
  select t.id, t.title, t.category, t.starts_on, t.ends_on, t.venue_short, t.status,
         case when t.results_published then (
           select jsonb_agg(jsonb_build_object('position', r.position, 'entry_label', r.entry_label)
                            order by r.position, r.entry_label)
             from public.tournament_results r
            where r.tournament_id = t.id and r.position between 1 and 3) end
    from public.tournaments t
   where p_year is null or extract(year from t.starts_on)::int = p_year
   order by t.starts_on, t.sort;
$$;

revoke execute on function public.register_for_tournament(uuid, text, text[]) from public, anon, authenticated;
revoke execute on function public.register_entry(uuid, text, text, jsonb), public.public_entries(uuid),
  public.entry_list(uuid), public.cancel_entry(uuid), public.takwim(int) from public;
grant execute on function public.register_entry(uuid, text, text, jsonb), public.public_entries(uuid),
  public.takwim(int) to anon, authenticated, service_role;
grant execute on function public.entry_list(uuid), public.cancel_entry(uuid) to authenticated, service_role;
