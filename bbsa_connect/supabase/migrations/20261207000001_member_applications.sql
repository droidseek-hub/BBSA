-- Membership applications ("Daftar Ahli Baharu").
--
--   submit_application(...)  anyone: validated, normalised, de-duplicated
--   application_status(id)   anyone with the reference: status (+ member no.)
--   members-admin function   committee: approve_application / reject_application
--
-- Direct inserts into applications are closed so every application passes
-- the server checks. See supabase/REGISTRATION_API.md for the app contract.

drop policy if exists "anyone applies" on public.applications;
revoke all on public.applications from anon;

-- One open application per IC number, phone and email (also guards races).
create unique index if not exists applications_pending_ic
  on public.applications (ic_no) where status = 'pending';
create unique index if not exists applications_pending_phone
  on public.applications (phone) where status = 'pending';
create unique index if not exists applications_pending_email
  on public.applications (lower(email)) where status = 'pending';

create or replace function public.submit_application(
  p_full_name text,
  p_ic_no     text,
  p_phone     text,
  p_email     text,
  p_gender    text
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_name   text := regexp_replace(trim(coalesce(p_full_name, '')), '\s+', ' ', 'g');
  v_ic     text := regexp_replace(coalesce(p_ic_no, ''), '\D', '', 'g');
  v_phone  text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
  v_email  text := lower(trim(coalesce(p_email, '')));
  v_gender text := upper(trim(coalesce(p_gender, '')));
  v_app    public.applications;
begin
  -- +60 12-345 6789 -> 0123456789 (same rule as sign-in by phone)
  if v_phone like '60%' and length(v_phone) >= 11 then
    v_phone := substr(v_phone, 2);
  end if;

  if length(v_name) < 3 or length(v_name) > 100 then
    return jsonb_build_object('ok', false, 'code', 'invalid_name', 'field', 'full_name');
  end if;
  if length(v_ic) <> 12 then
    return jsonb_build_object('ok', false, 'code', 'invalid_ic', 'field', 'ic_no');
  end if;
  if v_phone !~ '^0[0-9]{8,10}$' then
    return jsonb_build_object('ok', false, 'code', 'invalid_phone', 'field', 'phone');
  end if;
  if length(v_email) > 254 or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    return jsonb_build_object('ok', false, 'code', 'invalid_email', 'field', 'email');
  end if;
  if v_gender not in ('L', 'W') then
    return jsonb_build_object('ok', false, 'code', 'invalid_gender', 'field', 'gender');
  end if;

  -- Already a member? (by phone, email, or an approved application's IC)
  if exists (select 1 from public.members where phone = v_phone) then
    return jsonb_build_object('ok', false, 'code', 'already_member', 'field', 'phone');
  end if;
  if exists (select 1 from public.members where lower(email) = v_email) then
    return jsonb_build_object('ok', false, 'code', 'already_member', 'field', 'email');
  end if;
  if exists (select 1 from public.applications where ic_no = v_ic and status = 'approved') then
    return jsonb_build_object('ok', false, 'code', 'already_member', 'field', 'ic_no');
  end if;

  -- An application is already waiting for review?
  if exists (select 1 from public.applications
             where status = 'pending'
               and (ic_no = v_ic or phone = v_phone or lower(email) = v_email)) then
    return jsonb_build_object('ok', false, 'code', 'already_pending');
  end if;

  insert into public.applications (full_name, ic_no, phone, email, gender)
  values (v_name, v_ic, v_phone, v_email, v_gender)
  returning * into v_app;

  return jsonb_build_object('ok', true, 'reference', v_app.id,
                            'status', v_app.status, 'submitted_at', v_app.submitted_at);
exception when unique_violation then
  return jsonb_build_object('ok', false, 'code', 'already_pending');
end;
$$;

revoke execute on function public.submit_application(text, text, text, text, text) from public;
grant execute on function public.submit_application(text, text, text, text, text)
  to anon, authenticated, service_role;

-- Status lookup by reference; now also gives the member number once approved.
drop function if exists public.application_status(uuid);
create function public.application_status(app_id uuid)
returns table (status text, review_note text, submitted_at timestamptz,
               reviewed_at timestamptz, member_no text)
language sql stable security definer set search_path = public as $$
  select a.status, a.review_note, a.submitted_at, a.reviewed_at, m.member_no
  from public.applications a
  left join public.members m on m.id = a.member_id
  where a.id = app_id;
$$;

revoke execute on function public.application_status(uuid) from public;
grant execute on function public.application_status(uuid) to anon, authenticated, service_role;
