-- v0.7.1: fixes from the December 2026 bug scan. Contract: CLUBS_API.md section 14.
--  1. Views in `public` are read only (they bypass row level security).
--  2. An officer can hand over their own position.
--  3. Officers see only their own notices and the broadcasts.
--  4. Login phones are stored as digits, whatever the officer types.
--  5. Deleting a club or a member also deletes its sign-in account.
--  6. Membership status and renewal use Malaysia dates.
--  7. Receipts of a deleted tournament are found for the retention job.
--  8. Officers cannot delete an admin, and the last admin cannot be deleted.

-- ============================================================ 1. read-only views
-- Both views run as their owner, so row level security does not apply to them.
-- They are for reading only.
revoke insert, update, delete on public.association_committee, public.player_rankings
  from anon, authenticated;
-- New tables and views no longer get write access by default: grant it explicitly.
alter default privileges in schema public
  revoke insert, update, delete on tables from anon, authenticated;

-- ============================================================ 2. position handover
-- Clearing the caller's own position removes their permission before the new holder
-- is set, so assign_position (which has already checked the caller) names the new
-- holder in a setting that lasts for this transaction only.
create or replace function public.guard_member_role() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null then          -- service role (dashboard, functions) is trusted
    if new.role is distinct from old.role
       and (new.role = 'admin' or old.role = 'admin')
       and coalesce(public.my_role(), '') <> 'admin' then
      raise exception 'not_authorized' using errcode = '42501';
    end if;
    if (new.role is distinct from old.role
        or (new.position is distinct from old.position
            and coalesce(current_setting('bbsa.position_for', true), '') <> new.id::text))
       and not public.has_perm('positions.assign') then
      raise exception 'not_authorized' using errcode = '42501';
    end if;
    if new.expires_on is distinct from old.expires_on
       and not public.has_perm('payments.confirm') then
      raise exception 'not_authorized' using errcode = '42501';
    end if;
  end if;
  if old.role = 'admin' and new.role is distinct from 'admin'
     and (select count(*) from public.members where role = 'admin') <= 1 then
    raise exception 'last_admin' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create or replace function public.assign_position(p_member_no text, p_position text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  m        public.members;
  previous public.members;
begin
  if not public.has_perm('positions.assign') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  if p_position is not null and public.position_rank(p_position) = 99 then
    return jsonb_build_object('ok', false, 'code', 'bad_position');
  end if;
  select * into m from public.members where upper(member_no) = upper(trim(p_member_no)) for update;
  if m.id is null then
    return jsonb_build_object('ok', false, 'code', 'member_not_found');
  end if;
  if p_position is not null then
    select * into previous from public.members
     where position = p_position and id <> m.id for update;
    if previous.id is not null then
      update public.members set position = null where id = previous.id;
    end if;
  end if;
  perform set_config('bbsa.position_for', m.id::text, true);
  update public.members set position = p_position where id = m.id;
  perform set_config('bbsa.position_for', '', true);
  return jsonb_build_object('ok', true, 'member_no', m.member_no, 'full_name', m.full_name,
                            'position', p_position, 'replaced_member_no', previous.member_no);
end;
$$;

-- ============================================================ 3. notices
-- Officers read every club's and every officer's notices through this policy, could
-- not mark them read, and so the bell never cleared. "own notifications" is enough.
drop policy if exists "staff read notifications" on public.notifications;

-- ============================================================ 4. login phones
-- complaint_phone_key (v0.7) has the same rule as the login function: digits only,
-- +60 / 60 written as 0.
create or replace function public.check_login_phone() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'members' then
    new.phone := public.complaint_phone_key(new.phone);
    if exists (select 1 from public.clubs where contact1_phone = new.phone) then
      raise exception using errcode = '23505', message = 'phone_taken',
        detail = 'This phone is a club login phone.';
    end if;
  else
    new.contact1_phone := public.complaint_phone_key(new.contact1_phone);
    new.contact2_phone := nullif(public.complaint_phone_key(new.contact2_phone), '');
    if length(new.contact1_phone) < 9 or length(new.contact2_phone) < 9 then
      raise exception using errcode = '22023', message = 'invalid_phone';
    end if;
    if exists (select 1 from public.members where phone = new.contact1_phone) then
      raise exception using errcode = '23505', message = 'phone_taken',
        detail = 'This phone belongs to a member.';
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists clubs_phone_not_member on public.clubs;
create trigger clubs_phone_not_member
  before insert or update of contact1_phone, contact2_phone on public.clubs
  for each row execute function public.check_login_phone();

-- Phones already stored with spaces, dashes or +60. A row that cannot be fixed
-- (too short, or the number is taken) is left as it is.
do $$
declare
  r record;
begin
  for r in select id from public.members where phone <> public.complaint_phone_key(phone) loop
    begin
      update public.members set phone = phone where id = r.id;
    exception when others then
      raise notice 'member % phone left unchanged: %', r.id, sqlerrm;
    end;
  end loop;
  for r in select id from public.clubs
            where contact1_phone <> public.complaint_phone_key(contact1_phone)
               or contact2_phone <> public.complaint_phone_key(contact2_phone) loop
    begin
      update public.clubs set contact1_phone = contact1_phone where id = r.id;
    exception when others then
      raise notice 'club % phone left unchanged: %', r.id, sqlerrm;
    end;
  end loop;
end;
$$;

-- ============================================================ 5. sign-in accounts
-- Without this, a deleted club's email stayed in use (email_taken) and its login lived on.
create or replace function public.drop_sign_in() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if old.user_id is not null then
    delete from auth.users where id = old.user_id;
  end if;
  return null;
end;
$$;
revoke execute on function public.drop_sign_in() from public, anon, authenticated;
drop trigger if exists clubs_drop_sign_in on public.clubs;
create trigger clubs_drop_sign_in after delete on public.clubs
  for each row execute function public.drop_sign_in();
drop trigger if exists members_drop_sign_in on public.members;
create trigger members_drop_sign_in after delete on public.members
  for each row execute function public.drop_sign_in();

-- ============================================================ 6. Malaysia dates
-- current_date is UTC: until 8 am on 1 January it was still last year, so a fee
-- confirmed then was valid to a day already past.
create or replace function public.member_status(expires date) returns text
language sql stable as $$
  select case
    when expires is null then 'tidak_aktif'
    when expires >= (now() at time zone 'Asia/Kuching')::date then 'aktif'
    else 'tamat'
  end;
$$;

create or replace function public.renewal_until(current_expiry date) returns date
language sql stable as $$
  select make_date(
    case when current_expiry is not null
              and current_expiry >= (now() at time zone 'Asia/Kuching')::date
         then extract(year from current_expiry)::int + 1
         else extract(year from now() at time zone 'Asia/Kuching')::int end, 12, 31);
$$;

-- ============================================================ 7. orphan receipts
-- Deleting a tournament removes its entries, so expired_entry_receipts never finds
-- their receipt files again. Kept a day, so a fresh upload is never lost.
create or replace function public.orphan_entry_receipts() returns text[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(o.name), '{}')
    from storage.objects o
   where o.bucket_id = 'entry_receipts'
     and o.created_at < now() - interval '1 day'
     and not exists (select 1 from public.tournament_entries e
                      where e.id::text = split_part(o.name, '/', 1));
$$;
revoke execute on function public.orphan_entry_receipts() from public, anon, authenticated;
grant execute on function public.orphan_entry_receipts() to service_role;

-- ============================================================ 8. admin deletion
-- guard_member_role protects an admin's role, but a delete went around it.
create or replace function public.guard_member_delete() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if old.role = 'admin' then
    if auth.uid() is not null and coalesce(public.my_role(), '') <> 'admin' then
      raise exception 'not_authorized' using errcode = '42501';
    end if;
    if (select count(*) from public.members where role = 'admin') <= 1 then
      raise exception 'last_admin' using errcode = 'P0001';
    end if;
  end if;
  return old;
end;
$$;
revoke execute on function public.guard_member_delete() from public, anon, authenticated;
drop trigger if exists members_guard_delete on public.members;
create trigger members_guard_delete before delete on public.members
  for each row execute function public.guard_member_delete();
