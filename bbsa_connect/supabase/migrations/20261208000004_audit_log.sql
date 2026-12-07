-- Change log for the Pemeriksa Kira-kira and the Pengerusi: who changed
-- money, positions, rankings and application decisions, and when.
-- Rows are written only by triggers; nobody can edit or delete them.

create table public.audit_log (
  id          bigint generated always as identity primary key,
  at          timestamptz not null default now(),
  actor_id    uuid references public.members (id) on delete set null,  -- null = system
  action      text not null,          -- insert / update / delete
  table_name  text not null,
  row_id      text,
  before      jsonb,
  after       jsonb
);
create index audit_log_at on public.audit_log (at desc);
create index audit_log_table on public.audit_log (table_name, at desc);
alter table public.audit_log enable row level security;
revoke all on public.audit_log from anon, authenticated;
grant select on public.audit_log to authenticated;
create policy "read audit" on public.audit_log for select using (public.has_perm('audit.read'));

create or replace function public.audit_row() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  b jsonb := case when tg_op = 'INSERT' then null else to_jsonb(old) end;
  a jsonb := case when tg_op = 'DELETE' then null else to_jsonb(new) end;
begin
  -- Only the columns named in the trigger argument matter for members.
  if tg_table_name = 'members' then
    b := case when b is null then null
              else jsonb_build_object('member_no', b->'member_no', 'full_name', b->'full_name',
                     'role', b->'role', 'position', b->'position', 'expires_on', b->'expires_on') end;
    a := case when a is null then null
              else jsonb_build_object('member_no', a->'member_no', 'full_name', a->'full_name',
                     'role', a->'role', 'position', a->'position', 'expires_on', a->'expires_on') end;
    if tg_op = 'UPDATE' and a = b then return null; end if;
  end if;
  if tg_table_name = 'applications' then
    -- Personal details (IC number) stay out of the log.
    b := case when b is null then null else jsonb_build_object(
           'full_name', b->'full_name', 'status', b->'status', 'review_note', b->'review_note',
           'member_id', b->'member_id') end;
    a := case when a is null then null else jsonb_build_object(
           'full_name', a->'full_name', 'status', a->'status', 'review_note', a->'review_note',
           'member_id', a->'member_id') end;
    if tg_op = 'UPDATE' and a = b then return null; end if;
  end if;
  if tg_table_name = 'tournaments' then
    if tg_op = 'UPDATE' and (old.results_published is not distinct from new.results_published) then
      return null;
    end if;
    b := case when b is null then null else jsonb_build_object(
           'title', b->'title', 'results_published', b->'results_published') end;
    a := case when a is null then null else jsonb_build_object(
           'title', a->'title', 'results_published', a->'results_published') end;
  end if;

  insert into public.audit_log (actor_id, action, table_name, row_id, before, after)
  values (public.my_member_id(), lower(tg_op), tg_table_name,
          coalesce(a->>'id', b->>'id', to_jsonb(coalesce(new, old))->>'id',
                   to_jsonb(coalesce(new, old))->>'position',
                   to_jsonb(coalesce(new, old))->>'member_id'),
          b, a);
  return null;
end;
$$;

create trigger audit_payments after insert or update or delete on public.payments
  for each row execute function public.audit_row();
create trigger audit_fee_settings after insert or update or delete on public.fee_settings
  for each row execute function public.audit_row();
create trigger audit_points_rules after insert or update or delete on public.points_rules
  for each row execute function public.audit_row();
create trigger audit_ranking_adjustments after insert or update or delete on public.ranking_adjustments
  for each row execute function public.audit_row();
create trigger audit_acting after insert or update or delete on public.acting_assignments
  for each row execute function public.audit_row();
create trigger audit_members after insert or update or delete on public.members
  for each row execute function public.audit_row();
create trigger audit_applications after update on public.applications
  for each row execute function public.audit_row();
create trigger audit_tournaments after update or delete on public.tournaments
  for each row execute function public.audit_row();

-- Readable log for the app (audit.read).
create or replace function public.audit_entries(p_table text default null, p_limit int default 200)
returns table (id bigint, at timestamptz, actor_name text, actor_member_no text, action text,
               table_name text, row_id text, before jsonb, after jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_perm('audit.read') then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return query
    select l.id, l.at, m.full_name, m.member_no, l.action, l.table_name, l.row_id, l.before, l.after
    from public.audit_log l left join public.members m on m.id = l.actor_id
    where p_table is null or l.table_name = p_table
    order by l.at desc, l.id desc
    limit least(greatest(coalesce(p_limit, 200), 1), 1000);
end;
$$;
revoke execute on function public.audit_entries(text, int) from public, anon;
grant execute on function public.audit_entries(text, int) to authenticated, service_role;
