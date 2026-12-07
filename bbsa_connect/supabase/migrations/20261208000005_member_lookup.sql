-- Player lookup for result entry and tournament work. AJK can enter results
-- but do not hold members.view, so they get this narrow search instead:
-- member number, name and gender only (no phone, email or IC).

create or replace function public.search_members(p_query text, p_limit int default 20)
returns table (member_id uuid, member_no text, full_name text, short_name text,
               gender text, status text)
language plpgsql stable security definer set search_path = public as $$
declare
  q text := trim(coalesce(p_query, ''));
begin
  if not (public.has_perm('results.enter') or public.has_perm('tournaments.manage')
          or public.has_perm('members.view')) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if length(q) < 2 then
    return;
  end if;
  return query
    select m.id, m.member_no, m.full_name, m.short_name, m.gender,
           public.member_status(m.expires_on)
    from public.members m
    where m.member_no ilike '%' || q || '%'
       or m.full_name ilike '%' || q || '%'
       or m.short_name ilike '%' || q || '%'
    order by (upper(m.member_no) = upper(q)) desc, m.full_name
    limit least(greatest(coalesce(p_limit, 20), 1), 50);
end;
$$;

revoke execute on function public.search_members(text, int) from public, anon;
grant execute on function public.search_members(text, int) to authenticated, service_role;
