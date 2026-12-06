-- Storage deletes (and upserts) only touch rows the caller can SELECT.
-- Without this, the admin screens' "delete photo / album / tournament"
-- removed the database row but silently left the file in the bucket.
-- Public viewing is unaffected: the bucket is public and served by URL.
create policy "committee reads gallery" on storage.objects for select to authenticated
  using (bucket_id = 'gallery' and public.is_committee());
