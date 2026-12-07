-- Membership fee payments without a gateway (RM50 a year, to 31 December).
--
--   submit_fee_payment   member: bank transfer + receipt (image or PDF), pending
--   record_payment       treasury: cash/transfer for a member; confirmed at once
--                        when the recorder may confirm, otherwise pending
--   review_payment       Bendahari, Timbalan, Pengerusi: approve or reject pending
--   void_payment         Bendahari, Pengerusi: undo a confirmed payment
--
-- Receipts live in the private "receipts" bucket under <auth uid>/<file>.

alter table public.payments
  add column method         text not null default 'gateway'
                            check (method in ('gateway', 'cash', 'transfer')),
  add column receipt_path   text,
  add column member_note    text,
  add column recorded_by    uuid references public.members (id) on delete set null,
  add column reviewed_by    uuid references public.members (id) on delete set null,
  add column reviewed_at    timestamptz,
  add column review_note    text,
  add column prev_expiry    date;          -- expiry before this payment (for void)

alter table public.payments drop constraint if exists payments_status_check;
alter table public.payments add constraint payments_status_check
  check (status in ('pending', 'success', 'failed', 'rejected', 'void'));

-- One open payment per member at a time.
create unique index payments_one_pending on public.payments (member_id) where status = 'pending';

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('receipts', 'receipts', false, 5242880,
        array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'application/pdf'])
on conflict (id) do update
  set public = false, file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

create policy "upload own receipt" on storage.objects for insert to authenticated
  with check (bucket_id = 'receipts' and (storage.foldername(name))[1] = auth.uid()::text
              and public.is_member());
create policy "read receipts" on storage.objects for select to authenticated
  using (bucket_id = 'receipts' and ((storage.foldername(name))[1] = auth.uid()::text
                                     or public.has_perm('payments.view')));

-- Notify one member (used by the payment functions).
create or replace function public.notify_member(p_member uuid, p_title text, p_body text,
                                                p_link_type text, p_link_id uuid)
returns void
language sql security definer set search_path = public as $$
  insert into public.notifications (member_id, title, body, link_type, link_id)
  values (p_member, p_title, p_body, p_link_type, p_link_id);
$$;
revoke execute on function public.notify_member(uuid, text, text, text, uuid) from public, anon, authenticated;

-- Applies a confirmed payment: extends membership and records the expiry.
create or replace function public.apply_payment(p_payment uuid, p_reviewer uuid, p_note text)
returns date
language plpgsql security definer set search_path = public as $$
declare
  pay   public.payments;
  prev  date;
  until date;
begin
  select * into pay from public.payments where id = p_payment for update;
  select expires_on into prev from public.members where id = pay.member_id for update;
  until := public.renewal_until(prev);
  update public.members set expires_on = until where id = pay.member_id;
  update public.payments
     set status = 'success', paid_at = now(), covers_until = until, prev_expiry = prev,
         reviewed_by = p_reviewer, reviewed_at = now(), review_note = p_note
   where id = pay.id;
  return until;
end;
$$;
revoke execute on function public.apply_payment(uuid, uuid, text) from public, anon, authenticated;

-- Member: pay by bank transfer, with the receipt already uploaded to
-- receipts/<auth uid>/... .
create or replace function public.submit_fee_payment(p_receipt_path text, p_note text default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  me     public.members;
  amount numeric(10, 2);
  pay_id uuid;
begin
  select * into me from public.members where user_id = auth.uid();
  if me.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_member');
  end if;
  if p_receipt_path is null or split_part(p_receipt_path, '/', 1) <> auth.uid()::text
     or not exists (select 1 from storage.objects
                    where bucket_id = 'receipts' and name = p_receipt_path) then
    return jsonb_build_object('ok', false, 'code', 'receipt_required');
  end if;
  if exists (select 1 from public.payments where member_id = me.id and status = 'pending') then
    return jsonb_build_object('ok', false, 'code', 'already_pending');
  end if;
  select annual_fee into amount from public.fee_settings where id = 1;
  insert into public.payments (member_id, amount, status, provider, method, receipt_path,
                               member_note, recorded_by)
  values (me.id, coalesce(amount, 50), 'pending', 'manual', 'transfer', p_receipt_path,
          nullif(trim(coalesce(p_note, '')), ''), me.id)
  returning id into pay_id;
  return jsonb_build_object('ok', true, 'payment_id', pay_id, 'amount', coalesce(amount, 50),
                            'status', 'pending');
exception when unique_violation then
  return jsonb_build_object('ok', false, 'code', 'already_pending');
end;
$$;

-- Treasury: record a cash or transfer payment for a member.
create or replace function public.record_payment(p_member_no text, p_method text,
                                                 p_receipt_path text default null,
                                                 p_note text default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  m       public.members;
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
  select * into m from public.members where upper(member_no) = upper(trim(p_member_no));
  if m.id is null then
    return jsonb_build_object('ok', false, 'code', 'member_not_found');
  end if;
  if exists (select 1 from public.payments where member_id = m.id and status = 'pending') then
    return jsonb_build_object('ok', false, 'code', 'already_pending');
  end if;
  select annual_fee into amount from public.fee_settings where id = 1;
  insert into public.payments (member_id, amount, status, provider, method, receipt_path,
                               member_note, recorded_by)
  values (m.id, coalesce(amount, 50), 'pending', 'manual', p_method, p_receipt_path,
          nullif(trim(coalesce(p_note, '')), ''), me)
  returning id into pay_id;

  if public.has_perm('payments.confirm') then
    until := public.apply_payment(pay_id, me, null);
    perform public.notify_member(m.id, 'Yuran diterima',
      'Bayaran yuran RM' || to_char(coalesce(amount, 50), 'FM999990.00') ||
      ' direkodkan. Keahlian sah hingga ' || to_char(until, 'DD/MM/YYYY') || '.',
      'payment', pay_id);
    return jsonb_build_object('ok', true, 'payment_id', pay_id, 'status', 'success',
                              'member_no', m.member_no, 'expires_on', until);
  end if;
  return jsonb_build_object('ok', true, 'payment_id', pay_id, 'status', 'pending',
                            'member_no', m.member_no);
exception when unique_violation then
  return jsonb_build_object('ok', false, 'code', 'already_pending');
end;
$$;

-- Bendahari / Timbalan / Pengerusi: approve or reject a pending payment.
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
    perform public.notify_member(pay.member_id, 'Yuran diluluskan',
      'Bayaran yuran anda telah disahkan. Keahlian sah hingga ' ||
      to_char(until, 'DD/MM/YYYY') || '.', 'payment', pay.id);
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
  perform public.notify_member(pay.member_id, 'Bayaran yuran tidak diluluskan',
    left(note, 500), 'payment', pay.id);
  return jsonb_build_object('ok', true, 'payment_id', pay.id, 'status', 'rejected');
end;
$$;

-- Bendahari / Pengerusi: undo a confirmed payment. Only the member's latest
-- confirmed payment can be voided (it restores the expiry before it).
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
             where member_id = pay.member_id and status = 'success'
               and paid_at > pay.paid_at) then
    return jsonb_build_object('ok', false, 'code', 'not_latest');
  end if;
  update public.members set expires_on = pay.prev_expiry where id = pay.member_id;
  update public.payments
     set status = 'void', reviewed_by = public.my_member_id(), reviewed_at = now(),
         review_note = left(note, 500)
   where id = pay.id;
  perform public.notify_member(pay.member_id, 'Bayaran yuran dibatalkan',
    left(note, 500), 'payment', pay.id);
  return jsonb_build_object('ok', true, 'payment_id', pay.id, 'status', 'void',
                            'expires_on', pay.prev_expiry);
end;
$$;

-- Treasury list with member names (payments.view).
create or replace function public.payment_queue(p_status text default 'pending')
returns table (payment_id uuid, member_no text, full_name text, amount numeric,
               method text, status text, receipt_path text, member_note text,
               created_at timestamptz, paid_at timestamptz, covers_until date,
               review_note text, reviewed_by_name text, recorded_by_name text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_perm('payments.view') then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return query
    select p.id, m.member_no, m.full_name, p.amount, p.method, p.status, p.receipt_path,
           p.member_note, p.created_at, p.paid_at, p.covers_until, p.review_note,
           r.full_name, c.full_name
    from public.payments p
    join public.members m on m.id = p.member_id
    left join public.members r on r.id = p.reviewed_by
    left join public.members c on c.id = p.recorded_by
    where p_status is null or p.status = p_status
    order by case when p.status = 'pending' then p.created_at end asc nulls last,
             coalesce(p.paid_at, p.reviewed_at, p.created_at) desc
    limit 500;
end;
$$;

-- The old gateway confirmation also records the expiry before payment.
create or replace function public.confirm_payment(p_provider_ref text, p_success boolean)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  pay   public.payments;
  until date;
begin
  select * into pay from public.payments where provider_ref = p_provider_ref for update;
  if pay.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if pay.status <> 'pending' then
    return jsonb_build_object('ok', true, 'status', pay.status, 'already', true);
  end if;
  if not p_success then
    update public.payments set status = 'failed' where id = pay.id;
    return jsonb_build_object('ok', true, 'status', 'failed');
  end if;
  until := public.apply_payment(pay.id, null, null);
  return jsonb_build_object('ok', true, 'status', 'success', 'expires_on', until);
end;
$$;
revoke execute on function public.confirm_payment(text, boolean) from public, anon, authenticated;

revoke execute on function public.submit_fee_payment(text, text) from public, anon;
revoke execute on function public.record_payment(text, text, text, text) from public, anon;
revoke execute on function public.review_payment(uuid, boolean, text) from public, anon;
revoke execute on function public.void_payment(uuid, text) from public, anon;
revoke execute on function public.payment_queue(text) from public, anon;
grant execute on function public.submit_fee_payment(text, text),
  public.record_payment(text, text, text, text), public.review_payment(uuid, boolean, text),
  public.void_payment(uuid, text), public.payment_queue(text) to authenticated, service_role;
