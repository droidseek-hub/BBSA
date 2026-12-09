-- v0.5.1: notices for every club and officer when a new announcement or
-- tournament is published, an officer dashboard summary, and broadcast
-- notices hidden from the public (no login).

-- ------------------------------------------------- who reads broadcasts
-- A broadcast (no member, no club) is for signed-in clubs and officers only.
drop policy if exists "own notifications" on public.notifications;
create policy "own notifications" on public.notifications for select using (
  (member_id is null and club_id is null
     and (public.my_member_id() is not null or public.my_club_id() is not null))
  or member_id = public.my_member_id()
  or club_id = public.my_club_id());

-- ------------------------------------------------------ broadcast notices
create or replace function public.broadcast_new_item() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'announcements' then
    insert into public.notifications (title, body, link_type, link_id)
    values ('Pengumuman baharu', left(new.title, 200), 'announcement', new.id);
  elsif new.status = 'upcoming' then
    insert into public.notifications (title, body, link_type, link_id)
    values (left('Kejohanan baharu: ' || new.title, 200),
            to_char(new.starts_on, 'DD/MM/YYYY') || coalesce(', ' || new.venue_short, ''),
            'tournament', new.id);
  end if;
  return new;
end;
$$;

-- Removes the broadcast of a deleted announcement or tournament, so the bell
-- never links to something that is gone.
create or replace function public.drop_item_broadcast() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  delete from public.notifications
   where member_id is null and club_id is null
     and link_id = old.id
     and link_type = case tg_table_name when 'announcements' then 'announcement' else 'tournament' end;
  return old;
end;
$$;
revoke execute on function public.broadcast_new_item(), public.drop_item_broadcast()
  from public, anon, authenticated;

drop trigger if exists announcements_broadcast on public.announcements;
create trigger announcements_broadcast after insert on public.announcements
  for each row execute function public.broadcast_new_item();
drop trigger if exists announcements_drop_broadcast on public.announcements;
create trigger announcements_drop_broadcast after delete on public.announcements
  for each row execute function public.drop_item_broadcast();
drop trigger if exists tournaments_broadcast on public.tournaments;
create trigger tournaments_broadcast after insert on public.tournaments
  for each row execute function public.broadcast_new_item();
drop trigger if exists tournaments_drop_broadcast on public.tournaments;
create trigger tournaments_drop_broadcast after delete on public.tournaments
  for each row execute function public.drop_item_broadcast();

-- ------------------------------------------------------ officer dashboard
-- Summary for the officers' home: confirmed teams in upcoming tournaments,
-- the upcoming tournaments with their team counts, and confirmed entries per
-- month for the last 6 months (oldest first, months with none included).
create or replace function public.officer_dashboard() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  this_month date := date_trunc('month', (now() at time zone 'Asia/Kuching'))::date;
begin
  if not public.has_perm('tournaments.manage') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  return jsonb_build_object(
    'ok', true,
    'total_entries', (select count(*) from public.tournament_entries e
                        join public.tournaments t on t.id = e.tournament_id
                       where e.status = 'confirmed' and t.status = 'upcoming'),
    'active_tournaments', (select count(*) from public.tournaments where status = 'upcoming'),
    'tournaments', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', t.id, 'title', t.title, 'category', t.category,
               'starts_on', t.starts_on, 'ends_on', t.ends_on,
               'entries', (select count(*) from public.tournament_entries e
                            where e.tournament_id = t.id and e.status = 'confirmed'))
             order by t.starts_on, t.id)
        from public.tournaments t where t.status = 'upcoming'), '[]'::jsonb),
    'trend', (
      select jsonb_agg(jsonb_build_object(
               'month', to_char(m, 'YYYY-MM'),
               'entries', (select count(*) from public.tournament_entries e
                            where e.status = 'confirmed'
                              and (e.created_at at time zone 'Asia/Kuching') >= m
                              and (e.created_at at time zone 'Asia/Kuching') < m + interval '1 month'))
             order by m)
        from generate_series(this_month - interval '5 months', this_month, interval '1 month') m));
end;
$$;
revoke execute on function public.officer_dashboard() from public, anon;
grant execute on function public.officer_dashboard() to authenticated;
