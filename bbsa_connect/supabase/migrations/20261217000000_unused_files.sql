-- v0.7.2: the daily retention job also removes files that nothing points to.
--
-- A file is uploaded before its row is saved, and a replaced file is removed after it. When
-- the connection drops in between, or a form is left unsaved, the file stays in storage for
-- good: fee receipts, the payment QR, About Us portraits, posters, logos and album photos.

-- Up to 500 files per bucket and run, at least 7 days old (a form may stay open for days),
-- whose path is in none of the columns that can hold one.
-- A NEW COLUMN THAT HOLDS A FILE PATH OR URL MUST BE ADDED HERE, or its files are deleted.
-- tool/e2e_supabase.ps1 checks this list against the tables.
-- entry_receipts and complaint_files have their own rules (orphan_entry_receipts,
-- orphan_complaint_files).
create or replace function public.unused_files()
returns table (bucket text, paths text[])
language sql stable security definer set search_path = public as $$
  with refs as (
    -- A public URL is cut down to the path inside its bucket.
    select distinct regexp_replace(regexp_replace(v,
             '^https?://[^/]+/storage/v1/(object|render/image)/(public|sign|authenticated)/[^/]+/', ''),
             '[?#].*$', '') as path
      from (          select receipt_path from public.payments
            union all select qr_path from public.payment_info
            union all select photo_path from public.about_page
            union all select photo_path from public.club_presidents
            union all select image_url from public.tournaments
            union all select image_url from public.announcements
            union all select logo_path from public.clubs
            union all select photo_url from public.members
            union all select photo_url from public.committee_members
            union all select path from public.gallery_photos
            union all select thumb_path from public.gallery_photos
            union all select cover_path from public.gallery_albums
            union all select cover_thumb_path from public.gallery_albums) t(v)
     where v is not null
  ), unused as (
    select o.bucket_id, o.name,
           row_number() over (partition by o.bucket_id order by o.created_at) as n
      from storage.objects o
     where o.bucket_id in ('receipts', 'payment_qr', 'about', 'gallery', 'albums')
       and o.created_at < now() - interval '7 days'
       and not exists (select 1 from refs where refs.path = o.name)
  )
  select bucket_id, array_agg(name) from unused where n <= 500 group by bucket_id;
$$;
revoke execute on function public.unused_files() from public, anon, authenticated;
grant execute on function public.unused_files() to service_role;
