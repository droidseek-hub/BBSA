-- v0.5 club logos (owner request 2026-12-08) and public club names.
-- The public cannot read clubs, so public_clubs() gives anyone the name and
-- logo of each club in good standing; the app uses it for "Anjuran: <club>" on
-- tournament cards it reads through REST. No phones or contact names.

alter table public.clubs add column logo_url text;
grant update (logo_url) on public.clubs to authenticated;   -- "officers edit clubs" limits rows

create or replace function public.my_club() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'club_no', c.club_no, 'name', c.name,
    'contact1_name', c.contact1_name, 'contact1_phone', c.contact1_phone,
    'contact2_name', c.contact2_name, 'contact2_phone', c.contact2_phone,
    'joined_on', c.joined_on, 'expires_on', c.expires_on,
    'state', public.club_state(c), 'terminate_reason', c.terminate_reason,
    'logo_url', c.logo_url)
  from public.clubs c where c.user_id = auth.uid();
$$;

create or replace function public.public_clubs()
returns table (club_id uuid, club_no text, name text, logo_url text)
language sql stable security definer set search_path = public as $$
  select c.id, c.club_no, c.name, c.logo_url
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
