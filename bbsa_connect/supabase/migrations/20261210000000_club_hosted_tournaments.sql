-- v0.5 club-hosted tournaments (customer SOP 2026-12-08: a club asks BBSA's
-- approval by official letter; once approved, an officer enters the tournament
-- in the app and picks the host club). Clubs never write tournaments.
--  * host_club_id: the hosting club, null for BBSA. ON DELETE RESTRICT: a club
--    that hosts tournaments cannot be deleted (use Tamatkan).
--  * status 'cancelled' with cancel_reason, set by cancel_tournament.
--  * The host club runs its tournament while aktif or tamat: entry list with
--    IDs, cancel entries, draft results. Only officers publish.
--  * The host is told when an officer changes, cancels or deletes its
--    tournament, cancels one of its entries or publishes its results.

alter table public.tournaments
  add column host_club_id  uuid references public.clubs(id) on delete restrict,
  add column cancel_reason text;
create index tournaments_host_club on public.tournaments (host_club_id) where host_club_id is not null;

alter table public.tournaments drop constraint if exists tournaments_status_check;
alter table public.tournaments add constraint tournaments_status_check
  check (status in ('upcoming', 'completed', 'cancelled'));

-- True when the caller's club hosts this tournament and is still in good
-- standing: aktif, or tamat (fee just expired). A terminated club has no rights.
-- Granted to anon too (false without a login): RLS policies call it.
create or replace function public.is_host(p_tournament uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.tournaments t
      join public.clubs c on c.id = t.host_club_id
     where t.id = p_tournament
       and c.user_id = auth.uid()
       and public.club_state(c) in ('aktif', 'tamat'));
$$;
revoke execute on function public.is_host(uuid) from public;
grant execute on function public.is_host(uuid) to anon, authenticated, service_role;

-- Officers who manage tournaments get one notification each.
create or replace function public.notify_tournament_officers(p_title text, p_body text, p_id uuid)
returns void
language plpgsql security definer set search_path = public as $$
declare
  r uuid;
begin
  for r in select x from public.members_with_perm('tournaments.manage') x loop
    perform public.notify_member(r, p_title, p_body, 'tournament', p_id);
  end loop;
end;
$$;

create or replace function public.gallery_path(p_url text) returns text
language sql immutable as $$
  select substring(p_url from '/object/public/gallery/(.*)$');
$$;

-- The path inside the gallery bucket of one of its public URLs.
create or replace function public.gallery_path(p_url text) returns text
language sql immutable as $$
  select substring(p_url from '/object/public/gallery/(.*)$');
$$;
revoke execute on function public.notify_tournament_officers(text, text, uuid), public.gallery_path(text)
  from public, anon, authenticated;

create or replace function public.cancel_tournament(p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  t        public.tournaments;
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
begin
  if not public.has_perm('tournaments.manage') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  select * into t from public.tournaments where id = p_id;
  if t.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if v_reason is null then
    return jsonb_build_object('ok', false, 'code', 'reason_required');
  end if;
  if t.status <> 'upcoming' then
    return jsonb_build_object('ok', false, 'code', 'not_cancellable');
  end if;
  update public.tournaments set status = 'cancelled', cancel_reason = left(v_reason, 500)
   where id = p_id;
  if t.host_club_id is not null then
    perform public.notify_club(t.host_club_id, 'Kejohanan dibatalkan',
      t.title || ' telah dibatalkan oleh BBSA. Sebab: ' || left(v_reason, 500) || '.',
      'tournament', p_id);
  end if;
  return jsonb_build_object('ok', true, 'status', 'cancelled');
end;
$$;
revoke execute on function public.cancel_tournament(uuid, text) from public, anon;
grant execute on function public.cancel_tournament(uuid, text) to authenticated, service_role;

-- takwim gains host_name, note (the cancellation reason) and album_id (the
-- newest public photo album linked to the tournament); return type changes.
drop function if exists public.takwim(int);
create function public.takwim(p_year int default null)
returns table (tournament_id uuid, title text, category text, starts_on date, ends_on date,
               venue_short text, status text, winners jsonb, host_name text, note text,
               album_id uuid)
language sql stable security definer set search_path = public as $$
  select t.id, t.title, t.category, t.starts_on, t.ends_on, t.venue_short, t.status,
         case when t.results_published then (
           select jsonb_agg(jsonb_build_object('position', r.position, 'entry_label', r.entry_label)
                            order by r.position, r.entry_label)
             from public.tournament_results r
            where r.tournament_id = t.id and r.position between 1 and 3) end,
         coalesce(c.name, 'BBSA'),
         case when t.status = 'cancelled' then t.cancel_reason end,
         (select a.id from public.gallery_albums a
           where a.tournament_id = t.id
           order by a.event_date desc nulls last, a.id limit 1)
    from public.tournaments t
    left join public.clubs c on c.id = t.host_club_id
   where p_year is null or extract(year from t.starts_on)::int = p_year
   order by t.starts_on, t.sort;
$$;
revoke execute on function public.takwim(int) from public;
grant execute on function public.takwim(int) to anon, authenticated, service_role;

-- Tell the host club when an officer changes or deletes its tournament.
-- Club RPCs run as the club, which has no tournaments.manage, so they never fire it.
create or replace function public.notify_host_on_officer_change() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if old.host_club_id is not null and public.has_perm('tournaments.manage') then
      perform public.notify_club(old.host_club_id, 'Kejohanan dipadam',
        old.title || ' telah dipadam oleh BBSA.', null, null);
    end if;
    return old;
  end if;
  if new.host_club_id is null or not public.has_perm('tournaments.manage') then
    return new;
  end if;
  if new.starts_on is distinct from old.starts_on or new.ends_on is distinct from old.ends_on
     or new.venue is distinct from old.venue or new.category is distinct from old.category
     or new.capacity is distinct from old.capacity then
    perform public.notify_club(new.host_club_id, 'Butiran kejohanan dikemas kini',
      'BBSA telah mengemas kini butiran ' || new.title || ' ('
        || to_char(new.starts_on, 'DD/MM/YYYY') || ', ' || new.venue_short || ').',
      'tournament', new.id);
  end if;
  if new.results_published and not old.results_published then
    perform public.notify_club(new.host_club_id, 'Keputusan diterbitkan',
      'Keputusan ' || new.title || ' telah diterbitkan di Takwim.', 'tournament', new.id);
  end if;
  return new;
end;
$$;
revoke execute on function public.notify_host_on_officer_change() from public, anon, authenticated;
drop trigger if exists tournaments_notify_host on public.tournaments;
create trigger tournaments_notify_host after update or delete on public.tournaments
  for each row execute function public.notify_host_on_officer_change();

-- The host club runs its tournament; officers keep full rights.
create or replace function public.entry_list(p_tournament_id uuid)
returns table (entry_id uuid, team_name text, contact_phone text, status text,
               created_at timestamptz, club_no text, check_on_site boolean, players jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.has_perm('tournaments.manage') or public.is_host(p_tournament_id)) then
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
  e       public.tournament_entries;
  t       public.tournaments;
  officer boolean := public.has_perm('tournaments.manage');
begin
  select * into e from public.tournament_entries where id = p_entry_id;
  if not officer and (e.id is null or not public.is_host(e.tournament_id)) then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  if e.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  update public.tournament_entries set status = 'cancelled'
   where id = p_entry_id returning * into e;
  select * into t from public.tournaments where id = e.tournament_id;
  if officer and t.host_club_id is not null then
    perform public.notify_club(t.host_club_id, 'Penyertaan dibatalkan oleh BBSA',
      'Pasukan ' || e.team_name || ' dalam ' || t.title || ' telah dibatalkan oleh BBSA.',
      'tournament', t.id);
  end if;
  return jsonb_build_object('ok', true, 'entry_id', e.id, 'status', e.status);
end;
$$;

create or replace function public.save_results(p_tournament_id uuid, p_rows jsonb,
                                               p_publish boolean default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  t        public.tournaments;
  r        jsonb;
  n        text;
  ids      uuid[];
  pos      int;
  label    text;
  seen     text[] := '{}';
  key      text;
  saved    int := 0;
  v_host   boolean;
begin
  v_host := not public.has_perm('results.enter') and public.is_host(p_tournament_id);
  if not public.has_perm('results.enter') and not v_host then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  select * into t from public.tournaments where id = p_tournament_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  -- The host club saves drafts only: never publishes, never edits published results.
  if v_host and (t.results_published or p_publish is not null) then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  if (t.results_published or p_publish is not null)
     and not public.has_perm('results.publish') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    return jsonb_build_object('ok', false, 'code', 'bad_rows');
  end if;

  -- Validate everything before writing.
  for r in select * from jsonb_array_elements(p_rows) loop
    pos := (r ->> 'position')::int;
    label := trim(coalesce(r ->> 'entry_label', ''));
    if pos is null or pos < 1 or pos > 64 then
      return jsonb_build_object('ok', false, 'code', 'bad_position', 'position', r ->> 'position');
    end if;
    if label = '' then
      return jsonb_build_object('ok', false, 'code', 'label_required', 'position', pos);
    end if;
    key := pos || '|' || lower(label);
    if key = any (seen) then
      return jsonb_build_object('ok', false, 'code', 'duplicate_result', 'position', pos,
                                'entry_label', label);
    end if;
    seen := seen || key;
    for n in select upper(trim(x)) from jsonb_array_elements_text(coalesce(r -> 'member_nos', '[]')) x
             where trim(x) <> '' loop
      if not exists (select 1 from public.members where member_no = n) then
        return jsonb_build_object('ok', false, 'code', 'member_not_found', 'member_no', n);
      end if;
    end loop;
  end loop;

  delete from public.tournament_results where tournament_id = p_tournament_id;

  for r in select * from jsonb_array_elements(p_rows) loop
    select coalesce(array_agg(distinct m), '{}') into ids from (
      select mm.id as m from public.members mm
        where mm.member_no in (select upper(trim(x))
                               from jsonb_array_elements_text(coalesce(r -> 'member_nos', '[]')) x)
      union
      select mm.id from public.members mm
        where mm.id::text in (select x from jsonb_array_elements_text(coalesce(r -> 'member_ids', '[]')) x)
    ) s;
    insert into public.tournament_results (tournament_id, position, entry_label, member_ids)
    values (p_tournament_id, (r ->> 'position')::int, trim(r ->> 'entry_label'), ids);
    saved := saved + 1;
  end loop;

  if p_publish is not null then
    update public.tournaments
       set results_published = p_publish,
           status = case when p_publish then 'completed' else status end
     where id = p_tournament_id;
  end if;

  if v_host then
    perform public.notify_tournament_officers('Keputusan ' || t.title || ' sedia untuk diterbitkan',
      'Kelab penganjur telah memasukkan keputusan ' || t.title
        || '. Sila semak dan terbitkan di Urus Kejohanan.', p_tournament_id);
  end if;

  return jsonb_build_object('ok', true, 'saved', saved,
                            'published', coalesce(p_publish, t.results_published));
end;
$$;

drop policy if exists "read published results" on public.tournament_results;
create policy "read published results" on public.tournament_results for select using (
  exists (select 1 from public.tournaments t where t.id = tournament_id and t.results_published)
  or public.has_perm('results.enter')
  or public.is_host(tournament_id));
