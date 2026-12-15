-- v0.7.1: "Presiden Kelab Gabungan" on the About Us page.
-- The president of each affiliated club, shown below the BBSA President.
-- Officers add, edit, reorder and delete them. Photos go in the public 'about' bucket.
-- The names and photos themselves are live data and are not kept in this repo.
-- Contract: CLUBS_API.md section 12.5.

create table if not exists public.club_presidents (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  club_name   text not null,
  photo_path  text,                          -- object in the public 'about' bucket
  sort        int not null default 0,        -- lowest first
  updated_by  uuid references public.members (id) on delete set null,
  updated_at  timestamptz not null default now()
);

alter table public.club_presidents enable row level security;
revoke all on public.club_presidents from anon, authenticated;
grant select on public.club_presidents to anon, authenticated;
grant insert, update, delete on public.club_presidents to authenticated;
drop policy if exists "read club presidents" on public.club_presidents;
create policy "read club presidents" on public.club_presidents for select using (true);
drop policy if exists "officers manage club presidents" on public.club_presidents;
create policy "officers manage club presidents" on public.club_presidents for all to authenticated
  using (public.has_perm('association.manage'))
  with check (public.has_perm('association.manage'));

create or replace function public.stamp_club_president() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.updated_at := now();
  new.updated_by := public.my_member_id();
  new.name := regexp_replace(trim(new.name), '\s+', ' ', 'g');
  new.club_name := regexp_replace(trim(new.club_name), '\s+', ' ', 'g');
  if length(new.name) not between 2 and 120 then
    raise exception 'bad_name' using errcode = '22023';
  end if;
  if length(new.club_name) not between 2 and 120 then
    raise exception 'bad_club_name' using errcode = '22023';
  end if;
  return new;
end;
$$;
drop trigger if exists club_presidents_stamp on public.club_presidents;
create trigger club_presidents_stamp before insert or update on public.club_presidents
  for each row execute function public.stamp_club_president();
drop trigger if exists audit_club_presidents on public.club_presidents;
create trigger audit_club_presidents after insert or update or delete on public.club_presidents
  for each row execute function public.audit_row();
