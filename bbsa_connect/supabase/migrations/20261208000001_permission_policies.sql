-- Row-level security by permission (has_perm) instead of "is committee".
-- Gallery albums and photos become members-only; album photos move to the
-- private "albums" bucket and are served through signed URLs.

-- ------------------------------------------------------------ members
drop policy if exists "own member row" on public.members;
drop policy if exists "committee manages members" on public.members;
create policy "own member row" on public.members
  for select using (user_id = auth.uid() or public.has_perm('members.view'));
create policy "delete members" on public.members
  for delete using (public.has_perm('members.delete'));
-- Members still update only their photo ("own photo" policy + column grant).
-- Staff edits go through update_member / assign_position / set_member_role
-- and the members-admin function.

-- ------------------------------------------------------- applications
drop policy if exists "committee reviews" on public.applications;
create policy "review applications" on public.applications
  for select using (public.has_perm('applications.review'));

-- -------------------------------------------------------- tournaments
drop policy if exists "committee tournaments" on public.tournaments;
create policy "insert tournaments" on public.tournaments
  for insert with check (public.has_perm('tournaments.manage'));
create policy "update tournaments" on public.tournaments
  for update using (public.has_perm('tournaments.manage'))
  with check (public.has_perm('tournaments.manage'));
create policy "delete tournaments" on public.tournaments
  for delete using (public.has_perm('tournaments.manage'));

-- Publishing (or un-publishing) results moves rankings: results.publish only.
create or replace function public.guard_results_publish() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null
     and new.results_published is distinct from old.results_published
     and not public.has_perm('results.publish') then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return new;
end;
$$;
create trigger tournaments_guard_publish
  before update of results_published on public.tournaments
  for each row execute function public.guard_results_publish();

drop policy if exists "own registrations" on public.registrations;
create policy "own registrations" on public.registrations
  for select using (captain_id = public.my_member_id() or public.has_perm('tournaments.manage')
    or exists (select 1 from public.registration_members rm
               where rm.registration_id = registrations.id
                 and rm.member_id = public.my_member_id()));
drop policy if exists "own registration members" on public.registration_members;
create policy "own registration members" on public.registration_members
  for select using (member_id = public.my_member_id() or public.has_perm('tournaments.manage'));

-- ------------------------------------------------- results and ranking
drop policy if exists "committee points" on public.points_rules;
create policy "edit points" on public.points_rules
  for all using (public.has_perm('rankings.adjust'))
  with check (public.has_perm('rankings.adjust'));

drop policy if exists "read published results" on public.tournament_results;
drop policy if exists "committee results" on public.tournament_results;
create policy "read published results" on public.tournament_results for select using (
  exists (select 1 from public.tournaments t where t.id = tournament_id and t.results_published)
  or public.has_perm('results.enter'));
create policy "enter results" on public.tournament_results
  for all using (public.has_perm('results.enter'))
  with check (public.has_perm('results.enter'));

-- Results of a published tournament count in rankings: only results.publish
-- may change them (un-publish first, or have a publisher edit).
create or replace function public.guard_published_results() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  t_id uuid := coalesce(new.tournament_id, old.tournament_id);
begin
  if auth.uid() is not null
     and exists (select 1 from public.tournaments where id = t_id and results_published)
     and not public.has_perm('results.publish') then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return coalesce(new, old);
end;
$$;
create trigger tournament_results_guard
  before insert or update or delete on public.tournament_results
  for each row execute function public.guard_published_results();

drop policy if exists "committee adjustments" on public.ranking_adjustments;
create policy "adjust rankings" on public.ranking_adjustments
  for all using (public.has_perm('rankings.adjust'))
  with check (public.has_perm('rankings.adjust'));

-- ------------------------------------------------------------- fees
create policy "edit fee" on public.fee_settings
  for update using (public.has_perm('fees.settings'))
  with check (public.has_perm('fees.settings'));
drop policy if exists "own payments" on public.payments;
create policy "own payments" on public.payments
  for select using (member_id = public.my_member_id() or public.has_perm('payments.view'));
-- Payments are written only by functions (submit / record / review / void).
revoke insert, update, delete on public.payments from anon, authenticated;

-- ------------------------------------------------ association content
drop policy if exists "committee announcements" on public.announcements;
create policy "manage announcements" on public.announcements
  for all using (public.has_perm('announcements.manage'))
  with check (public.has_perm('announcements.manage'));
create policy "send notifications" on public.notifications
  for insert with check (public.has_perm('announcements.manage'));
create policy "staff read notifications" on public.notifications
  for select using (public.has_perm('announcements.manage'));
create policy "delete notifications" on public.notifications
  for delete using (public.has_perm('announcements.manage'));

drop policy if exists "committee ajk" on public.committee_members;
drop policy if exists "committee contacts" on public.contacts;
create policy "manage ajk" on public.committee_members
  for all using (public.has_perm('association.manage'))
  with check (public.has_perm('association.manage'));
create policy "manage contacts" on public.contacts
  for all using (public.has_perm('association.manage'))
  with check (public.has_perm('association.manage'));

-- ----------------------------------------------------- gallery (members only)
drop policy if exists "read albums" on public.gallery_albums;
drop policy if exists "read photos" on public.gallery_photos;
drop policy if exists "committee albums" on public.gallery_albums;
drop policy if exists "committee photos" on public.gallery_photos;
revoke all on public.gallery_albums, public.gallery_photos from anon;

-- Album photos and covers are now paths in the private "albums" bucket.
alter table public.gallery_photos rename column url to path;
alter table public.gallery_albums rename column cover_url to cover_path;

create policy "members read albums" on public.gallery_albums
  for select using (public.is_member());
create policy "members read photos" on public.gallery_photos
  for select using (public.is_member());
create policy "upload albums" on public.gallery_albums
  for insert with check (public.has_perm('gallery.upload'));
create policy "edit albums" on public.gallery_albums
  for update using (public.has_perm('gallery.upload'))
  with check (public.has_perm('gallery.upload'));
create policy "delete albums" on public.gallery_albums
  for delete using (public.has_perm('gallery.delete'));
create policy "upload photos" on public.gallery_photos
  for insert with check (public.has_perm('gallery.upload'));
create policy "edit photos" on public.gallery_photos
  for update using (public.has_perm('gallery.upload'))
  with check (public.has_perm('gallery.upload'));
create policy "delete photos" on public.gallery_photos
  for delete using (public.has_perm('gallery.delete'));

-- --------------------------------------------------------------- storage
-- "gallery" (public): tournament posters and other public images.
drop policy if exists "committee uploads gallery" on storage.objects;
drop policy if exists "committee updates gallery" on storage.objects;
drop policy if exists "committee deletes gallery" on storage.objects;
drop policy if exists "committee reads gallery" on storage.objects;
create policy "staff uploads public images" on storage.objects for insert to authenticated
  with check (bucket_id = 'gallery' and (public.has_perm('tournaments.manage')
    or public.has_perm('announcements.manage') or public.has_perm('association.manage')));
create policy "staff updates public images" on storage.objects for update to authenticated
  using (bucket_id = 'gallery' and (public.has_perm('tournaments.manage')
    or public.has_perm('announcements.manage') or public.has_perm('association.manage')));
create policy "staff reads public images" on storage.objects for select to authenticated
  using (bucket_id = 'gallery' and (public.has_perm('tournaments.manage')
    or public.has_perm('announcements.manage') or public.has_perm('association.manage')));
create policy "staff deletes public images" on storage.objects for delete to authenticated
  using (bucket_id = 'gallery' and (public.has_perm('tournaments.manage')
    or public.has_perm('announcements.manage') or public.has_perm('association.manage')));

-- "albums" (private): gallery photos, members only, 15 MB images.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('albums', 'albums', false, 15728640,
        array['image/jpeg', 'image/png', 'image/webp', 'image/heic'])
on conflict (id) do update
  set public = false, file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

create policy "members read album photos" on storage.objects for select to authenticated
  using (bucket_id = 'albums' and public.is_member());
create policy "upload album photos" on storage.objects for insert to authenticated
  with check (bucket_id = 'albums' and public.has_perm('gallery.upload'));
create policy "delete album photos" on storage.objects for delete to authenticated
  using (bucket_id = 'albums' and public.has_perm('gallery.delete'));
