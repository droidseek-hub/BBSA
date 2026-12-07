-- Association positions and the permissions they grant (see AGENTS.md).
--
--   members.position   one association position per person (null = none)
--   acting_assignments an assistant acting for their superior until a date
--   my_perms()         every permission the signed-in user holds
--   has_perm(p)        true when the signed-in user holds permission p
--
-- members.role stays for system access: 'admin' (system administrator, every
-- permission), 'official' (QR checks at events), 'committee' (legacy: AJK
-- permissions when no position is set) and 'member'.

alter table public.members add column position text
  check (position in ('pengerusi', 'timbalan_pengerusi', 'setiausaha', 'penolong_setiausaha',
                      'bendahari', 'penolong_bendahari', 'ajk', 'pemeriksa_kira_kira'));

-- One holder per office; AJK has many.
create unique index members_single_office on public.members (position)
  where position is not null and position <> 'ajk';

-- Display order on the AJK BBSA page.
create or replace function public.position_rank(p text) returns int
language sql immutable as $$
  select case p
    when 'pengerusi' then 1 when 'timbalan_pengerusi' then 2
    when 'setiausaha' then 3 when 'penolong_setiausaha' then 4
    when 'bendahari' then 5 when 'penolong_bendahari' then 6
    when 'pemeriksa_kira_kira' then 7 when 'ajk' then 8 else 99 end;
$$;

-- The superior an assistant may act for.
create or replace function public.acting_target(p text) returns text
language sql immutable as $$
  select case p
    when 'timbalan_pengerusi'  then 'pengerusi'
    when 'penolong_setiausaha' then 'setiausaha'
    when 'penolong_bendahari'  then 'bendahari' end;
$$;

create table public.acting_assignments (
  member_id   uuid primary key references public.members (id) on delete cascade,
  acting_as   text not null,
  until       date not null,
  granted_by  uuid references public.members (id) on delete set null,
  created_at  timestamptz not null default now()
);
alter table public.acting_assignments enable row level security;

-- --------------------------------------------------------- permissions
create or replace function public.all_perms() returns text[]
language sql immutable as $$
  select array[
    'applications.review', 'members.view', 'members.edit', 'members.create', 'members.delete',
    'positions.assign', 'fees.settings', 'payments.view', 'payments.record', 'payments.confirm',
    'payments.void', 'tournaments.manage', 'results.enter', 'results.publish', 'rankings.adjust',
    'announcements.manage', 'gallery.upload', 'gallery.delete', 'association.manage',
    'audit.read', 'card.scan'];
$$;

create or replace function public.position_perms(p text) returns text[]
language sql immutable as $$
  select case p
    when 'pengerusi' then public.all_perms()
    when 'timbalan_pengerusi' then array[
      'applications.review', 'members.view', 'members.edit', 'members.create',
      'payments.view', 'payments.record', 'payments.confirm',
      'tournaments.manage', 'results.enter', 'results.publish',
      'announcements.manage', 'gallery.upload', 'gallery.delete', 'association.manage',
      'audit.read', 'card.scan']
    when 'setiausaha' then array[
      'applications.review', 'members.view', 'members.edit', 'members.create',
      'tournaments.manage', 'results.enter', 'results.publish',
      'announcements.manage', 'gallery.upload', 'gallery.delete', 'association.manage',
      'card.scan']
    when 'penolong_setiausaha' then array[
      'applications.review', 'members.view', 'members.edit', 'members.create',
      'tournaments.manage', 'results.enter',
      'announcements.manage', 'gallery.upload', 'association.manage', 'card.scan']
    when 'bendahari' then array[
      'members.view', 'fees.settings', 'payments.view', 'payments.record',
      'payments.confirm', 'payments.void', 'audit.read', 'card.scan']
    when 'penolong_bendahari' then array[
      'members.view', 'payments.view', 'payments.record', 'card.scan']
    when 'ajk' then array[
      'tournaments.manage', 'results.enter', 'gallery.upload', 'card.scan']
    when 'pemeriksa_kira_kira' then array[
      'members.view', 'payments.view', 'audit.read']
    else array[]::text[] end;
$$;

create or replace function public.my_perms() returns text[]
language sql stable security definer set search_path = public as $$
  with me as (
    select id, role, position from public.members where user_id = auth.uid()
  ), held as (
    select position as p from me where position is not null
    union select 'ajk' from me where position is null and role = 'committee'
    union select a.acting_as from public.acting_assignments a join me on a.member_id = me.id
          where a.until >= current_date
  )
  select case
    when exists (select 1 from me where role = 'admin') then public.all_perms()
    else coalesce((
      select array_agg(distinct x order by x) from (
        select unnest(public.position_perms(p)) as x from held
        union select 'card.scan' from me where role = 'official'
      ) s), array[]::text[])
  end;
$$;

create or replace function public.has_perm(p text) returns boolean
language sql stable security definer set search_path = public as $$
  select p = any(public.my_perms());
$$;

-- Any signed-in BBSA member (approved), whatever their fee status.
create or replace function public.is_member() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.members where user_id = auth.uid());
$$;

-- Back-compat: "has any management permission".
create or replace function public.is_committee() returns boolean
language sql stable security definer set search_path = public as $$
  select cardinality(public.my_perms()) > 0
     and public.my_perms() <> array['card.scan'];
$$;

-- What the app needs to build its menus.
create or replace function public.my_access() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'role', m.role,
    'position', m.position,
    'acting_as', (select a.acting_as from public.acting_assignments a
                  where a.member_id = m.id and a.until >= current_date),
    'acting_until', (select a.until from public.acting_assignments a
                     where a.member_id = m.id and a.until >= current_date),
    'perms', to_jsonb(public.my_perms()))
  from public.members m where m.user_id = auth.uid();
$$;

-- ------------------------------------------------- role / position guard
-- Replaces the admin-only role guard: positions need positions.assign,
-- making someone admin needs admin, and the last admin stays admin.
create or replace function public.guard_member_role() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null then          -- service role (dashboard, functions) is trusted
    if new.role is distinct from old.role
       and (new.role = 'admin' or old.role = 'admin')
       and coalesce(public.my_role(), '') <> 'admin' then
      raise exception 'not_authorized' using errcode = '42501';
    end if;
    if (new.role is distinct from old.role or new.position is distinct from old.position)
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

drop trigger if exists members_guard_role on public.members;
create trigger members_guard_role
  before update of role, position, expires_on on public.members
  for each row execute function public.guard_member_role();

-- set_member_role: system roles. Admin may grant anything; positions.assign
-- holders may switch between member / official / committee.
create or replace function public.set_member_role(p_member_no text, p_role text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  m public.members;
begin
  if p_role not in ('member', 'official', 'committee', 'admin') then
    return jsonb_build_object('ok', false, 'code', 'bad_role');
  end if;
  if not public.has_perm('positions.assign')
     or (p_role = 'admin' and coalesce(public.my_role(), '') <> 'admin') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  select * into m from public.members where upper(member_no) = upper(trim(p_member_no)) for update;
  if m.id is null then
    return jsonb_build_object('ok', false, 'code', 'member_not_found');
  end if;
  if m.role = 'admin' and coalesce(public.my_role(), '') <> 'admin' then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  if m.role = 'admin' and p_role <> 'admin'
     and (select count(*) from public.members where role = 'admin') <= 1 then
    return jsonb_build_object('ok', false, 'code', 'last_admin');
  end if;
  update public.members set role = p_role where id = m.id;
  return jsonb_build_object('ok', true, 'member_no', m.member_no, 'full_name', m.full_name, 'role', p_role);
end;
$$;

-- Give someone an association position (null removes it). Taking an office
-- that someone else holds moves it: the previous holder loses it.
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

  if p_position is not null and p_position <> 'ajk' then
    select * into previous from public.members
     where position = p_position and id <> m.id for update;
    if previous.id is not null then
      update public.members set position = null where id = previous.id;
      delete from public.acting_assignments where member_id = previous.id;
    end if;
  end if;

  update public.members set position = p_position where id = m.id;
  delete from public.acting_assignments
   where member_id = m.id and acting_as is distinct from public.acting_target(p_position);
  return jsonb_build_object('ok', true, 'member_no', m.member_no, 'full_name', m.full_name,
                            'position', p_position, 'replaced_member_no', previous.member_no);
end;
$$;

-- Let an assistant act for their superior until a date (inclusive);
-- p_until null ends acting now.
create or replace function public.set_acting(p_member_no text, p_until date)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  m      public.members;
  target text;
begin
  if not public.has_perm('positions.assign') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  select * into m from public.members where upper(member_no) = upper(trim(p_member_no));
  if m.id is null then
    return jsonb_build_object('ok', false, 'code', 'member_not_found');
  end if;
  if p_until is null then
    delete from public.acting_assignments where member_id = m.id;
    return jsonb_build_object('ok', true, 'member_no', m.member_no, 'acting_as', null);
  end if;
  target := public.acting_target(m.position);
  if target is null then
    return jsonb_build_object('ok', false, 'code', 'cannot_act');
  end if;
  if p_until < current_date or p_until > current_date + 366 then
    return jsonb_build_object('ok', false, 'code', 'bad_date');
  end if;
  insert into public.acting_assignments (member_id, acting_as, until, granted_by)
  values (m.id, target, p_until, public.my_member_id())
  on conflict (member_id) do update
    set acting_as = excluded.acting_as, until = excluded.until,
        granted_by = excluded.granted_by, created_at = now();
  return jsonb_build_object('ok', true, 'member_no', m.member_no,
                            'acting_as', target, 'until', p_until);
end;
$$;

-- Edit a member's details (not role, position, expiry or member number).
-- Only keys present in p_fields change.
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
    if exists (select 1 from public.members where phone = v_phone and id <> m.id) then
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

-- AJK BBSA page, built from positions. Public: names, positions, photos only.
create or replace view public.association_committee
with (security_invoker = false) as
select m.id as member_id, m.member_no, coalesce(m.short_name, m.full_name) as name,
       m.position, public.position_rank(m.position) as sort, m.photo_url
from public.members m
where m.position is not null
order by public.position_rank(m.position), m.full_name;

grant select on public.association_committee to anon, authenticated;

revoke execute on function public.my_perms() from public;
revoke execute on function public.has_perm(text) from public;
revoke execute on function public.is_member() from public;
revoke execute on function public.my_access() from public, anon;
revoke execute on function public.set_member_role(text, text) from public, anon;
revoke execute on function public.assign_position(text, text) from public, anon;
revoke execute on function public.set_acting(text, date) from public, anon;
revoke execute on function public.update_member(text, jsonb) from public, anon;
grant execute on function public.my_perms(), public.has_perm(text), public.is_member()
  to anon, authenticated, service_role;
grant execute on function public.my_access(), public.set_member_role(text, text),
  public.assign_position(text, text), public.set_acting(text, date),
  public.update_member(text, jsonb) to authenticated, service_role;

-- Acting assignments: holders and anyone who can assign see them.
create policy "read acting" on public.acting_assignments for select
  using (member_id = public.my_member_id() or public.has_perm('positions.assign'));
revoke insert, update, delete on public.acting_assignments from anon, authenticated;

-- QR checks: anyone with card.scan (positions, officials, admin).
create or replace function public.verify_member(p_member_no text)
returns table (member_no text, full_name text, category text, photo_url text,
               status text, expires_on date)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_perm('card.scan') then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return query
    select m.member_no, m.full_name, m.category, m.photo_url,
           public.member_status(m.expires_on), m.expires_on
    from public.members m where upper(m.member_no) = upper(trim(p_member_no));
end;
$$;
