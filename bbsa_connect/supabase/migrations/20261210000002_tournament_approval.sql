-- v0.5 club-hosted tournaments, part 3: officers approve, reject and cancel;
-- the host club is told about every officer decision or change.
-- A cancelled tournament keeps its ends_on, so purge_player_ids (which keys on
-- t.ends_on < current_date - 30) clears its player IDs like any other.

create or replace function public.approve_tournament(p_id uuid, p_note text default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  t      public.tournaments;
  v_note text := nullif(trim(coalesce(p_note, '')), '');
begin
  if not public.has_perm('tournaments.manage') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  select * into t from public.tournaments where id = p_id;
  if t.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if t.approval <> 'pending' then
    return jsonb_build_object('ok', false, 'code', 'not_pending');
  end if;
  update public.tournaments
     set approval = 'approved', review_note = v_note,
         reviewed_by = public.my_member_id(), reviewed_at = now()
   where id = p_id;
  if t.host_club_id is not null then
    perform public.notify_club(t.host_club_id, 'Kejohanan diluluskan',
      t.title || ' telah diluluskan oleh BBSA dan kini dibuka untuk pendaftaran.'
        || coalesce(' Nota: ' || v_note, ''), 'tournament', p_id);
  end if;
  return jsonb_build_object('ok', true, 'approval', 'approved');
end;
$$;

create or replace function public.reject_tournament(p_id uuid, p_reason text) returns jsonb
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
  if t.approval <> 'pending' then
    return jsonb_build_object('ok', false, 'code', 'not_pending');
  end if;
  if v_reason is null then
    return jsonb_build_object('ok', false, 'code', 'reason_required');
  end if;
  update public.tournaments
     set approval = 'rejected', review_note = v_reason,
         reviewed_by = public.my_member_id(), reviewed_at = now()
   where id = p_id;
  if t.host_club_id is not null then
    perform public.notify_club(t.host_club_id, 'Kejohanan tidak diluluskan',
      t.title || ' tidak diluluskan. Sebab: ' || v_reason
        || '. Anda boleh membetulkan dan menghantar semula.', 'tournament', p_id);
  end if;
  return jsonb_build_object('ok', true, 'approval', 'rejected');
end;
$$;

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
  if t.status <> 'upcoming' or t.approval <> 'approved' then
    return jsonb_build_object('ok', false, 'code', 'not_cancellable');
  end if;
  update public.tournaments set status = 'cancelled', review_note = v_reason where id = p_id;
  if t.host_club_id is not null then
    perform public.notify_club(t.host_club_id, 'Kejohanan dibatalkan',
      t.title || ' telah dibatalkan oleh BBSA. Sebab: ' || v_reason || '.', 'tournament', p_id);
  end if;
  return jsonb_build_object('ok', true, 'status', 'cancelled');
end;
$$;

create or replace function public.tournament_queue()
returns table (tournament_id uuid, title text, starts_on date, ends_on date, venue text,
               category text, capacity int, registration_closes timestamptz,
               description text, image_url text, host_club_no text, host_name text,
               submitted_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_perm('tournaments.manage') then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return query
    select t.id, t.title, t.starts_on, t.ends_on, t.venue, t.category, t.capacity,
           t.registration_closes, t.description, t.image_url, c.club_no,
           coalesce(c.name, 'BBSA'), t.submitted_at
      from public.tournaments t
      left join public.clubs c on c.id = t.host_club_id
     where t.approval = 'pending'
     order by t.submitted_at nulls first, t.starts_on;
end;
$$;

-- takwim gains host_name and note (the cancellation reason); return type changes.
drop function if exists public.takwim(int);
create function public.takwim(p_year int default null)
returns table (tournament_id uuid, title text, category text, starts_on date, ends_on date,
               venue_short text, status text, winners jsonb, host_name text, note text)
language sql stable security definer set search_path = public as $$
  select t.id, t.title, t.category, t.starts_on, t.ends_on, t.venue_short, t.status,
         case when t.results_published then (
           select jsonb_agg(jsonb_build_object('position', r.position, 'entry_label', r.entry_label)
                            order by r.position, r.entry_label)
             from public.tournament_results r
            where r.tournament_id = t.id and r.position between 1 and 3) end,
         coalesce(c.name, 'BBSA'),
         case when t.status = 'cancelled' then t.review_note end
    from public.tournaments t
    left join public.clubs c on c.id = t.host_club_id
   where t.approval = 'approved'
     and (p_year is null or extract(year from t.starts_on)::int = p_year)
   order by t.starts_on, t.sort;
$$;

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

revoke execute on function public.approve_tournament(uuid, text), public.reject_tournament(uuid, text),
  public.cancel_tournament(uuid, text), public.tournament_queue(), public.takwim(int)
  from public, anon;
grant execute on function public.approve_tournament(uuid, text), public.reject_tournament(uuid, text),
  public.cancel_tournament(uuid, text), public.tournament_queue()
  to authenticated, service_role;
grant execute on function public.takwim(int) to anon, authenticated, service_role;
