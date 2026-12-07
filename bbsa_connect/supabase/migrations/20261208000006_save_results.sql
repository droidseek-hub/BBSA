-- Save a tournament's results in one transaction. Players are given by member
-- number and resolved here, so AJK (who cannot read the members table) can link
-- them. The whole result list is replaced; nothing is written if any row is bad.
--
-- p_rows: [{"position": 1, "entry_label": "Ali / Abu",
--           "member_nos": ["BBSA-0001"], "member_ids": ["<uuid>"]}]
--   member_ids keeps links already stored (players without a number in the form).
-- p_publish: null leaves publishing alone; true publishes (and marks the
--   tournament completed); false un-publishes. Both need results.publish.

create or replace function public.save_results(p_tournament_id uuid, p_rows jsonb,
                                               p_publish boolean default null)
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
begin
  if not public.has_perm('results.enter') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  select * into t from public.tournaments where id = p_tournament_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'not_found');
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

  if p_publish is not null then
    update public.tournaments
       set results_published = p_publish,
           status = case when p_publish then 'completed' else status end
     where id = p_tournament_id;
  end if;

  return jsonb_build_object('ok', true, 'saved', saved,
                            'published', coalesce(p_publish, t.results_published));
end;
$$;

revoke execute on function public.save_results(uuid, jsonb, boolean) from public, anon;
grant execute on function public.save_results(uuid, jsonb, boolean) to authenticated, service_role;
