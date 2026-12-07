-- How members pay the fee: the association's bank account and DuitNow QR,
-- shown on the fee screen to signed-in members only (never to anon, and never
-- stored in this repo: the Bendahari or admin enters them in the app).
-- Also tells everyone who can confirm payments when a new one is waiting.

-- ------------------------------------------------------------ payment info
create table if not exists public.payment_info (
  id           int primary key default 1 check (id = 1),
  bank_name    text not null default '',
  account_name text not null default '',
  account_no   text not null default '',
  qr_path      text,                       -- object in the private payment_qr bucket
  instructions text not null default '',
  updated_by   uuid references public.members (id) on delete set null,
  updated_at   timestamptz not null default now()
);
insert into public.payment_info (id) values (1) on conflict (id) do nothing;

alter table public.payment_info enable row level security;
revoke all on public.payment_info from anon;
grant select, update on public.payment_info to authenticated;

drop policy if exists "members read payment info" on public.payment_info;
create policy "members read payment info" on public.payment_info
  for select to authenticated using (public.is_member());
drop policy if exists "fee settings edit payment info" on public.payment_info;
create policy "fee settings edit payment info" on public.payment_info
  for update to authenticated using (public.has_perm('fees.settings'))
  with check (public.has_perm('fees.settings'));

create or replace function public.stamp_payment_info() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.updated_at := now();
  new.updated_by := public.my_member_id();
  new.bank_name := trim(new.bank_name);
  new.account_name := trim(new.account_name);
  new.account_no := trim(new.account_no);
  return new;
end;
$$;
drop trigger if exists payment_info_stamp on public.payment_info;
create trigger payment_info_stamp before update on public.payment_info
  for each row execute function public.stamp_payment_info();

drop trigger if exists audit_payment_info on public.payment_info;
create trigger audit_payment_info after insert or update or delete on public.payment_info
  for each row execute function public.audit_row();

-- QR image: private bucket, members read, fees.settings holders write.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('payment_qr', 'payment_qr', false, 2 * 1024 * 1024,
        array['image/jpeg', 'image/jpg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = false, file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "members read payment qr" on storage.objects;
create policy "members read payment qr" on storage.objects for select to authenticated
  using (bucket_id = 'payment_qr' and public.is_member());
drop policy if exists "fee settings upload payment qr" on storage.objects;
create policy "fee settings upload payment qr" on storage.objects for insert to authenticated
  with check (bucket_id = 'payment_qr' and public.has_perm('fees.settings'));
drop policy if exists "fee settings replace payment qr" on storage.objects;
create policy "fee settings replace payment qr" on storage.objects for update to authenticated
  using (bucket_id = 'payment_qr' and public.has_perm('fees.settings'))
  with check (bucket_id = 'payment_qr' and public.has_perm('fees.settings'));
drop policy if exists "fee settings delete payment qr" on storage.objects;
create policy "fee settings delete payment qr" on storage.objects for delete to authenticated
  using (bucket_id = 'payment_qr' and public.has_perm('fees.settings'));

-- --------------------------------------------- who holds a permission
-- Members who hold p through the system admin role, their position, the
-- legacy committee role, the official role, or an active acting assignment
-- (mirrors my_perms()).
create or replace function public.members_with_perm(p text) returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.id from public.members m
   where m.role = 'admin'
      or (m.position is not null and p = any (public.position_perms(m.position)))
      or (m.position is null and m.role = 'committee' and p = any (public.position_perms('ajk')))
      or (m.role = 'official' and p = 'card.scan')
  union
  select a.member_id from public.acting_assignments a
   where a.until >= current_date and p = any (public.position_perms(a.acting_as));
$$;
revoke execute on function public.members_with_perm(text) from public, anon, authenticated;

-- ------------------------------------- alert treasurers to new payments
create or replace function public.notify_payment_waiting() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  m public.members;
  r uuid;
begin
  if new.status <> 'pending' then
    return new;
  end if;
  select * into m from public.members where id = new.member_id;
  for r in select x from public.members_with_perm('payments.confirm') x
           where x is distinct from new.recorded_by loop
    perform public.notify_member(r, 'Bayaran yuran menunggu pengesahan',
      m.member_no || ' ' || m.full_name || ' menghantar bayaran yuran RM'
        || to_char(new.amount, 'FM999990.00')
        || case when new.method = 'transfer' then ' (pindahan bank, resit dilampirkan)'
                when new.method = 'cash' then ' (tunai)' else '' end
        || '. Sila semak di Kewangan.',
      'payment', new.id);
  end loop;
  return new;
end;
$$;
revoke execute on function public.notify_payment_waiting() from public, anon, authenticated;

drop trigger if exists payments_notify_waiting on public.payments;
create trigger payments_notify_waiting after insert on public.payments
  for each row execute function public.notify_payment_waiting();
