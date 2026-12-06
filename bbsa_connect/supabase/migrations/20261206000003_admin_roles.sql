-- Role management: only admins may change anyone's role, and the last admin
-- can never be demoted. (Before this, the "committee manages members" policy
-- let any committee member edit the role column, including their own.)

create or replace function public.guard_member_role() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- auth.uid() is null for the service role (dashboard SQL, edge functions).
  if new.role is distinct from old.role and auth.uid() is not null
     and coalesce(public.my_role(), '') <> 'admin' then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if old.role = 'admin' and new.role is distinct from 'admin'
     and (select count(*) from public.members where role = 'admin') <= 1 then
    raise exception 'last_admin' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create trigger members_guard_role
  before update of role on public.members
  for each row execute function public.guard_member_role();

-- Admin-only: change a member's role by member number.
create or replace function public.set_member_role(p_member_no text, p_role text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  m public.members;
begin
  if coalesce(public.my_role(), '') <> 'admin' then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  if p_role not in ('member', 'official', 'committee', 'admin') then
    return jsonb_build_object('ok', false, 'code', 'bad_role');
  end if;
  select * into m from public.members where upper(member_no) = upper(trim(p_member_no)) for update;
  if m.id is null then
    return jsonb_build_object('ok', false, 'code', 'member_not_found');
  end if;
  if m.role = 'admin' and p_role <> 'admin'
     and (select count(*) from public.members where role = 'admin') <= 1 then
    return jsonb_build_object('ok', false, 'code', 'last_admin');
  end if;
  update public.members set role = p_role where id = m.id;
  return jsonb_build_object('ok', true, 'member_no', m.member_no, 'full_name', m.full_name, 'role', p_role);
end;
$$;

revoke execute on function public.set_member_role(text, text) from public, anon;
grant execute on function public.set_member_role(text, text) to authenticated;
