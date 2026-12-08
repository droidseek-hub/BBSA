-- v0.4 clubs (customer decisions 2026-12-08).
--
-- BBSA's members are affiliated clubs (Kelab gabungan, Bintulu only), usually
-- two people, with ONE login per club. A club joins in person at the BBSA
-- office; after approval an officer creates the club and its login
-- (members-admin create_club). The club pays RM60 a year to 31 December.
-- An officer can terminate a club (with a reason) and reinstate it.
--
--   clubs                 the club, its login, fee expiry and status
--   club_state(club)      aktif | tamat | tidak_aktif | ditamatkan
--   my_club()             the signed-in club (null for other logins)
--   terminate_club / reinstate_club / list_clubs / verify_club
--
-- Fee payments now belong to a club (payments.club_id). The old person
-- payments (member_id) stay readable for history.

create sequence if not exists public.club_no_seq start 1;

create or replace function public.next_club_no() returns text
language sql volatile as $$
  select 'BBSA-K' || lpad(nextval('public.club_no_seq')::text, 3, '0');
$$;
revoke execute on function public.next_club_no() from public, anon, authenticated;

create table public.clubs (
  id                uuid primary key default gen_random_uuid(),
  club_no           text not null unique,
  name              text not null check (length(trim(name)) > 0),
  contact1_name     text not null,
  contact1_phone    text not null unique,          -- digits only; also a login id
  contact2_name     text,
  contact2_phone    text,
  user_id           uuid unique references auth.users (id) on delete set null,
  joined_on         date not null default current_date,
  expires_on        date,
  status            text not null default 'active' check (status in ('active', 'terminated')),
  terminated_at     timestamptz,
  terminated_by     uuid references public.members (id) on delete set null,
  terminate_reason  text,
  created_at        timestamptz not null default now()
);
alter table public.clubs enable row level security;

create or replace function public.club_state(c public.clubs) returns text
language sql stable as $$
  select case when c.status = 'terminated' then 'ditamatkan'
              else public.member_status(c.expires_on) end;
$$;

create or replace function public.my_club_id() returns uuid
language sql stable security definer set search_path = public as $$
  select id from public.clubs where user_id = auth.uid();
$$;

create or replace function public.is_club() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.clubs where user_id = auth.uid());
$$;

create policy "own club or officers" on public.clubs for select
  using (user_id = auth.uid() or public.has_perm('members.view'));
create policy "officers edit clubs" on public.clubs for update
  using (public.has_perm('members.edit')) with check (public.has_perm('members.edit'));
create policy "officers delete clubs" on public.clubs for delete
  using (public.has_perm('members.delete'));
revoke all on public.clubs from anon;

create trigger audit_clubs after insert or update or delete on public.clubs
  for each row execute function public.audit_row();

create or replace function public.my_club() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'club_no', c.club_no, 'name', c.name,
    'contact1_name', c.contact1_name, 'contact1_phone', c.contact1_phone,
    'contact2_name', c.contact2_name, 'contact2_phone', c.contact2_phone,
    'joined_on', c.joined_on, 'expires_on', c.expires_on,
    'state', public.club_state(c), 'terminate_reason', c.terminate_reason)
  from public.clubs c where c.user_id = auth.uid();
$$;

-- What the app needs to build its menus: officer/person or club.
create or replace function public.my_access() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  m public.members;
  c public.clubs;
begin
  select * into m from public.members where user_id = auth.uid();
  if m.id is not null then
    return jsonb_build_object(
      'kind', case when m.position is not null or m.role = 'admin' then 'officer' else 'member' end,
      'role', m.role, 'position', m.position, 'perms', to_jsonb(public.my_perms()));
  end if;
  select * into c from public.clubs where user_id = auth.uid();
  if c.id is not null then
    return jsonb_build_object('kind', 'club', 'club_no', c.club_no, 'role', null,
                              'position', null, 'perms', '[]'::jsonb);
  end if;
  return null;
end;
$$;

-- ---------------------------------------------------------- notifications
alter table public.notifications
  add column club_id uuid references public.clubs (id) on delete cascade;

drop policy if exists "own notifications" on public.notifications;
create policy "own notifications" on public.notifications for select using (
  (member_id is null and club_id is null)
  or member_id = public.my_member_id()
  or club_id = public.my_club_id());

alter table public.notification_reads
  add column club_id uuid references public.clubs (id) on delete cascade;
alter table public.notification_reads drop constraint if exists notification_reads_pkey;
alter table public.notification_reads alter column member_id drop not null;
alter table public.notification_reads add constraint notification_reads_one_reader
  check (num_nonnulls(member_id, club_id) = 1);
create unique index notification_reads_member on public.notification_reads (notification_id, member_id)
  where member_id is not null;
create unique index notification_reads_club on public.notification_reads (notification_id, club_id)
  where club_id is not null;
drop policy if exists "own reads" on public.notification_reads;
create policy "own reads" on public.notification_reads for all
  using (member_id = public.my_member_id() or club_id = public.my_club_id())
  with check (member_id = public.my_member_id() or club_id = public.my_club_id());

-- Mark notifications read for the signed-in person or club.
create or replace function public.mark_notifications_read(p_ids uuid[])
returns int
language plpgsql security definer set search_path = public as $$
declare
  me   uuid := public.my_member_id();
  club uuid := public.my_club_id();
  n    int;
begin
  if me is null and club is null then
    return 0;
  end if;
  insert into public.notification_reads (notification_id, member_id, club_id)
  select x.id, me, case when me is null then club end
    from public.notifications x
   where x.id = any (p_ids)
     and ((x.member_id is null and x.club_id is null)
          or x.member_id = me or x.club_id = club)
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end;
$$;

create or replace function public.notify_club(p_club uuid, p_title text, p_body text,
                                              p_link_type text, p_link_id uuid)
returns void
language sql security definer set search_path = public as $$
  insert into public.notifications (club_id, title, body, link_type, link_id)
  values (p_club, p_title, p_body, p_link_type, p_link_id);
$$;
revoke execute on function public.notify_club(uuid, text, text, text, uuid) from public, anon, authenticated;

-- ------------------------------------------------------------ fees: clubs
update public.fee_settings set annual_fee = 60.00 where id = 1;
alter table public.fee_settings alter column annual_fee set default 60.00;

alter table public.payments
  add column club_id uuid references public.clubs (id) on delete cascade,
  alter column member_id drop not null;
alter table public.payments add constraint payments_one_payer
  check (num_nonnulls(member_id, club_id) = 1);
create unique index payments_one_pending_club on public.payments (club_id) where status = 'pending';

drop policy if exists "own payments" on public.payments;
create policy "own payments" on public.payments for select using (
  member_id = public.my_member_id() or club_id = public.my_club_id()
  or public.has_perm('payments.view'));

-- Notify whoever paid (club or, for old rows, the person).
create or replace function public.notify_payer(p public.payments, p_title text, p_body text)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if p.club_id is not null then
    perform public.notify_club(p.club_id, p_title, p_body, 'payment', p.id);
  else
    perform public.notify_member(p.member_id, p_title, p_body, 'payment', p.id);
  end if;
end;
$$;
revoke execute on function public.notify_payer(public.payments, text, text) from public, anon, authenticated;

-- Applies a confirmed payment: extends the club (or person) and records the expiry.
create or replace function public.apply_payment(p_payment uuid, p_reviewer uuid, p_note text)
returns date
language plpgsql security definer set search_path = public as $$
declare
  pay   public.payments;
  prev  date;
  until date;
begin
  select * into pay from public.payments where id = p_payment for update;
  if pay.club_id is not null then
    select expires_on into prev from public.clubs where id = pay.club_id for update;
    until := public.renewal_until(prev);
    update public.clubs set expires_on = until where id = pay.club_id;
  else
    select expires_on into prev from public.members where id = pay.member_id for update;
    until := public.renewal_until(prev);
    update public.members set expires_on = until where id = pay.member_id;
  end if;
  update public.payments
     set status = 'success', paid_at = now(), covers_until = until, prev_expiry = prev,
         reviewed_by = p_reviewer, reviewed_at = now(), review_note = p_note
   where id = pay.id;
  return until;
end;
$$;
revoke execute on function public.apply_payment(uuid, uuid, text) from public, anon, authenticated;

-- Club: pay by transfer or DuitNow QR, with the receipt already uploaded to
-- receipts/<auth uid>/... .
create or replace function public.submit_fee_payment(p_receipt_path text, p_note text default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c      public.clubs;
  amount numeric(10, 2);
  pay_id uuid;
begin
  select * into c from public.clubs where user_id = auth.uid();
  if c.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_club');
  end if;
  if c.status = 'terminated' then
    return jsonb_build_object('ok', false, 'code', 'club_terminated');
  end if;
  if p_receipt_path is null or split_part(p_receipt_path, '/', 1) <> auth.uid()::text
     or not exists (select 1 from storage.objects
                    where bucket_id = 'receipts' and name = p_receipt_path) then
    return jsonb_build_object('ok', false, 'code', 'receipt_required');
  end if;
  if exists (select 1 from public.payments where club_id = c.id and status = 'pending') then
    return jsonb_build_object('ok', false, 'code', 'already_pending');
  end if;
  select annual_fee into amount from public.fee_settings where id = 1;
  insert into public.payments (club_id, amount, status, provider, method, receipt_path, member_note)
  values (c.id, coalesce(amount, 60), 'pending', 'manual', 'transfer', p_receipt_path,
          nullif(trim(coalesce(p_note, '')), ''))
  returning id into pay_id;
  return jsonb_build_object('ok', true, 'payment_id', pay_id, 'amount', coalesce(amount, 60),
                            'status', 'pending');
exception when unique_violation then
  return jsonb_build_object('ok', false, 'code', 'already_pending');
end;
$$;

-- Treasury: record a cash or transfer payment for a club.
drop function if exists public.record_payment(text, text, text, text);
create function public.record_payment(p_club_no text, p_method text,
                                      p_receipt_path text default null,
                                      p_note text default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c       public.clubs;
  amount  numeric(10, 2);
  pay_id  uuid;
  until   date;
  me      uuid := public.my_member_id();
begin
  if not public.has_perm('payments.record') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  if p_method not in ('cash', 'transfer') then
    return jsonb_build_object('ok', false, 'code', 'bad_method');
  end if;
  if p_receipt_path is not null and not exists (
       select 1 from storage.objects where bucket_id = 'receipts' and name = p_receipt_path
         and split_part(name, '/', 1) = auth.uid()::text) then
    return jsonb_build_object('ok', false, 'code', 'receipt_required');
  end if;
  select * into c from public.clubs where upper(club_no) = upper(trim(p_club_no));
  if c.id is null then
    return jsonb_build_object('ok', false, 'code', 'club_not_found');
  end if;
  if exists (select 1 from public.payments where club_id = c.id and status = 'pending') then
    return jsonb_build_object('ok', false, 'code', 'already_pending');
  end if;
  select annual_fee into amount from public.fee_settings where id = 1;
  insert into public.payments (club_id, amount, status, provider, method, receipt_path,
                               member_note, recorded_by)
  values (c.id, coalesce(amount, 60), 'pending', 'manual', p_method, p_receipt_path,
          nullif(trim(coalesce(p_note, '')), ''), me)
  returning id into pay_id;

  if public.has_perm('payments.confirm') then
    until := public.apply_payment(pay_id, me, null);
    perform public.notify_club(c.id, 'Yuran diterima',
      'Bayaran yuran RM' || to_char(coalesce(amount, 60), 'FM999990.00') ||
      ' direkodkan. Keahlian kelab sah hingga ' || to_char(until, 'DD/MM/YYYY') || '.',
      'payment', pay_id);
    return jsonb_build_object('ok', true, 'payment_id', pay_id, 'status', 'success',
                              'club_no', c.club_no, 'expires_on', until);
  end if;
  return jsonb_build_object('ok', true, 'payment_id', pay_id, 'status', 'pending',
                            'club_no', c.club_no);
exception when unique_violation then
  return jsonb_build_object('ok', false, 'code', 'already_pending');
end;
$$;

-- Officers: approve or reject a pending payment.
create or replace function public.review_payment(p_payment_id uuid, p_approve boolean,
                                                 p_note text default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  pay   public.payments;
  until date;
  note  text := nullif(trim(coalesce(p_note, '')), '');
begin
  if not public.has_perm('payments.confirm') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  select * into pay from public.payments where id = p_payment_id for update;
  if pay.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if pay.status <> 'pending' then
    return jsonb_build_object('ok', false, 'code', 'not_pending', 'status', pay.status);
  end if;

  if p_approve then
    until := public.apply_payment(pay.id, public.my_member_id(), note);
    perform public.notify_payer(pay, 'Yuran diluluskan',
      'Bayaran yuran anda telah disahkan. Keahlian sah hingga ' ||
      to_char(until, 'DD/MM/YYYY') || '.');
    return jsonb_build_object('ok', true, 'payment_id', pay.id, 'status', 'success',
                              'expires_on', until);
  end if;

  if note is null then
    return jsonb_build_object('ok', false, 'code', 'note_required');
  end if;
  update public.payments
     set status = 'rejected', reviewed_by = public.my_member_id(), reviewed_at = now(),
         review_note = left(note, 500)
   where id = pay.id;
  perform public.notify_payer(pay, 'Bayaran yuran tidak diluluskan', left(note, 500));
  return jsonb_build_object('ok', true, 'payment_id', pay.id, 'status', 'rejected');
end;
$$;

-- Officers: undo a confirmed payment. Only the payer's latest confirmed
-- payment can be voided (it restores the expiry before it).
create or replace function public.void_payment(p_payment_id uuid, p_note text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  pay   public.payments;
  note  text := nullif(trim(coalesce(p_note, '')), '');
begin
  if not public.has_perm('payments.void') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  if note is null then
    return jsonb_build_object('ok', false, 'code', 'note_required');
  end if;
  select * into pay from public.payments where id = p_payment_id for update;
  if pay.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if pay.status <> 'success' then
    return jsonb_build_object('ok', false, 'code', 'not_confirmed', 'status', pay.status);
  end if;
  if exists (select 1 from public.payments
             where status = 'success' and paid_at > pay.paid_at
               and (club_id = pay.club_id or member_id = pay.member_id)) then
    return jsonb_build_object('ok', false, 'code', 'not_latest');
  end if;
  if pay.club_id is not null then
    update public.clubs set expires_on = pay.prev_expiry where id = pay.club_id;
  else
    update public.members set expires_on = pay.prev_expiry where id = pay.member_id;
  end if;
  update public.payments
     set status = 'void', reviewed_by = public.my_member_id(), reviewed_at = now(),
         review_note = left(note, 500)
   where id = pay.id;
  perform public.notify_payer(pay, 'Bayaran yuran dibatalkan', left(note, 500));
  return jsonb_build_object('ok', true, 'payment_id', pay.id, 'status', 'void',
                            'expires_on', pay.prev_expiry);
end;
$$;

-- Treasury list with the club (or, for old rows, the person).
drop function if exists public.payment_queue(text);
create function public.payment_queue(p_status text default 'pending')
returns table (payment_id uuid, club_no text, club_name text, amount numeric,
               method text, status text, receipt_path text, member_note text,
               created_at timestamptz, paid_at timestamptz, covers_until date,
               review_note text, reviewed_by_name text, recorded_by_name text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_perm('payments.view') then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return query
    select p.id, coalesce(c.club_no, m.member_no), coalesce(c.name, m.full_name), p.amount,
           p.method, p.status, p.receipt_path, p.member_note, p.created_at, p.paid_at,
           p.covers_until, p.review_note, r.full_name, rc.full_name
    from public.payments p
    left join public.clubs c on c.id = p.club_id
    left join public.members m on m.id = p.member_id
    left join public.members r on r.id = p.reviewed_by
    left join public.members rc on rc.id = p.recorded_by
    where p_status is null or p.status = p_status
    order by case when p.status = 'pending' then p.created_at end asc nulls last,
             coalesce(p.paid_at, p.reviewed_at, p.created_at) desc
    limit 500;
end;
$$;

-- Officers with a permission (for alerts).
create or replace function public.members_with_perm(p text) returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.id from public.members m
   where m.role = 'admin'
      or (m.position is not null and p = any (public.position_perms(m.position)))
      or (m.role = 'official' and p = 'card.scan');
$$;
revoke execute on function public.members_with_perm(text) from public, anon, authenticated;

create or replace function public.notify_payment_waiting() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  who text;
  r   uuid;
begin
  if new.status <> 'pending' then
    return new;
  end if;
  if new.club_id is not null then
    select club_no || ' ' || name into who from public.clubs where id = new.club_id;
  else
    select member_no || ' ' || full_name into who from public.members where id = new.member_id;
  end if;
  for r in select x from public.members_with_perm('payments.confirm') x
           where x is distinct from new.recorded_by loop
    perform public.notify_member(r, 'Bayaran yuran menunggu pengesahan',
      who || ' menghantar bayaran yuran RM' || to_char(new.amount, 'FM999990.00')
        || case when new.method = 'transfer' then ' (pindahan bank, resit dilampirkan)'
                when new.method = 'cash' then ' (tunai)' else '' end
        || '. Sila semak di Kewangan.',
      'payment', new.id);
  end loop;
  return new;
end;
$$;

-- ------------------------------------------------- receipts, payment info
drop policy if exists "upload own receipt" on storage.objects;
create policy "upload own receipt" on storage.objects for insert to authenticated
  with check (bucket_id = 'receipts' and (storage.foldername(name))[1] = auth.uid()::text
              and (public.is_member() or public.is_club()));

drop policy if exists "members read payment info" on public.payment_info;
create policy "members read payment info" on public.payment_info
  for select using (public.is_member() or public.is_club());
drop policy if exists "members read payment qr" on storage.objects;
create policy "members read payment qr" on storage.objects for select to authenticated
  using (bucket_id = 'payment_qr' and (public.is_member() or public.is_club()));

-- --------------------------------------------- termination, list, verify
create or replace function public.terminate_club(p_club_no text, p_reason text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c      public.clubs;
  reason text := nullif(trim(coalesce(p_reason, '')), '');
begin
  if not public.has_perm('members.edit') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  if reason is null then
    return jsonb_build_object('ok', false, 'code', 'reason_required');
  end if;
  select * into c from public.clubs where upper(club_no) = upper(trim(p_club_no)) for update;
  if c.id is null then
    return jsonb_build_object('ok', false, 'code', 'club_not_found');
  end if;
  update public.clubs
     set status = 'terminated', terminated_at = now(), terminated_by = public.my_member_id(),
         terminate_reason = left(reason, 500)
   where id = c.id;
  perform public.notify_club(c.id, 'Keahlian kelab ditamatkan', left(reason, 500), null, null);
  return jsonb_build_object('ok', true, 'club_no', c.club_no, 'state', 'ditamatkan');
end;
$$;

create or replace function public.reinstate_club(p_club_no text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c public.clubs;
begin
  if not public.has_perm('members.edit') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  select * into c from public.clubs where upper(club_no) = upper(trim(p_club_no)) for update;
  if c.id is null then
    return jsonb_build_object('ok', false, 'code', 'club_not_found');
  end if;
  update public.clubs
     set status = 'active', terminated_at = null, terminated_by = null, terminate_reason = null
   where id = c.id returning * into c;
  perform public.notify_club(c.id, 'Keahlian kelab diaktifkan semula',
    'Kelab anda telah diaktifkan semula oleh BBSA.', null, null);
  return jsonb_build_object('ok', true, 'club_no', c.club_no, 'state', public.club_state(c));
end;
$$;

create or replace function public.list_clubs(p_query text default null)
returns table (club_no text, name text, contact1_name text, contact1_phone text,
               contact2_name text, contact2_phone text, joined_on date, expires_on date,
               state text, terminate_reason text)
language plpgsql stable security definer set search_path = public as $$
declare
  q text := nullif(trim(coalesce(p_query, '')), '');
begin
  if not public.has_perm('members.view') then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return query
    select c.club_no, c.name, c.contact1_name, c.contact1_phone, c.contact2_name,
           c.contact2_phone, c.joined_on, c.expires_on, public.club_state(c), c.terminate_reason
    from public.clubs c
    where q is null or c.name ilike '%' || q || '%' or c.club_no ilike '%' || q || '%'
       or c.contact1_name ilike '%' || q || '%' or c.contact2_name ilike '%' || q || '%'
    order by c.club_no;
end;
$$;

create or replace function public.verify_club(p_club_no text)
returns table (club_no text, name text, contact1_name text, contact2_name text,
               state text, expires_on date)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_perm('card.scan') then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return query
    select c.club_no, c.name, c.contact1_name, c.contact2_name, public.club_state(c), c.expires_on
    from public.clubs c where upper(c.club_no) = upper(trim(p_club_no));
end;
$$;

-- ------------------------------------------------------------- grants
revoke execute on function public.my_club(), public.my_club_id(), public.is_club(),
  public.mark_notifications_read(uuid[]), public.terminate_club(text, text),
  public.reinstate_club(text), public.list_clubs(text), public.verify_club(text),
  public.record_payment(text, text, text, text), public.payment_queue(text)
  from public, anon;
grant execute on function public.my_club(), public.my_club_id(), public.is_club(),
  public.mark_notifications_read(uuid[]), public.terminate_club(text, text),
  public.reinstate_club(text), public.list_clubs(text), public.verify_club(text),
  public.record_payment(text, text, text, text), public.payment_queue(text)
  to authenticated, service_role;
grant execute on function public.my_club_id(), public.is_club() to anon;
