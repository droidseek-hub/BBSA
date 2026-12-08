-- v0.5 club-hosted tournaments, part 1: host club, approval state, cancelled status.
-- Nothing that is not approved reaches the public:
--  * the tournaments select policy shows unapproved rows only to officers
--    (tournaments.manage) and to the host club;
--  * the security-definer functions takwim, public_entries and register_entry
--    filter approval explicitly, because they bypass RLS.
-- Existing rows and officer-created rows are approved through the column default.
-- Clubs never insert through REST: submit_tournament sets 'pending' explicitly.

alter table public.tournaments
  add column host_club_id uuid references public.clubs(id) on delete restrict,
  add column approval     text not null default 'approved'
                          check (approval in ('pending', 'approved', 'rejected')),
  add column review_note  text,
  add column reviewed_by  uuid references public.members(id) on delete set null,
  add column reviewed_at  timestamptz,
  add column submitted_at timestamptz;
create index tournaments_host_club on public.tournaments (host_club_id) where host_club_id is not null;

alter table public.tournaments drop constraint if exists tournaments_status_check;
alter table public.tournaments add constraint tournaments_status_check
  check (status in ('upcoming', 'completed', 'cancelled'));

-- True when the caller's club hosts this tournament and is still in good
-- standing: aktif, or tamat (fee just expired). A terminated club has no rights.
create or replace function public.is_host(p_tournament uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.tournaments t
      join public.clubs c on c.id = t.host_club_id
     where t.id = p_tournament
       and c.user_id = auth.uid()
       and public.club_state(c) in ('aktif', 'tamat'));
$$;
revoke execute on function public.is_host(uuid) from public, anon;
grant execute on function public.is_host(uuid) to authenticated, service_role;

drop policy if exists "read tournaments" on public.tournaments;
create policy "read tournaments" on public.tournaments for select using (
  approval = 'approved'
  or public.has_perm('tournaments.manage')
  or host_club_id = public.my_club_id());

create or replace function public.public_entries(p_tournament_id uuid)
returns table (entry_id uuid, team_name text, players text[])
language sql stable security definer set search_path = public as $$
  select e.id, e.team_name, array_agg(p.full_name order by p.ord)
    from public.tournament_entries e
    join public.tournaments t on t.id = e.tournament_id and t.approval = 'approved'
    join public.entry_players p on p.entry_id = e.id
   where e.tournament_id = p_tournament_id and e.status = 'confirmed'
   group by e.id, e.team_name, e.created_at
   order by e.created_at;
$$;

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
   where t.approval = 'approved'
     and (p_year is null or extract(year from t.starts_on)::int = p_year)
   order by t.starts_on, t.sort;
$$;

-- register_entry: an unapproved tournament is treated as missing (not_found);
-- a cancelled one already gives 'closed' through the status check.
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
  if t.id is null or t.approval <> 'approved' then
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
      -- Letters and digits only, so 'A 987-6543' and 'A9876543' are one ID.
      v_id := upper(regexp_replace(coalesce(pl ->> 'id_no', ''), '[^A-Za-z0-9]', '', 'g'));
      if v_id !~ '^[A-Z0-9]{4,20}$' then
        return jsonb_build_object('ok', false, 'code', 'bad_id', 'index', i);
      end if;
      v_cty := nullif(regexp_replace(trim(coalesce(pl ->> 'country', '')), '\s+', ' ', 'g'), '');
      if v_cty is null then
        return jsonb_build_object('ok', false, 'code', 'country_required', 'index', i);
      end if;
      -- Malaysians register with MyKad, so age and gender come from the IC.
      if v_id ~ '^\d{12}$' or lower(v_cty) in ('malaysia', 'my') then
        return jsonb_build_object('ok', false, 'code', 'use_mykad', 'index', i);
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
