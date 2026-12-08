-- v0.4 review minors.
--  1. Officers edit only a club's name and contacts directly. Status, expiry,
--     termination fields, club_no and user_id change only through the RPCs
--     (terminate_club, reinstate_club, payments).
--  2. A terminated club cannot be paid: record_payment and approving a
--     pending payment return club_terminated. Reinstate the club first.
--  3. A member's phone and a club's login phone (contact1_phone) never match,
--     so phone login always finds one account.

revoke update on public.clubs from anon, authenticated;
grant update (name, contact1_name, contact1_phone, contact2_name, contact2_phone)
  on public.clubs to authenticated;

create or replace function public.update_member(p_member_no text, p_fields jsonb)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  m      public.members;
  v_name text;
  v_phone text;
  v_email text;
begin
  if not public.has_perm('members.edit') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  select * into m from public.members where upper(member_no) = upper(trim(p_member_no)) for update;
  if m.id is null then
    return jsonb_build_object('ok', false, 'code', 'member_not_found');
  end if;

  if p_fields ? 'full_name' then
    v_name := regexp_replace(trim(coalesce(p_fields->>'full_name', '')), '\s+', ' ', 'g');
    if length(v_name) < 3 or length(v_name) > 100 then
      return jsonb_build_object('ok', false, 'code', 'invalid_name', 'field', 'full_name');
    end if;
    m.full_name := v_name;
  end if;
  if p_fields ? 'short_name' then
    m.short_name := nullif(trim(coalesce(p_fields->>'short_name', '')), '');
  end if;
  if p_fields ? 'phone' then
    v_phone := regexp_replace(coalesce(p_fields->>'phone', ''), '\D', '', 'g');
    if v_phone like '60%' and length(v_phone) >= 11 then v_phone := substr(v_phone, 2); end if;
    if v_phone !~ '^0[0-9]{8,10}$' then
      return jsonb_build_object('ok', false, 'code', 'invalid_phone', 'field', 'phone');
    end if;
    if exists (select 1 from public.members where phone = v_phone and id <> m.id)
       or exists (select 1 from public.clubs where contact1_phone = v_phone) then
      return jsonb_build_object('ok', false, 'code', 'phone_taken', 'field', 'phone');
    end if;
    m.phone := v_phone;
  end if;
  if p_fields ? 'email' then
    v_email := lower(trim(coalesce(p_fields->>'email', '')));
    if v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
      return jsonb_build_object('ok', false, 'code', 'invalid_email', 'field', 'email');
    end if;
    -- Sign-in email lives in auth.users; changing it here alone would break login.
    if v_email is distinct from lower(m.email) then
      return jsonb_build_object('ok', false, 'code', 'email_change_unsupported', 'field', 'email');
    end if;
  end if;
  if p_fields ? 'gender' then
    if upper(p_fields->>'gender') not in ('L', 'W') then
      return jsonb_build_object('ok', false, 'code', 'invalid_gender', 'field', 'gender');
    end if;
    m.gender := upper(p_fields->>'gender');
  end if;
  if p_fields ? 'category' then
    if length(trim(coalesce(p_fields->>'category', ''))) = 0 then
      return jsonb_build_object('ok', false, 'code', 'invalid_category', 'field', 'category');
    end if;
    m.category := trim(p_fields->>'category');
  end if;

  update public.members
     set full_name = m.full_name, short_name = m.short_name, phone = m.phone,
         gender = m.gender, category = m.category
   where id = m.id;
  return jsonb_build_object('ok', true, 'member_no', m.member_no);
end;
$$;

create or replace function public.record_payment(p_club_no text, p_method text,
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
  if c.status = 'terminated' then
    return jsonb_build_object('ok', false, 'code', 'club_terminated');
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
    if pay.club_id is not null and exists (
         select 1 from public.clubs where id = pay.club_id and status = 'terminated') then
      return jsonb_build_object('ok', false, 'code', 'club_terminated');
    end if;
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

-- Backstop for direct writes: one login phone, one account.
create or replace function public.check_login_phone()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'members' then
    if exists (select 1 from public.clubs where contact1_phone = new.phone) then
      raise exception using errcode = '23505', message = 'phone_taken',
        detail = 'This phone is a club login phone.';
    end if;
  elsif exists (select 1 from public.members where phone = new.contact1_phone) then
    raise exception using errcode = '23505', message = 'phone_taken',
      detail = 'This phone belongs to a member.';
  end if;
  return new;
end;
$$;
revoke execute on function public.check_login_phone() from public, anon, authenticated;

drop trigger if exists members_phone_not_club on public.members;
create trigger members_phone_not_club before insert or update of phone on public.members
  for each row execute function public.check_login_phone();
drop trigger if exists clubs_phone_not_member on public.clubs;
create trigger clubs_phone_not_member before insert or update of contact1_phone on public.clubs
  for each row execute function public.check_login_phone();
