-- v0.7.1: fixes from the second bug scan. Contract: CLUBS_API.md sections 12.5 and 14.
--  1. Results cannot be published without a winner (no_results).
--  2. Cancelling a team twice sends the host club one notice.
--  3. order_club_presidents saves the whole order in one step.
--  4. A team cannot register while the tournament is being cancelled, closed or repriced.

-- ============================================================ 1. results
CREATE OR REPLACE FUNCTION public.save_results(p_tournament_id uuid, p_rows jsonb, p_publish boolean DEFAULT NULL::boolean, p_expected_rev integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  -- Published results need at least one winner; an empty draft is fine.
  if jsonb_array_length(p_rows) = 0 and coalesce(p_publish, t.results_published) then
    return jsonb_build_object('ok', false, 'code', 'no_results');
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
$function$;

-- ============================================================ 2. cancel a team
CREATE OR REPLACE FUNCTION public.cancel_entry(p_entry_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  e       public.tournament_entries;
  t       public.tournaments;
  officer boolean := public.has_perm('tournaments.manage');
begin
  select * into e from public.tournament_entries where id = p_entry_id;
  if not officer and (e.id is null or not public.is_host(e.tournament_id)) then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  if e.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  update public.tournament_entries set status = 'cancelled'
   where id = p_entry_id and status <> 'cancelled' returning * into e;
  if not found then                       -- already cancelled: no second notice
    return jsonb_build_object('ok', true, 'entry_id', p_entry_id, 'status', 'cancelled');
  end if;
  select * into t from public.tournaments where id = e.tournament_id;
  if officer and t.host_club_id is not null then
    perform public.notify_club(t.host_club_id, 'Penyertaan dibatalkan oleh BBSA',
      'Pasukan ' || e.team_name || ' dalam ' || t.title || ' telah dibatalkan oleh BBSA.',
      'tournament', t.id);
  end if;
  return jsonb_build_object('ok', true, 'entry_id', e.id, 'status', e.status);
end;
$function$;

-- ============================================================ 3. order of the presidents
create or replace function public.order_club_presidents(p_ids uuid[]) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_perm('association.manage') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  update public.club_presidents p set sort = x.ord
    from unnest(p_ids) with ordinality x(id, ord)
   where p.id = x.id and p.sort <> x.ord;
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.order_club_presidents(uuid[]) from public, anon;
grant execute on function public.order_club_presidents(uuid[]) to authenticated;

-- ============================================================ 4. registration
CREATE OR REPLACE FUNCTION public.register_entry(p_tournament_id uuid, p_team_name text, p_contact_phone text, p_players jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
 SET "TimeZone" TO 'Asia/Kuching'
AS $function$
declare
  t        public.tournaments;
  v_team   text := nullif(regexp_replace(trim(coalesce(p_team_name, '')), '\s+', ' ', 'g'), '');
  v_phone  text := regexp_replace(coalesce(p_contact_phone, ''), '\D', '', 'g');
  v_size   int;
  i        int;
  pl       jsonb;
  v_name   text;
  v_type   text;
  v_id     text;
  v_cty    text;
  v_gender text;
  v_by     int;
  yy       int;
  this_yy  int := extract(year from current_date)::int % 100;
  names    text[] := '{}';
  types    text[] := '{}';
  ids      text[] := '{}';
  ctys     text[] := '{}';
  genders  text[] := '{}';
  years    int[]  := '{}';
  t_year   int;
  n45      int;
  nw       int;
  v_entry  uuid;
begin
  -- Locked until this registration is saved, so a cancellation, closing or fee change
  -- made meanwhile is either seen here or waits. Teams do not block each other.
  select * into t from public.tournaments where id = p_tournament_id for share;
  if t.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if t.category is null then
    return jsonb_build_object('ok', false, 'code', 'no_category');
  end if;
  if t.status <> 'upcoming' or t.starts_on < current_date
     or (t.registration_opens is not null and now() < t.registration_opens)
     or (t.registration_closes is not null and now() > t.registration_closes) then
    return jsonb_build_object('ok', false, 'code', 'closed');
  end if;
  if v_team is null then
    return jsonb_build_object('ok', false, 'code', 'team_name_required');
  end if;
  if length(v_phone) < 8 then
    return jsonb_build_object('ok', false, 'code', 'phone_required');
  end if;
  v_size := public.category_size(t.category);
  if p_players is null or jsonb_typeof(p_players) <> 'array'
     or jsonb_array_length(p_players) <> v_size then
    return jsonb_build_object('ok', false, 'code', 'team_size', 'team_size', v_size);
  end if;

  -- One registration at a time per tournament (duplicates and capacity).
  perform pg_advisory_xact_lock(hashtextextended(p_tournament_id::text, 0));

  for i in 0 .. v_size - 1 loop
    pl := p_players -> i;
    v_name := nullif(regexp_replace(trim(coalesce(pl ->> 'full_name', '')), '\s+', ' ', 'g'), '');
    if v_name is null then
      return jsonb_build_object('ok', false, 'code', 'name_required', 'index', i);
    end if;
    v_type := coalesce(nullif(pl ->> 'id_type', ''), 'mykad');
    if v_type = 'mykad' then
      v_id := regexp_replace(coalesce(pl ->> 'id_no', ''), '[\s-]', '', 'g');
      if v_id !~ '^\d{12}$' or substr(v_id, 3, 2)::int not between 1 and 12
         or substr(v_id, 5, 2)::int not between 1 and 31 then
        return jsonb_build_object('ok', false, 'code', 'bad_id', 'index', i);
      end if;
      yy := substr(v_id, 1, 2)::int;
      v_by := case when yy > this_yy then 1900 + yy else 2000 + yy end;
      v_gender := case when substr(v_id, 12, 1)::int % 2 = 1 then 'L' else 'W' end;
      v_cty := 'Malaysia';
    elsif v_type = 'other' then
      -- Letters and digits only, so 'A 987-6543' and 'A9876543' are one ID.
      v_id := upper(regexp_replace(coalesce(pl ->> 'id_no', ''), '[^A-Za-z0-9]', '', 'g'));
      if v_id !~ '^[A-Z0-9]{4,20}$' then
        return jsonb_build_object('ok', false, 'code', 'bad_id', 'index', i);
      end if;
      v_cty := nullif(regexp_replace(trim(coalesce(pl ->> 'country', '')), '\s+', ' ', 'g'), '');
      if v_cty is null then
        return jsonb_build_object('ok', false, 'code', 'country_required', 'index', i);
      end if;
      -- Malaysians register with MyKad, so age and gender come from the IC.
      if v_id ~ '^\d{12}$' or lower(v_cty) in ('malaysia', 'my') then
        return jsonb_build_object('ok', false, 'code', 'use_mykad', 'index', i);
      end if;
      v_by := case when coalesce(pl ->> 'birth_year', '') ~ '^\d{4}$'
                   then (pl ->> 'birth_year')::int end;
      if v_by is null or v_by < 1900 or v_by > extract(year from current_date)::int then
        return jsonb_build_object('ok', false, 'code', 'bad_birth_year', 'index', i);
      end if;
      v_gender := upper(coalesce(pl ->> 'gender', ''));
      if v_gender not in ('L', 'W') then
        return jsonb_build_object('ok', false, 'code', 'bad_gender', 'index', i);
      end if;
    else
      return jsonb_build_object('ok', false, 'code', 'bad_id', 'index', i);
    end if;
    if v_id = any (ids) or exists (
         select 1 from public.entry_players ep
           join public.tournament_entries e on e.id = ep.entry_id
          where ep.tournament_id = t.id and e.status = 'confirmed' and ep.id_no = v_id) then
      return jsonb_build_object('ok', false, 'code', 'duplicate_player', 'index', i);
    end if;
    names := names || v_name; types := types || v_type; ids := ids || v_id;
    ctys := ctys || v_cty; genders := genders || v_gender; years := years || v_by;
  end loop;

  t_year := extract(year from t.starts_on)::int;
  select count(*) filter (where t_year - y >= 45) into n45 from unnest(years) y;
  select count(*) filter (where g = 'W') into nw from unnest(genders) g;
  if t.category in ('veteran', 'triple_veteran') and n45 <> v_size then
    return jsonb_build_object('ok', false, 'code', 'category_rule', 'rule', 'veteran_age');
  elsif t.category = 'veteran_mix' and n45 <> 1 then
    return jsonb_build_object('ok', false, 'code', 'category_rule', 'rule', 'veteran_mix');
  elsif t.category = 'triple_mix' and nw not in (1, 2) then
    return jsonb_build_object('ok', false, 'code', 'category_rule', 'rule', 'mix_gender');
  elsif t.category = 'wanita' and nw <> v_size then
    return jsonb_build_object('ok', false, 'code', 'category_rule', 'rule', 'wanita_only');
  end if;

  if t.capacity is not null and (select count(*) from public.tournament_entries
                                  where tournament_id = t.id and status = 'confirmed') >= t.capacity then
    return jsonb_build_object('ok', false, 'code', 'full');
  end if;

  insert into public.tournament_entries (tournament_id, team_name, contact_phone, club_id)
  values (t.id, left(v_team, 80), v_phone, public.my_club_id())
  returning id into v_entry;
  insert into public.entry_players (entry_id, tournament_id, ord, full_name, id_type, id_no,
                                    country, birth_year, gender)
  select v_entry, t.id, k, left(names[k], 120), types[k], ids[k], left(ctys[k], 60), years[k], genders[k]
    from generate_subscripts(names, 1) k;
  return jsonb_build_object('ok', true, 'entry_id', v_entry);
end;
$function$;

CREATE OR REPLACE FUNCTION public.register_entry(p_tournament_id uuid, p_team_name text, p_contact_phone text, p_players jsonb, p_pay_method text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
 SET "TimeZone" TO 'Asia/Kuching'
AS $function$
declare
  v_fee    numeric(8,2);
  v_method text := lower(nullif(trim(coalesce(p_pay_method, '')), ''));
  v_res    jsonb;
  v_entry  uuid;
begin
  select entry_fee into v_fee from public.tournaments where id = p_tournament_id for share;
  if coalesce(v_fee, 0) > 0 and (v_method is null or v_method not in ('cash', 'qr')) then
    return jsonb_build_object('ok', false, 'code', 'pay_method_required');
  end if;
  v_res := public.register_entry(p_tournament_id, p_team_name, p_contact_phone, p_players);
  if coalesce((v_res ->> 'ok')::boolean, false) is false or coalesce(v_fee, 0) = 0 then
    return v_res || jsonb_build_object('payment', null);
  end if;
  v_entry := (v_res ->> 'entry_id')::uuid;
  insert into public.entry_payments (entry_id, tournament_id, method, amount, pay_code)
  values (v_entry, p_tournament_id, v_method, v_fee, replace(gen_random_uuid()::text, '-', ''));
  return v_res || jsonb_build_object('payment', public.entry_payment_json(v_entry));
end;
$function$;
