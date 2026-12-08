-- v0.5 club logos (owner request 2026-12-08) and public club names.
-- The public cannot read clubs, so public_clubs() gives anyone the name and
-- logo of each club in good standing; the app uses it for "Anjuran: <club>" on
-- tournament cards it reads through REST. No phones or contact names.
-- Gallery uploads are limited to images of at most 15 MB (posters, covers,
-- logos): clubs are the first non-officers allowed to write there.

-- The logo is stored as its path in the gallery bucket, never as a URL, so it
-- cannot point at another host or another file: the path must be inside the
-- club's own folder club-logos/<club id>/. The app builds the public URL.
alter table public.clubs add column logo_path text,
  add constraint clubs_logo_path_own_folder check (
    logo_path is null
    or logo_path ~ ('^club-logos/' || id::text || '/[A-Za-z0-9_-]+\.(png|jpe?g|webp)$'));
grant update (logo_path) on public.clubs to authenticated;   -- "officers edit clubs" limits rows

create or replace function public.my_club() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'club_no', c.club_no, 'name', c.name,
    'contact1_name', c.contact1_name, 'contact1_phone', c.contact1_phone,
    'contact2_name', c.contact2_name, 'contact2_phone', c.contact2_phone,
    'joined_on', c.joined_on, 'expires_on', c.expires_on,
    'state', public.club_state(c), 'terminate_reason', c.terminate_reason,
    'logo_path', c.logo_path)
  from public.clubs c where c.user_id = auth.uid();
$$;

create or replace function public.public_clubs()
returns table (club_id uuid, club_no text, name text, logo_path text)
language sql stable security definer set search_path = public as $$
  select c.id, c.club_no, c.name, c.logo_path
    from public.clubs c
   where c.status <> 'terminated'
   order by c.name;
$$;
revoke execute on function public.public_clubs() from public;
grant execute on function public.public_clubs() to anon, authenticated, service_role;

-- Logos live in gallery/club-logos/<club id>/; officers who edit clubs manage them.
drop policy if exists "club logos insert" on storage.objects;
drop policy if exists "club logos update" on storage.objects;
drop policy if exists "club logos delete" on storage.objects;
drop policy if exists "club logos select" on storage.objects;
create policy "club logos insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'gallery' and name like 'club-logos/%' and public.has_perm('members.edit'));
create policy "club logos update" on storage.objects for update to authenticated
  using (bucket_id = 'gallery' and name like 'club-logos/%' and public.has_perm('members.edit'));
create policy "club logos delete" on storage.objects for delete to authenticated
  using (bucket_id = 'gallery' and name like 'club-logos/%' and public.has_perm('members.edit'));
create policy "club logos select" on storage.objects for select to authenticated
  using (bucket_id = 'gallery' and name like 'club-logos/%' and public.has_perm('members.edit'));


-- The caller's club, unless it is terminated.
create or replace function public.my_active_club_id() returns uuid
language sql stable security definer set search_path = public as $$
  select id from public.clubs where user_id = auth.uid() and status <> 'terminated';
$$;
revoke execute on function public.my_active_club_id() from public, anon;
grant execute on function public.my_active_club_id() to authenticated, service_role;

-- A club sets or removes its own logo (owner, 2026-12-08). Officers can still
-- change it. Returns the old path for the app to delete through Storage.
create or replace function public.set_my_club_logo(p_path text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c      public.clubs;
  v_path text := nullif(trim(coalesce(p_path, '')), '');
begin
  select * into c from public.clubs where user_id = auth.uid();
  if c.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_club');
  end if;
  if c.status = 'terminated' then
    return jsonb_build_object('ok', false, 'code', 'club_not_active');
  end if;
  if v_path is not null
     and v_path !~ ('^club-logos/' || c.id::text || '/[A-Za-z0-9_-]+\.(png|jpe?g|webp)$') then
    return jsonb_build_object('ok', false, 'code', 'bad_image');
  end if;
  update public.clubs set logo_path = v_path where id = c.id;
  return jsonb_build_object('ok', true, 'logo_path', v_path,
    'old_path', case when c.logo_path is distinct from v_path then c.logo_path end);
end;
$$;
revoke execute on function public.set_my_club_logo(text) from public, anon;
grant execute on function public.set_my_club_logo(text) to authenticated, service_role;

-- A club (not terminated) writes images only, only in its own logo folder.
drop policy if exists "own club logo insert" on storage.objects;
drop policy if exists "own club logo update" on storage.objects;
drop policy if exists "own club logo delete" on storage.objects;
drop policy if exists "own club logo select" on storage.objects;
create policy "own club logo insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'gallery'
              and name like 'club-logos/' || public.my_active_club_id()::text || '/%'
              and lower(storage.extension(name)) in ('png', 'jpg', 'jpeg', 'webp'));
create policy "own club logo update" on storage.objects for update to authenticated
  using (bucket_id = 'gallery'
         and name like 'club-logos/' || public.my_active_club_id()::text || '/%')
  with check (bucket_id = 'gallery'
              and name like 'club-logos/' || public.my_active_club_id()::text || '/%'
              and lower(storage.extension(name)) in ('png', 'jpg', 'jpeg', 'webp'));
create policy "own club logo delete" on storage.objects for delete to authenticated
  using (bucket_id = 'gallery'
         and name like 'club-logos/' || public.my_active_club_id()::text || '/%');
create policy "own club logo select" on storage.objects for select to authenticated
  using (bucket_id = 'gallery'
         and name like 'club-logos/' || public.my_active_club_id()::text || '/%');

-- Public gallery bucket: images only, at most 15 MB each.
update storage.buckets
   set file_size_limit = 15728640,
       allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp', 'image/heic']
 where id = 'gallery';
