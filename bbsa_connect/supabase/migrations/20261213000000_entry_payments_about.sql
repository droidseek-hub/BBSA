-- v0.6.1
--  1. Tournament contribution ("Sumbangan") payments for public team entries:
--     the team picks cash (paid to a BBSA officer) or QR/bank transfer (with a receipt
--     photo). Only officers see who has paid, and only officers mark an entry paid.
--  2. About Us page ("Tentang Kami"): leader photo, name, title and text in BM and EN,
--     edited by officers (the President can change).
-- Contract: CLUBS_API.md section 12.

-- ============================================================ 1. entry payments
create table if not exists public.entry_payments (
  entry_id      uuid primary key references public.tournament_entries (id) on delete cascade,
  tournament_id uuid not null references public.tournaments (id) on delete cascade,
  method        text not null check (method in ('cash', 'qr')),
  amount        numeric(8,2),                -- the contribution when the team registered
  pay_code      text not null,               -- secret given only to the registering team
  receipt_path  text,                        -- object in the private entry_receipts bucket
  receipt_at    timestamptz,
  paid_at       timestamptz,
  paid_by       uuid references public.members (id) on delete set null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists entry_payments_tournament on public.entry_payments (tournament_id);

alter table public.entry_payments enable row level security;
revoke all on public.entry_payments from anon, authenticated;
grant select on public.entry_payments to authenticated;
drop policy if exists "officers read entry payments" on public.entry_payments;
create policy "officers read entry payments" on public.entry_payments
  for select to authenticated using (public.has_perm('tournaments.manage'));

-- Audit: the team's pay_code and the receipt path stay out of the log.
create or replace function public.audit_entry_payment() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  b jsonb;
  a jsonb;
begin
  if tg_op <> 'INSERT' then
    b := jsonb_build_object('method', old.method, 'amount', old.amount, 'paid_at', old.paid_at,
                            'paid_by', old.paid_by, 'receipt_sent', old.receipt_path is not null);
  end if;
  if tg_op <> 'DELETE' then
    a := jsonb_build_object('method', new.method, 'amount', new.amount, 'paid_at', new.paid_at,
                            'paid_by', new.paid_by, 'receipt_sent', new.receipt_path is not null);
  end if;
  if tg_op = 'UPDATE' and a = b then return null; end if;
  insert into public.audit_log (actor_id, action, table_name, row_id, before, after)
  values (public.my_member_id(), lower(tg_op), tg_table_name,
          coalesce(new.entry_id, old.entry_id)::text, b, a);
  return null;
end;
$$;
revoke execute on function public.audit_entry_payment() from public, anon, authenticated;
drop trigger if exists audit_entry_payments on public.entry_payments;
create trigger audit_entry_payments after insert or update or delete on public.entry_payments
  for each row execute function public.audit_entry_payment();

-- True when the entry or its tournament was cancelled: the team can no longer pay.
create or replace function public.entry_cancelled(p_entry_id uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select e.status = 'cancelled' or t.status = 'cancelled'
                     from public.tournament_entries e
                     join public.tournaments t on t.id = e.tournament_id
                    where e.id = p_entry_id), true);
$$;
revoke execute on function public.entry_cancelled(uuid) from public, anon, authenticated;

-- Officers get a notice when a team sends a receipt; it opens the entries list.
alter table public.notifications drop constraint if exists notifications_link_type_check;
alter table public.notifications add constraint notifications_link_type_check
  check (link_type in ('announcement', 'tournament', 'payment', 'gallery', 'results', 'entries'));

-- What the registering team sees about its payment (internal helper).
create or replace function public.entry_payment_json(p_entry_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
           'method', p.method,
           'amount', p.amount,
           'pay_code', p.pay_code,
           'reference', upper(left(p.entry_id::text, 8)),
           'paid', p.paid_at is not null,
           'receipt_sent', p.receipt_path is not null,
           'cancelled', public.entry_cancelled(p.entry_id),
           'bank', case when p.method = 'qr' and not public.entry_cancelled(p.entry_id) then (
              select jsonb_build_object('bank_name', i.bank_name, 'account_name', i.account_name,
                                        'account_no', i.account_no, 'qr_path', i.qr_path,
                                        'instructions', i.instructions)
                from public.payment_info i where i.id = 1) end)
    from public.entry_payments p where p.entry_id = p_entry_id;
$$;
revoke execute on function public.entry_payment_json(uuid) from public, anon, authenticated;

-- Registration with a payment choice. The 4-argument register_entry stays for older
-- apps. With a contribution above 0, p_pay_method must be 'cash' or 'qr'.
create or replace function public.register_entry(p_tournament_id uuid, p_team_name text,
                                                 p_contact_phone text, p_players jsonb,
                                                 p_pay_method text)
returns jsonb
language plpgsql security definer set search_path = public set timezone to 'Asia/Kuching' as $$
declare
  v_fee    numeric(8,2);
  v_method text := lower(nullif(trim(coalesce(p_pay_method, '')), ''));
  v_res    jsonb;
  v_entry  uuid;
begin
  select entry_fee into v_fee from public.tournaments where id = p_tournament_id;
  if coalesce(v_fee, 0) > 0 and (v_method is null or v_method not in ('cash', 'qr')) then
    return jsonb_build_object('ok', false, 'code', 'pay_method_required');
  end if;
  v_res := public.register_entry(p_tournament_id, p_team_name, p_contact_phone, p_players);
  if coalesce((v_res ->> 'ok')::boolean, false) is false or coalesce(v_fee, 0) = 0 then
    return v_res || jsonb_build_object('payment', null);
  end if;
  v_entry := (v_res ->> 'entry_id')::uuid;
  insert into public.entry_payments (entry_id, tournament_id, method, amount, pay_code)
  values (v_entry, p_tournament_id, v_method, v_fee, replace(gen_random_uuid()::text, '-', ''));
  return v_res || jsonb_build_object('payment', public.entry_payment_json(v_entry));
end;
$$;
revoke execute on function public.register_entry(uuid, text, text, jsonb, text) from public;
grant execute on function public.register_entry(uuid, text, text, jsonb, text) to anon, authenticated, service_role;

-- The team's own view of its payment again (same screen, after a restart, etc.).
create or replace function public.entry_payment_details(p_entry_id uuid, p_pay_code text)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (select 1 from public.entry_payments
                  where entry_id = p_entry_id and pay_code = coalesce(p_pay_code, '')) then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  return jsonb_build_object('ok', true, 'payment', public.entry_payment_json(p_entry_id));
end;
$$;
revoke execute on function public.entry_payment_details(uuid, text) from public;
grant execute on function public.entry_payment_details(uuid, text) to anon, authenticated, service_role;

-- The team switches between cash and QR while not yet paid.
create or replace function public.set_entry_payment_method(p_entry_id uuid, p_pay_code text,
                                                           p_method text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_method text := lower(nullif(trim(coalesce(p_method, '')), ''));
  p public.entry_payments;
begin
  select * into p from public.entry_payments
   where entry_id = p_entry_id and pay_code = coalesce(p_pay_code, '');
  if p.entry_id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if v_method is null or v_method not in ('cash', 'qr') then
    return jsonb_build_object('ok', false, 'code', 'bad_method');
  end if;
  if p.paid_at is not null then
    return jsonb_build_object('ok', false, 'code', 'already_paid');
  end if;
  if public.entry_cancelled(p_entry_id) then
    return jsonb_build_object('ok', false, 'code', 'cancelled');
  end if;
  update public.entry_payments set method = v_method, updated_at = now()
   where entry_id = p_entry_id;
  return jsonb_build_object('ok', true, 'payment', public.entry_payment_json(p_entry_id));
end;
$$;
revoke execute on function public.set_entry_payment_method(uuid, text, text) from public;
grant execute on function public.set_entry_payment_method(uuid, text, text) to anon, authenticated, service_role;

-- Receipt upload: the object name must be '<entry_id>/<pay_code>-<file name>' for an
-- unpaid QR payment, at most 5 files per entry. Used by the storage insert policy below.
create or replace function public.entry_receipt_upload_ok(p_name text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare
  v_entry uuid;
begin
  if p_name !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{32}-[A-Za-z0-9_.-]{1,80}$' then
    return false;
  end if;
  v_entry := split_part(p_name, '/', 1)::uuid;
  return exists (select 1 from public.entry_payments
                  where entry_id = v_entry and pay_code = left(split_part(p_name, '/', 2), 32)
                    and method = 'qr' and paid_at is null)
     and not public.entry_cancelled(v_entry)
     and (select count(*) from storage.objects
           where bucket_id = 'entry_receipts' and name like v_entry::text || '/%') < 5;
exception when others then
  return false;
end;
$$;
revoke execute on function public.entry_receipt_upload_ok(text) from public;
grant execute on function public.entry_receipt_upload_ok(text) to anon, authenticated, service_role;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('entry_receipts', 'entry_receipts', false, 5 * 1024 * 1024,
        array['image/jpeg', 'image/jpg', 'image/png', 'image/webp', 'application/pdf'])
on conflict (id) do update
  set public = false, file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "teams upload entry receipts" on storage.objects;
create policy "teams upload entry receipts" on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'entry_receipts' and public.entry_receipt_upload_ok(name));
drop policy if exists "officers read entry receipts" on storage.objects;
create policy "officers read entry receipts" on storage.objects for select to authenticated
  using (bucket_id = 'entry_receipts' and public.has_perm('tournaments.manage'));
drop policy if exists "officers delete entry receipts" on storage.objects;
create policy "officers delete entry receipts" on storage.objects for delete to authenticated
  using (bucket_id = 'entry_receipts' and public.has_perm('tournaments.manage'));

-- The team's QR payment needs the association's DuitNow QR, also without a login.
drop policy if exists "public reads payment qr" on storage.objects;
create policy "public reads payment qr" on storage.objects for select to anon
  using (bucket_id = 'payment_qr');

-- After the upload, link the receipt to the payment and tell the officers.
create or replace function public.attach_entry_receipt(p_entry_id uuid, p_pay_code text,
                                                       p_path text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  p public.entry_payments;
  v_team  text;
  v_title text;
begin
  select * into p from public.entry_payments
   where entry_id = p_entry_id and pay_code = coalesce(p_pay_code, '');
  if p.entry_id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if p.paid_at is not null then
    return jsonb_build_object('ok', false, 'code', 'already_paid');
  end if;
  if p.method <> 'qr' then
    return jsonb_build_object('ok', false, 'code', 'not_qr');
  end if;
  if public.entry_cancelled(p_entry_id) then
    return jsonb_build_object('ok', false, 'code', 'cancelled');
  end if;
  if coalesce(p_path, '') not like p_entry_id::text || '/' || p.pay_code || '-%'
     or not exists (select 1 from storage.objects
                     where bucket_id = 'entry_receipts' and name = p_path) then
    return jsonb_build_object('ok', false, 'code', 'no_file');
  end if;
  update public.entry_payments set receipt_path = p_path, receipt_at = now(), updated_at = now()
   where entry_id = p_entry_id;
  if p.receipt_at is not null and p.receipt_at > now() - interval '10 minutes' then
    -- A second receipt within 10 minutes: no second notice.
    return jsonb_build_object('ok', true, 'payment', public.entry_payment_json(p_entry_id));
  end if;

  select e.team_name, t.title into v_team, v_title
    from public.tournament_entries e join public.tournaments t on t.id = e.tournament_id
   where e.id = p_entry_id;
  insert into public.notifications (member_id, title, body, link_type, link_id)
  select m, 'Resit sumbangan baharu', v_team || ' · ' || v_title, 'entries', p.tournament_id
    from public.members_with_perm('tournaments.manage') m;

  return jsonb_build_object('ok', true, 'payment', public.entry_payment_json(p_entry_id));
end;
$$;
revoke execute on function public.attach_entry_receipt(uuid, text, text) from public;
grant execute on function public.attach_entry_receipt(uuid, text, text) to anon, authenticated, service_role;

-- Officers mark an entry paid (cash handed to them, or a checked QR receipt) or unpaid.
create or replace function public.mark_entry_paid(p_entry_id uuid, p_paid boolean,
                                                  p_method text default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_t      uuid;
  v_fee    numeric(8,2);
  v_old    text;
  v_method text;
  r        public.entry_payments;
begin
  if not public.has_perm('tournaments.manage') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  if p_paid is null then
    return jsonb_build_object('ok', false, 'code', 'bad_request');
  end if;
  select e.tournament_id, t.entry_fee into v_t, v_fee
    from public.tournament_entries e join public.tournaments t on t.id = e.tournament_id
   where e.id = p_entry_id;
  if v_t is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  select method into v_old from public.entry_payments where entry_id = p_entry_id;
  if v_old is null and coalesce(v_fee, 0) = 0 then
    -- Nothing to pay: the tournament has no contribution and the team chose no method.
    return jsonb_build_object('ok', false, 'code', 'no_contribution');
  end if;
  v_method := lower(coalesce(nullif(trim(coalesce(p_method, '')), ''), v_old, 'cash'));
  if v_method not in ('cash', 'qr') then
    return jsonb_build_object('ok', false, 'code', 'bad_method');
  end if;
  insert into public.entry_payments as ep (entry_id, tournament_id, method, amount, pay_code,
                                           paid_at, paid_by)
  values (p_entry_id, v_t, v_method, v_fee, replace(gen_random_uuid()::text, '-', ''),
          case when p_paid then now() end,
          case when p_paid then public.my_member_id() end)
  on conflict (entry_id) do update
     set method = excluded.method,
         paid_at = case when p_paid then coalesce(ep.paid_at, now()) end,
         paid_by = case when p_paid then coalesce(ep.paid_by, public.my_member_id()) end,
         updated_at = now()
  returning * into r;
  return jsonb_build_object('ok', true, 'paid', r.paid_at is not null, 'method', r.method,
                            'paid_at', r.paid_at);
end;
$$;
revoke execute on function public.mark_entry_paid(uuid, boolean, text) from public, anon;
grant execute on function public.mark_entry_paid(uuid, boolean, text) to authenticated, service_role;

-- Receipts are deleted 30 days after the tournament ends, like player ID numbers.
-- The daily retention function removes the files, then clears receipt_path; the
-- paid status stays.
create or replace function public.expired_entry_receipts()
returns table (entry_id uuid, paths text[])
language sql stable security definer set search_path = public as $$
  select p.entry_id, coalesce(array_agg(o.name) filter (where o.name is not null), '{}')
    from public.entry_payments p
    join public.tournaments t on t.id = p.tournament_id
    left join storage.objects o
           on o.bucket_id = 'entry_receipts' and o.name like p.entry_id::text || '/%'
   where t.ends_on < current_date - 30
     and (p.receipt_path is not null or o.name is not null)
   group by p.entry_id;
$$;
create or replace function public.clear_entry_receipts(p_entry_ids uuid[]) returns int
language plpgsql security definer set search_path = public as $$
declare
  n int;
begin
  update public.entry_payments set receipt_path = null, receipt_at = null, updated_at = now()
   where entry_id = any (p_entry_ids) and (receipt_path is not null or receipt_at is not null);
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke execute on function public.expired_entry_receipts(), public.clear_entry_receipts(uuid[])
  from public, anon, authenticated;
grant execute on function public.expired_entry_receipts(), public.clear_entry_receipts(uuid[])
  to service_role;

-- ============================================================ 1b. gallery thumbnails
-- The app uploads a small JPEG (about 480 px) beside each photo and cover, so lists
-- load fast; the full photo opens on tap. Older photos have no thumbnail.
alter table public.gallery_photos add column if not exists thumb_path text;
alter table public.gallery_albums add column if not exists cover_thumb_path text;

-- Albums whose event was more than a year ago, with every storage file under the
-- album's folder (photos, thumbnails, covers) plus any path the rows still name.
create or replace function public.expired_albums()
returns table (album_id uuid, paths text[])
language sql stable security definer set search_path = public as $$
  select a.id,
         array(select distinct x from unnest(
                 array(select o.name from storage.objects o
                        where o.bucket_id = 'albums' and o.name like a.id::text || '/%')
                 || array(select p.path from public.gallery_photos p where p.album_id = a.id)
                 || array(select p.thumb_path from public.gallery_photos p where p.album_id = a.id)
                 || array[a.cover_path, a.cover_thumb_path]) x
               where x is not null)
    from public.gallery_albums a
   where a.event_date < current_date - interval '1 year';
$$;
revoke execute on function public.expired_albums() from public, anon, authenticated;
grant execute on function public.expired_albums() to service_role;

-- ============================================================ 2. About Us page
create table if not exists public.about_page (
  id              int primary key default 1 check (id = 1),
  leader_name     text not null default '',
  leader_title_ms text not null default 'Presiden',
  leader_title_en text not null default 'President',
  photo_path      text,                      -- object in the public 'about' bucket
  body_ms         text not null default '',
  body_en         text not null default '',
  updated_by      uuid references public.members (id) on delete set null,
  updated_at      timestamptz not null default now()
);
insert into public.about_page (id) values (1) on conflict (id) do nothing;

alter table public.about_page enable row level security;
revoke all on public.about_page from anon, authenticated;
grant select on public.about_page to anon, authenticated;
grant update on public.about_page to authenticated;
drop policy if exists "read about page" on public.about_page;
create policy "read about page" on public.about_page for select using (true);
drop policy if exists "officers edit about page" on public.about_page;
create policy "officers edit about page" on public.about_page for update to authenticated
  using (public.has_perm('association.manage'))
  with check (public.has_perm('association.manage'));

create or replace function public.stamp_about_page() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.updated_at := now();
  new.updated_by := public.my_member_id();
  new.leader_name := trim(new.leader_name);
  new.leader_title_ms := trim(new.leader_title_ms);
  new.leader_title_en := trim(new.leader_title_en);
  new.body_ms := trim(new.body_ms);
  new.body_en := trim(new.body_en);
  if length(new.leader_name) > 120 or length(new.leader_title_ms) > 60
     or length(new.leader_title_en) > 60 or length(new.body_ms) > 6000
     or length(new.body_en) > 6000 then
    raise exception 'about_too_long' using errcode = '22001';
  end if;
  return new;
end;
$$;
drop trigger if exists about_page_stamp on public.about_page;
create trigger about_page_stamp before update on public.about_page
  for each row execute function public.stamp_about_page();
drop trigger if exists audit_about_page on public.about_page;
create trigger audit_about_page after update on public.about_page
  for each row execute function public.audit_row();

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('about', 'about', true, 3 * 1024 * 1024,
        array['image/jpeg', 'image/jpg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = true, file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "officers upload about photo" on storage.objects;
create policy "officers upload about photo" on storage.objects for insert to authenticated
  with check (bucket_id = 'about' and public.has_perm('association.manage'));
drop policy if exists "officers replace about photo" on storage.objects;
create policy "officers replace about photo" on storage.objects for update to authenticated
  using (bucket_id = 'about' and public.has_perm('association.manage'))
  with check (bucket_id = 'about' and public.has_perm('association.manage'));
drop policy if exists "officers delete about photo" on storage.objects;
create policy "officers delete about photo" on storage.objects for delete to authenticated
  using (bucket_id = 'about' and public.has_perm('association.manage'));
