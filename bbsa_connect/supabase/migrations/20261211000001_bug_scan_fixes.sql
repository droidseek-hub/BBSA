-- v0.5.1 bug-scan fixes (bug report of 2026-12-09):
--   B2  a stale results editor can no longer overwrite newer results (results_rev);
--       a cancelled tournament takes no results;
--   B3  a new club or officer login does not see broadcasts sent before it existed;
--   C2  registration dates follow Malaysia time;
--   C5  password-reset checks are limited per identifier (reset_attempts);
--   C6  the officers' "results ready" notice links to the results ('results').

-- ------------------------------------------------------------------ B3
-- When the signed-in officer or club account was created (null for the public).
create or replace function public.my_account_created_at() returns timestamptz
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select m.created_at from public.members m where m.user_id = auth.uid()),
    (select c.created_at from public.clubs c where c.user_id = auth.uid()));
$$;
revoke execute on function public.my_account_created_at() from public;
grant execute on function public.my_account_created_at() to anon, authenticated, service_role;

drop policy if exists "own notifications" on public.notifications;
create policy "own notifications" on public.notifications for select using (
  (member_id is null and club_id is null
     and created_at >= public.my_account_created_at())
  or member_id = public.my_member_id()
  or club_id = public.my_club_id());

-- ------------------------------------------------------------------ C6
alter table public.notifications drop constraint if exists notifications_link_type_check;
alter table public.notifications add constraint notifications_link_type_check
  check (link_type in ('announcement', 'tournament', 'payment', 'gallery', 'results'));

-- ------------------------------------------------------------------ B2
alter table public.tournaments add column if not exists results_rev int not null default 0;

drop function if exists public.save_results(uuid, jsonb, boolean);
create or replace function public.save_results(p_tournament_id uuid, p_rows jsonb,
                                               p_publish boolean default null,
                                               p_expected_rev int default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  t        public.tournaments;
  r        jsonb;
  n        text;
  ids      uuid[];
  pos      int;
  label    text;
  seen     text[] := '{}';
  key      text;
  saved    int := 0;
  v_host   boolean;
  o        uuid;
begin
  v_host := not public.has_perm('results.enter') and public.is_host(p_tournament_id);
  if not public.has_perm('results.enter') and not v_host then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  select * into t from public.tournaments where id = p_tournament_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  -- A cancelled tournament takes no results (publishing would mark it completed).
  if t.status = 'cancelled' then
    return jsonb_build_object('ok', false, 'code', 'cancelled');
  end if;
  -- Someone saved since this editor loaded the results: refuse, so a stale copy
  -- never overwrites newer results. Apps before v0.5.1 send no revision.
  if p_expected_rev is not null and p_expected_rev <> t.results_rev then
    return jsonb_build_object('ok', false, 'code', 'stale_results', 'rev', t.results_rev);
  end if;
  -- The host club saves drafts only: never publishes, never edits published results.
  if v_host and (t.results_published or p_publish is not null) then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  if (t.results_published or p_publish is not null)
     and not public.has_perm('results.publish') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    return jsonb_build_object('ok', false, 'code', 'bad_rows');
  end if;

  -- Validate everything before writing.
  for r in select * from jsonb_array_elements(p_rows) loop
    pos := (r ->> 'position')::int;
    label := trim(coalesce(r ->> 'entry_label', ''));
    if pos is null or pos < 1 or pos > 64 then
      return jsonb_build_object('ok', false, 'code', 'bad_position', 'position', r ->> 'position');
    end if;
    if label = '' then
      return jsonb_build_object('ok', false, 'code', 'label_required', 'position', pos);
    end if;
    key := pos || '|' || lower(label);
    if key = any (seen) then
      return jsonb_build_object('ok', false, 'code', 'duplicate_result', 'position', pos,
                                'entry_label', label);
    end if;
    seen := seen || key;
    for n in select upper(trim(x)) from jsonb_array_elements_text(coalesce(r -> 'member_nos', '[]')) x
             where trim(x) <> '' loop
      if not exists (select 1 from public.members where member_no = n) then
        return jsonb_build_object('ok', false, 'code', 'member_not_found', 'member_no', n);
      end if;
    end loop;
  end loop;

  delete from public.tournament_results where tournament_id = p_tournament_id;

  for r in select * from jsonb_array_elements(p_rows) loop
    select coalesce(array_agg(distinct m), '{}') into ids from (
      select mm.id as m from public.members mm
        where mm.member_no in (select upper(trim(x))
                               from jsonb_array_elements_text(coalesce(r -> 'member_nos', '[]')) x)
      union
      select mm.id from public.members mm
        where mm.id::text in (select x from jsonb_array_elements_text(coalesce(r -> 'member_ids', '[]')) x)
    ) s;
    insert into public.tournament_results (tournament_id, position, entry_label, member_ids)
    values (p_tournament_id, (r ->> 'position')::int, trim(r ->> 'entry_label'), ids);
    saved := saved + 1;
  end loop;

  update public.tournaments set results_rev = results_rev + 1 where id = p_tournament_id;

  if p_publish is not null then
    update public.tournaments
       set results_published = p_publish,
           status = case when p_publish then 'completed' else status end
     where id = p_tournament_id;
  end if;

  if v_host then
    for o in select x from public.members_with_perm('tournaments.manage') x loop
      perform public.notify_member(o, 'Keputusan ' || t.title || ' sedia untuk diterbitkan',
        'Kelab penganjur telah memasukkan keputusan ' || t.title
          || '. Sila semak dan terbitkan di Urus Kejohanan.', 'results', p_tournament_id);
    end loop;
  end if;

  return jsonb_build_object('ok', true, 'saved', saved,
                            'published', coalesce(p_publish, t.results_published),
                            'rev', t.results_rev + 1);
end;
$$;

revoke execute on function public.save_results(uuid, jsonb, boolean, int) from public, anon;
grant execute on function public.save_results(uuid, jsonb, boolean, int) to authenticated, service_role;

-- ------------------------------------------------------------------ C2
-- current_date and the 45+ birth-year rule inside register_entry use Malaysia time.
alter function public.register_entry(uuid, text, text, jsonb) set timezone to 'Asia/Kuching';

-- ------------------------------------------------------------------ C5
-- One row per reset request; the reset-password function allows 5 per
-- identifier per hour. Only the service role reads or writes it.
create table if not exists public.reset_attempts (
  key text not null,
  at  timestamptz not null default now()
);
create index if not exists reset_attempts_key_at on public.reset_attempts (key, at);
alter table public.reset_attempts enable row level security;
revoke all on public.reset_attempts from anon, authenticated;
