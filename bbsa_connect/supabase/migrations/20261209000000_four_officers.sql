-- v0.4 (customer decisions 2026-12-08): only four association positions,
-- each with full access. Pengerusi, Timbalan Pengerusi, Setiausaha and
-- Bendahari can do everything and can hand any of the four positions over
-- to an incoming officer. The system admin keeps every permission.
-- Assistant positions, AJK, Pemeriksa Kira-kira and acting are removed.

delete from public.acting_assignments;
drop function if exists public.set_acting(text, date);

update public.members set position = null
 where position is not null
   and position not in ('pengerusi', 'timbalan_pengerusi', 'setiausaha', 'bendahari');

alter table public.members drop constraint if exists members_position_check;
alter table public.members add constraint members_position_check
  check (position in ('pengerusi', 'timbalan_pengerusi', 'setiausaha', 'bendahari'));

-- One holder per position.
drop index if exists public.members_single_office;
create unique index members_single_office on public.members (position)
  where position is not null;

create or replace function public.position_rank(p text) returns int
language sql immutable as $$
  select case p
    when 'pengerusi' then 1 when 'timbalan_pengerusi' then 2
    when 'setiausaha' then 3 when 'bendahari' then 4 else 99 end;
$$;

create or replace function public.acting_target(p text) returns text
language sql immutable as $$ select null::text; $$;

create or replace function public.position_perms(p text) returns text[]
language sql immutable as $$
  select case when p in ('pengerusi', 'timbalan_pengerusi', 'setiausaha', 'bendahari')
              then public.all_perms() else array[]::text[] end;
$$;

-- Admin: every permission. Officers: every permission. Official: QR checks
-- only. Everyone else: none (the legacy committee role grants nothing).
create or replace function public.my_perms() returns text[]
language sql stable security definer set search_path = public as $$
  select coalesce((
    select case
      when m.role = 'admin' then public.all_perms()
      when m.position is not null then public.position_perms(m.position)
      when m.role = 'official' then array['card.scan']
      else array[]::text[] end
    from public.members m where m.user_id = auth.uid()), array[]::text[]);
$$;

-- Hand a position over (null removes it). Taking a position someone else
-- holds moves it: the previous holder loses it.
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
  update public.members set position = p_position where id = m.id;
  return jsonb_build_object('ok', true, 'member_no', m.member_no, 'full_name', m.full_name,
                            'position', p_position, 'replaced_member_no', previous.member_no);
end;
$$;

-- my_access without acting.
create or replace function public.my_access() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'role', m.role,
    'position', m.position,
    'perms', to_jsonb(public.my_perms()))
  from public.members m where m.user_id = auth.uid();
$$;
