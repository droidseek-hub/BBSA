-- Storage for gallery and tournament photos. Anyone can view them;
-- only committee members and admins can upload, replace or delete.
insert into storage.buckets (id, name, public) values ('gallery', 'gallery', true)
on conflict (id) do nothing;

create policy "committee uploads gallery" on storage.objects for insert to authenticated
  with check (bucket_id = 'gallery' and public.is_committee());
create policy "committee updates gallery" on storage.objects for update to authenticated
  using (bucket_id = 'gallery' and public.is_committee());
create policy "committee deletes gallery" on storage.objects for delete to authenticated
  using (bucket_id = 'gallery' and public.is_committee());
