-- v0.5 club-hosted tournaments, part 4: the host club runs its own tournament.
--  * entry_list and cancel_entry: officers (tournaments.manage) or the host
--    club while is_host() (aktif or tamat). An officer cancelling an entry of a
--    club tournament tells the host.
--  * save_results: a host path that saves drafts only (never publishes, never
--    touches published results) and tells the officers results are ready.
--  * tournament_results: the host club reads its own tournament's drafts.
--  * terminate_club: the club's pending requests are rejected ('Kelab ditamatkan').
-- is_host is granted to anon (it is false without a login) because RLS policies
-- that call it are evaluated for anon readers too.

grant execute on function public.is_host(uuid) to anon;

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
  if v_host and (t.results_published or p_publish is not null or t.approval <> 'approved') then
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

create or replace function public.terminate_club(p_club_no text, p_reason text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c      public.clubs;
  reason text := nullif(trim(coalesce(p_reason, '')), '');
begin
  if not public.has_perm('members.edit') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  if reason is null then
    return jsonb_build_object('ok', false, 'code', 'reason_required');
  end if;
  select * into c from public.clubs where upper(club_no) = upper(trim(p_club_no)) for update;
  if c.id is null then
    return jsonb_build_object('ok', false, 'code', 'club_not_found');
  end if;
  update public.clubs
     set status = 'terminated', terminated_at = now(), terminated_by = public.my_member_id(),
         terminate_reason = left(reason, 500)
   where id = c.id;
  perform public.notify_club(c.id, 'Keahlian kelab ditamatkan', left(reason, 500), null, null);
  -- Its pending tournament requests die with it; approved ones stay for officers.
  update public.tournaments
     set approval = 'rejected', review_note = 'Kelab ditamatkan',
         reviewed_by = public.my_member_id(), reviewed_at = now()
   where host_club_id = c.id and approval = 'pending';
  return jsonb_build_object('ok', true, 'club_no', c.club_no, 'state', 'ditamatkan');
end;
$$;

drop policy if exists "read published results" on public.tournament_results;
create policy "read published results" on public.tournament_results for select using (
  exists (select 1 from public.tournaments t where t.id = tournament_id and t.results_published)
  or public.has_perm('results.enter')
  or public.is_host(tournament_id));
