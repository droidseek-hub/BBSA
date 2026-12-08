-- v0.5 announcements (owner, 2026-12-08): only the 4 officers (and the system
-- admin) publish them, through announcements.manage, as before. An optional
-- expiry date hides an announcement from the public and clubs after that day;
-- officers still see it (to extend or delete it).

alter table public.announcements
  add column expires_on date,
  add constraint announcements_expiry_after_publish
    check (expires_on is null or expires_on >= published_on);

drop policy if exists "read announcements" on public.announcements;
create policy "read announcements" on public.announcements for select using (
  expires_on is null
  or expires_on >= (now() at time zone 'Asia/Kuching')::date
  or public.has_perm('announcements.manage'));
