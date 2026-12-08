-- v0.4 gallery (customer decisions 2026-12-08): anyone can view and download
-- tournament photos without logging in, albums can be tied to a tournament,
-- and old data is removed to save space:
--   * albums (and their photos) 1 year after the event date;
--   * players' IC / passport numbers 30 days after the tournament ends.
-- The daily Edge Function "retention" does both (see CLUBS_API.md for the
-- pg_cron schedule, set up per environment).

alter table public.gallery_albums
  add column tournament_id uuid references public.tournaments (id) on delete set null;

drop policy if exists "members read albums" on public.gallery_albums;
drop policy if exists "members read photos" on public.gallery_photos;
create policy "public read albums" on public.gallery_albums for select using (true);
create policy "public read photos" on public.gallery_photos for select using (true);
grant select on public.gallery_albums, public.gallery_photos to anon;

-- Album photos: public bucket, so photos load and download without a login.
update storage.buckets set public = true where id = 'albums';
drop policy if exists "members read album photos" on storage.objects;
create policy "public read album photos" on storage.objects for select
  using (bucket_id = 'albums');

-- Albums whose event was more than a year ago, with every storage path they use.
create or replace function public.expired_albums()
returns table (album_id uuid, paths text[])
language sql stable security definer set search_path = public as $$
  select a.id,
         array_remove(array_agg(distinct p.path) || array[a.cover_path], null)
    from public.gallery_albums a
    left join public.gallery_photos p on p.album_id = a.id
   where a.event_date < current_date - interval '1 year'
   group by a.id, a.cover_path;
$$;

-- Clears players' ID numbers 30 days after their tournament ends.
create or replace function public.purge_player_ids()
returns int
language plpgsql security definer set search_path = public as $$
declare
  n int;
begin
  update public.entry_players ep set id_no = null
    from public.tournaments t
   where t.id = ep.tournament_id and ep.id_no is not null
     and t.ends_on < current_date - 30;
  get diagnostics n = row_count;
  return n;
end;
$$;

revoke execute on function public.expired_albums(), public.purge_player_ids()
  from public, anon, authenticated;
grant execute on function public.expired_albums(), public.purge_player_ids() to service_role;
