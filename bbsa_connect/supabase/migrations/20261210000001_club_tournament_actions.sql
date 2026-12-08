-- v0.5 club-hosted tournaments, part 2: what a club does with its own requests.
-- Clubs never write tournaments through REST; these security-definer RPCs are
-- the only path, and they check the caller's club on every call.
-- Storage cannot be deleted from SQL (storage.protect_delete), so withdraw and
-- a flyer change return the old flyer's path for the app to delete through the
-- Storage API (clubs may delete in their own club-posters folder).

-- The keys a club may set. Anything else in p_fields is ignored.
create or replace function public.club_tournament_fields(p_fields jsonb) returns jsonb
language sql immutable as $$
  select coalesce(jsonb_object_agg(key, value), '{}'::jsonb)
    from jsonb_each(coalesce(p_fields, '{}'::jsonb))
   where key in ('title', 'starts_on', 'ends_on', 'venue', 'venue_short', 'category',
                 'capacity', 'registration_closes', 'description', 'image_url');
$$;

-- The first rule a candidate row breaks, or null. Dates are only checked when
-- p_check_dates, so an approved tournament under way can still edit its text.
create or replace function public.club_tournament_error(t public.tournaments, p_uid uuid,
                                                        p_check_dates boolean)
returns text
language sql stable as $$
  select case
    when coalesce(trim(t.title), '') = '' then 'title_required'
    when coalesce(trim(t.venue), '') = '' then 'venue_required'
    when p_check_dates and (t.starts_on is null or t.ends_on is null
         or t.starts_on < current_date or t.ends_on < t.starts_on) then 'bad_dates'
    when public.category_size(t.category) is null then 'bad_category'
    when t.capacity is not null and t.capacity < 1 then 'bad_capacity'
    when t.registration_closes is not null
         and t.registration_closes >= (t.starts_on::timestamp at time zone 'Asia/Kuching')
      then 'bad_closing'
    when t.image_url is not null and (
           t.image_url !~ '^https?://'
           or position('..' in t.image_url) > 0
           or position('/object/public/gallery/club-posters/' || p_uid::text || '/' in t.image_url) = 0)
      then 'bad_image'
  end;
$$;

-- Officers who manage tournaments get one notification each.
create or replace function public.notify_tournament_officers(p_title text, p_body text, p_id uuid)
returns void
language plpgsql security definer set search_path = public as $$
declare
  r uuid;
begin
  for r in select x from public.members_with_perm('tournaments.manage') x loop
    perform public.notify_member(r, p_title, p_body, 'tournament', p_id);
  end loop;
end;
$$;

create or replace function public.gallery_path(p_url text) returns text
language sql immutable as $$
  select substring(p_url from '/object/public/gallery/(.*)$');
$$;

create or replace function public.submit_tournament(p_fields jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c   public.clubs;
  t   public.tournaments;
  err text;
begin
  select * into c from public.clubs where user_id = auth.uid();
  if c.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_club');
  end if;
  if public.club_state(c) <> 'aktif' then
    return jsonb_build_object('ok', false, 'code', 'club_not_active');
  end if;
  if (select count(*) from public.tournaments
       where host_club_id = c.id and approval = 'pending') >= 3 then
    return jsonb_build_object('ok', false, 'code', 'too_many_pending');
  end if;
  begin
    t := jsonb_populate_record(null::public.tournaments, public.club_tournament_fields(p_fields));
  exception when data_exception then
    return jsonb_build_object('ok', false, 'code', 'bad_fields');
  end;
  t.title := trim(t.title);
  t.venue := trim(t.venue);
  t.venue_short := coalesce(nullif(trim(t.venue_short), ''), t.venue);
  err := public.club_tournament_error(t, auth.uid(), true);
  if err is not null then
    return jsonb_build_object('ok', false, 'code', err);
  end if;
  insert into public.tournaments (title, starts_on, ends_on, venue, venue_short, category,
    capacity, registration_closes, description, image_url, status, host_club_id, approval,
    submitted_at)
  values (t.title, t.starts_on, t.ends_on, t.venue, t.venue_short, t.category, t.capacity,
    t.registration_closes, coalesce(t.description, ''), t.image_url, 'upcoming', c.id,
    'pending', now())
  returning id into t.id;
  perform public.notify_tournament_officers('Permohonan kejohanan baharu',
    c.name || ' memohon menganjurkan ' || t.title || ' pada '
      || to_char(t.starts_on, 'DD/MM/YYYY') || '. Sila semak di Kelulusan Kejohanan.', t.id);
  return jsonb_build_object('ok', true, 'tournament_id', t.id, 'approval', 'pending');
end;
$$;

create or replace function public.update_my_tournament(p_id uuid, p_fields jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  old      public.tournaments;
  t        public.tournaments;
  c_name   text;
  key_chg  boolean;
  n        int;
  err      text;
  v_appr   text;
  resubmit boolean;
begin
  select * into old from public.tournaments
   where id = p_id and host_club_id = public.my_club_id();
  if old.id is null or not public.is_host(p_id) then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if old.status <> 'upcoming' then
    return jsonb_build_object('ok', false, 'code', 'not_editable');
  end if;
  begin
    t := jsonb_populate_record(old, public.club_tournament_fields(p_fields));
  exception when data_exception then
    return jsonb_build_object('ok', false, 'code', 'bad_fields');
  end;
  t.title := trim(t.title);
  t.venue := trim(t.venue);
  t.venue_short := coalesce(nullif(trim(t.venue_short), ''), t.venue);
  key_chg := t.starts_on is distinct from old.starts_on or t.ends_on is distinct from old.ends_on
             or t.category is distinct from old.category;
  err := public.club_tournament_error(t, auth.uid(), key_chg);
  if err is not null then
    return jsonb_build_object('ok', false, 'code', err);
  end if;
  select count(*) into n from public.tournament_entries
   where tournament_id = p_id and status = 'confirmed';
  if key_chg and n > 0 then
    return jsonb_build_object('ok', false, 'code', 'has_entries');
  end if;
  if t.capacity is not null and t.capacity < n then
    return jsonb_build_object('ok', false, 'code', 'capacity_below_entries');
  end if;
  resubmit := old.approval = 'rejected' or (old.approval = 'approved' and key_chg);
  v_appr := case when resubmit then 'pending' else old.approval end;
  update public.tournaments
     set title = t.title, starts_on = t.starts_on, ends_on = t.ends_on, venue = t.venue,
         venue_short = t.venue_short, category = t.category, capacity = t.capacity,
         registration_closes = t.registration_closes, description = coalesce(t.description, ''),
         image_url = t.image_url, approval = v_appr,
         submitted_at = case when resubmit then now() else submitted_at end
   where id = p_id;
  if resubmit then
    select name into c_name from public.clubs where id = old.host_club_id;
    perform public.notify_tournament_officers('Permohonan kejohanan dihantar semula',
      c_name || ' menghantar semula ' || t.title || ' ('
        || to_char(t.starts_on, 'DD/MM/YYYY') || ') untuk kelulusan.', p_id);
  end if;
  return jsonb_build_object('ok', true, 'approval', v_appr,
    'old_image_path', case when old.image_url is distinct from t.image_url
                           then public.gallery_path(old.image_url) end);
end;
$$;

create or replace function public.withdraw_my_tournament(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  t public.tournaments;
begin
  select * into t from public.tournaments
   where id = p_id and host_club_id = public.my_club_id();
  if t.id is null or not public.is_host(p_id) then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if t.approval = 'approved' then
    return jsonb_build_object('ok', false, 'code', 'not_withdrawable');
  end if;
  delete from public.tournaments where id = p_id;
  return jsonb_build_object('ok', true, 'image_path', public.gallery_path(t.image_url));
end;
$$;

create or replace function public.booked_dates(p_from date, p_to date)
returns table (tournament_id uuid, title text, starts_on date, ends_on date,
               host_name text, approval text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.is_club() or public.has_perm('tournaments.manage')) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return query
    select t.id, t.title, t.starts_on, t.ends_on, coalesce(c.name, 'BBSA'), t.approval
      from public.tournaments t
      left join public.clubs c on c.id = t.host_club_id
     where t.approval in ('approved', 'pending') and t.status <> 'cancelled'
       and t.starts_on <= p_to and t.ends_on >= p_from
     order by t.starts_on, t.title;
end;
$$;

revoke execute on function public.club_tournament_fields(jsonb),
  public.club_tournament_error(public.tournaments, uuid, boolean),
  public.notify_tournament_officers(text, text, uuid), public.gallery_path(text)
  from public, anon, authenticated;
revoke execute on function public.submit_tournament(jsonb), public.update_my_tournament(uuid, jsonb),
  public.withdraw_my_tournament(uuid), public.booked_dates(date, date) from public, anon;
grant execute on function public.submit_tournament(jsonb), public.update_my_tournament(uuid, jsonb),
  public.withdraw_my_tournament(uuid), public.booked_dates(date, date)
  to authenticated, service_role;

-- Flyers: a club writes only in gallery/club-posters/<its auth uid>/.
-- The select policy is needed for upsert (replacing a flyer).
drop policy if exists "club posters insert" on storage.objects;
drop policy if exists "club posters update" on storage.objects;
drop policy if exists "club posters delete" on storage.objects;
drop policy if exists "club posters select" on storage.objects;
create policy "club posters insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'gallery' and name like 'club-posters/' || auth.uid()::text || '/%'
              and public.is_club());
create policy "club posters update" on storage.objects for update to authenticated
  using (bucket_id = 'gallery' and name like 'club-posters/' || auth.uid()::text || '/%'
         and public.is_club());
create policy "club posters delete" on storage.objects for delete to authenticated
  using (bucket_id = 'gallery' and name like 'club-posters/' || auth.uid()::text || '/%'
         and public.is_club());
create policy "club posters select" on storage.objects for select to authenticated
  using (bucket_id = 'gallery' and name like 'club-posters/' || auth.uid()::text || '/%'
         and public.is_club());
