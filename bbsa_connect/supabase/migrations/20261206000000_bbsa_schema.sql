-- BBSA Connect schema.
-- Membership status is derived from members.expires_on everywhere (profile,
-- digital card, fees), so a confirmed renewal updates all three at once.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------- members
create table public.members (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid unique references auth.users (id) on delete set null,
  member_no    text not null unique,            -- e.g. BBSA-0001
  full_name    text not null,
  short_name   text,                            -- name shown in rankings
  phone        text not null unique,            -- digits only, e.g. 0123456789
  email        text,
  gender       text not null check (gender in ('L', 'W')),  -- Lelaki / Wanita
  category     text not null default 'Ahli Biasa',
  photo_url    text,
  role         text not null default 'member'
               check (role in ('member', 'official', 'committee', 'admin')),
  joined_on    date not null default current_date,
  expires_on   date,
  created_at   timestamptz not null default now()
);

create sequence public.member_no_seq start 1;

create or replace function public.next_member_no() returns text
language sql volatile as $$
  select 'BBSA-' || lpad(nextval('public.member_no_seq')::text, 4, '0');
$$;

create or replace function public.member_status(expires date) returns text
language sql stable as $$
  select case
    when expires is null then 'tidak_aktif'
    when expires >= current_date then 'aktif'
    else 'tamat'
  end;
$$;

create or replace function public.my_member_id() returns uuid
language sql stable security definer set search_path = public as $$
  select id from public.members where user_id = auth.uid();
$$;

create or replace function public.my_role() returns text
language sql stable security definer set search_path = public as $$
  select role from public.members where user_id = auth.uid();
$$;

create or replace function public.is_committee() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.my_role() in ('committee', 'admin'), false);
$$;

-- ------------------------------------------------------- applications
create table public.applications (
  id            uuid primary key default gen_random_uuid(),
  full_name     text not null,
  ic_no         text not null,
  phone         text not null,
  email         text not null,
  gender        text not null check (gender in ('L', 'W')),
  category      text not null default 'Ahli Biasa',
  status        text not null default 'pending'
                check (status in ('pending', 'approved', 'rejected')),
  review_note   text,
  reviewed_by   uuid references public.members (id),
  reviewed_at   timestamptz,
  member_id     uuid references public.members (id),
  submitted_at  timestamptz not null default now()
);

-- Applicant checks status with the reference id they received.
create or replace function public.application_status(app_id uuid)
returns table (status text, review_note text, submitted_at timestamptz)
language sql stable security definer set search_path = public as $$
  select a.status, a.review_note, a.submitted_at
  from public.applications a where a.id = app_id;
$$;

-- --------------------------------------------------------- tournaments
create table public.tournaments (
  id                   uuid primary key default gen_random_uuid(),
  title                text not null,
  starts_on            date not null,
  ends_on              date not null,
  venue                text not null,
  venue_short          text not null,
  image_url            text,
  description          text not null default '',
  format               text not null default 'individu'
                       check (format in ('individu', 'beregu')),
  team_size            int  not null default 1 check (team_size between 1 and 6),
  capacity             int,                      -- max entries, null = unlimited
  gender               text not null default 'any' check (gender in ('L', 'W', 'any')),
  active_member_only   boolean not null default true,
  registration_opens   timestamptz,
  registration_closes  timestamptz,
  status               text not null default 'upcoming'
                       check (status in ('upcoming', 'completed')),
  results_published    boolean not null default false,
  sort                 int not null default 0,          -- list order; first upcoming = featured
  created_at           timestamptz not null default now()
);

create table public.registrations (
  id             uuid primary key default gen_random_uuid(),
  tournament_id  uuid not null references public.tournaments (id) on delete cascade,
  captain_id     uuid not null references public.members (id),
  team_name      text,
  status         text not null default 'confirmed'
                 check (status in ('confirmed', 'waitlist', 'cancelled')),
  created_at     timestamptz not null default now()
);

create table public.registration_members (
  registration_id uuid not null references public.registrations (id) on delete cascade,
  tournament_id   uuid not null references public.tournaments (id) on delete cascade,
  member_id       uuid not null references public.members (id),
  primary key (registration_id, member_id),
  unique (tournament_id, member_id)              -- one entry per player per event
);

-- Registration with all event rules checked server-side.
create or replace function public.register_for_tournament(
  p_tournament_id uuid,
  p_team_name     text default null,
  p_teammates     text[] default '{}'            -- member numbers
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  t        public.tournaments;
  me       public.members;
  mate     public.members;
  ids      uuid[];
  entries  int;
  reg_id   uuid;
  m_no     text;
begin
  select * into me from public.members where user_id = auth.uid();
  if me.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_member');
  end if;

  select * into t from public.tournaments where id = p_tournament_id for update;
  if t.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if t.status <> 'upcoming'
     or (t.registration_opens is not null and now() < t.registration_opens)
     or (t.registration_closes is not null and now() > t.registration_closes) then
    return jsonb_build_object('ok', false, 'code', 'closed');
  end if;

  ids := array[me.id];
  foreach m_no in array coalesce(p_teammates, '{}') loop
    select * into mate from public.members where upper(member_no) = upper(trim(m_no));
    if mate.id is null then
      return jsonb_build_object('ok', false, 'code', 'teammate_not_found', 'member_no', m_no);
    end if;
    if mate.id = any(ids) then
      return jsonb_build_object('ok', false, 'code', 'duplicate_player', 'member_no', m_no);
    end if;
    ids := ids || mate.id;
  end loop;

  if array_length(ids, 1) <> t.team_size then
    return jsonb_build_object('ok', false, 'code', 'team_size', 'team_size', t.team_size);
  end if;

  -- Eligibility for every player in the entry.
  for mate in select * from public.members where id = any(ids) loop
    if t.active_member_only and public.member_status(mate.expires_on) <> 'aktif' then
      return jsonb_build_object('ok', false, 'code', 'inactive', 'member_no', mate.member_no);
    end if;
    if t.gender <> 'any' and mate.gender <> t.gender then
      return jsonb_build_object('ok', false, 'code', 'gender', 'member_no', mate.member_no);
    end if;
    if exists (select 1 from public.registration_members rm
               join public.registrations r on r.id = rm.registration_id
               where rm.tournament_id = t.id and rm.member_id = mate.id
                 and r.status <> 'cancelled') then
      return jsonb_build_object('ok', false, 'code', 'already_registered', 'member_no', mate.member_no);
    end if;
  end loop;

  select count(*) into entries from public.registrations
  where tournament_id = t.id and status = 'confirmed';
  if t.capacity is not null and entries >= t.capacity then
    return jsonb_build_object('ok', false, 'code', 'full');
  end if;

  insert into public.registrations (tournament_id, captain_id, team_name)
  values (t.id, me.id, nullif(trim(coalesce(p_team_name, '')), ''))
  returning id into reg_id;

  insert into public.registration_members (registration_id, tournament_id, member_id)
  select reg_id, t.id, unnest(ids);

  return jsonb_build_object('ok', true, 'registration_id', reg_id,
                            'entries', entries + 1, 'capacity', t.capacity);
end;
$$;

-- ------------------------------------------------- results and ranking
-- Points per finishing position; edit to match BBSA's scoring rules.
create table public.points_rules (
  position int primary key,
  points   int not null
);

create table public.tournament_results (
  id            uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments (id) on delete cascade,
  position      int not null,
  entry_label   text not null,                     -- player or team shown in results
  member_ids    uuid[] not null default '{}',       -- players awarded points
  unique (tournament_id, position, entry_label)
);

-- Opening balances carried over from BBSA's existing ranking list.
create table public.ranking_adjustments (
  id         uuid primary key default gen_random_uuid(),
  member_id  uuid not null references public.members (id) on delete cascade,
  points     int not null,
  reason     text not null default 'Baki awal',
  created_at timestamptz not null default now()
);

-- Only results of tournaments whose results the committee published count.
create or replace view public.player_rankings
with (security_invoker = false) as
with earned as (
  select unnest(r.member_ids) as member_id, coalesce(p.points, 0) as points
  from public.tournament_results r
  join public.tournaments t on t.id = r.tournament_id and t.results_published
  left join public.points_rules p on p.position = r.position
  union all
  select member_id, points from public.ranking_adjustments
)
select m.id as member_id, coalesce(m.short_name, m.full_name) as full_name, m.gender,
       sum(e.points)::int as points,
       rank() over (partition by m.gender order by sum(e.points) desc)::int as rank
from earned e join public.members m on m.id = e.member_id
group by m.id, m.short_name, m.full_name, m.gender;

-- ---------------------------------------------------------- payments
create table public.fee_settings (
  id          int primary key default 1 check (id = 1),
  annual_fee  numeric(10, 2) not null default 50.00
);

create table public.payments (
  id            uuid primary key default gen_random_uuid(),
  member_id     uuid not null references public.members (id) on delete cascade,
  amount        numeric(10, 2) not null,
  status        text not null default 'pending'
                check (status in ('pending', 'success', 'failed')),
  provider      text not null default 'sandbox',
  provider_ref  text unique,                       -- gateway bill / transaction id
  covers_until  date,                              -- expiry granted by this payment
  created_at    timestamptz not null default now(),
  paid_at       timestamptz
);

-- Renewal rule: membership runs to 31 Dec. Paying while active extends to
-- 31 Dec of the following year; paying while expired covers the current year.
create or replace function public.renewal_until(current_expiry date) returns date
language sql stable as $$
  select make_date(
    case when current_expiry is not null and current_expiry >= current_date
         then extract(year from current_expiry)::int + 1
         else extract(year from current_date)::int end, 12, 31);
$$;

-- Called by the payment webhook (service role) once the gateway confirms.
-- Idempotent: a payment already marked success is never applied twice.
create or replace function public.confirm_payment(p_provider_ref text, p_success boolean)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  pay   public.payments;
  until date;
begin
  select * into pay from public.payments where provider_ref = p_provider_ref for update;
  if pay.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if pay.status <> 'pending' then
    return jsonb_build_object('ok', true, 'status', pay.status, 'already', true);
  end if;
  if not p_success then
    update public.payments set status = 'failed' where id = pay.id;
    return jsonb_build_object('ok', true, 'status', 'failed');
  end if;

  select public.renewal_until(expires_on) into until
  from public.members where id = pay.member_id for update;
  update public.members set expires_on = until where id = pay.member_id;
  update public.payments
     set status = 'success', paid_at = now(), covers_until = until
   where id = pay.id;
  return jsonb_build_object('ok', true, 'status', 'success', 'expires_on', until);
end;
$$;
revoke execute on function public.confirm_payment(text, boolean) from public, anon, authenticated;

-- ------------------------------------------------ association content
create table public.announcements (
  id            uuid primary key default gen_random_uuid(),
  title         text not null,
  body          text not null default '',
  published_on  date not null default current_date,
  image_url     text
);

create table public.notifications (
  id          uuid primary key default gen_random_uuid(),
  member_id   uuid references public.members (id) on delete cascade, -- null = everyone
  title       text not null,
  body        text not null default '',
  link_type   text check (link_type in ('announcement', 'tournament', 'payment', 'gallery')),
  link_id     uuid,
  created_at  timestamptz not null default now()
);

create table public.notification_reads (
  notification_id uuid references public.notifications (id) on delete cascade,
  member_id       uuid references public.members (id) on delete cascade,
  read_at         timestamptz not null default now(),
  primary key (notification_id, member_id)
);

create table public.gallery_albums (
  id          uuid primary key default gen_random_uuid(),
  title       text not null,
  event_date  date,
  cover_url   text
);

create table public.gallery_photos (
  id        uuid primary key default gen_random_uuid(),
  album_id  uuid not null references public.gallery_albums (id) on delete cascade,
  url       text not null,
  caption   text,
  sort      int not null default 0
);

create table public.committee_members (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  role       text not null,
  photo_url  text,
  sort       int not null default 0
);

create table public.contacts (
  id     uuid primary key default gen_random_uuid(),
  kind   text not null check (kind in ('phone', 'whatsapp', 'email', 'facebook', 'address', 'website')),
  label  text not null,
  value  text not null,
  sort   int not null default 0
);

-- QR verification for officials: returns the live status of a member number.
create or replace function public.verify_member(p_member_no text)
returns table (member_no text, full_name text, category text, photo_url text,
               status text, expires_on date)
language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(public.my_role(), '') not in ('official', 'committee', 'admin') then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return query
    select m.member_no, m.full_name, m.category, m.photo_url,
           public.member_status(m.expires_on), m.expires_on
    from public.members m where upper(m.member_no) = upper(trim(p_member_no));
end;
$$;

-- ---------------------------------------------------------------- RLS
alter table public.members              enable row level security;
alter table public.applications         enable row level security;
alter table public.tournaments          enable row level security;
alter table public.registrations        enable row level security;
alter table public.registration_members enable row level security;
alter table public.points_rules         enable row level security;
alter table public.tournament_results   enable row level security;
alter table public.ranking_adjustments  enable row level security;
alter table public.fee_settings         enable row level security;
alter table public.payments             enable row level security;
alter table public.announcements        enable row level security;
alter table public.notifications        enable row level security;
alter table public.notification_reads   enable row level security;
alter table public.gallery_albums       enable row level security;
alter table public.gallery_photos       enable row level security;
alter table public.committee_members    enable row level security;
alter table public.contacts             enable row level security;

create policy "own member row" on public.members
  for select using (user_id = auth.uid() or public.is_committee());
create policy "own photo" on public.members
  for update using (user_id = auth.uid()) with check (user_id = auth.uid());
-- Members may only change their photo; everything else is committee-managed.
revoke update on public.members from authenticated;
grant update (photo_url) on public.members to authenticated;
create policy "committee manages members" on public.members
  for all using (public.is_committee()) with check (public.is_committee());

create policy "anyone applies" on public.applications
  for insert to anon, authenticated with check (status = 'pending' and reviewed_by is null);
create policy "committee reviews" on public.applications
  for all using (public.is_committee()) with check (public.is_committee());

create policy "read tournaments" on public.tournaments for select using (true);
create policy "committee tournaments" on public.tournaments
  for all using (public.is_committee()) with check (public.is_committee());

create policy "own registrations" on public.registrations
  for select using (captain_id = public.my_member_id() or public.is_committee()
    or exists (select 1 from public.registration_members rm
               where rm.registration_id = registrations.id
                 and rm.member_id = public.my_member_id()));
create policy "own registration members" on public.registration_members
  for select using (member_id = public.my_member_id() or public.is_committee());

create policy "read points" on public.points_rules for select using (true);
create policy "committee points" on public.points_rules
  for all using (public.is_committee()) with check (public.is_committee());

create policy "read published results" on public.tournament_results for select using (
  exists (select 1 from public.tournaments t where t.id = tournament_id and t.results_published)
  or public.is_committee());
create policy "committee results" on public.tournament_results
  for all using (public.is_committee()) with check (public.is_committee());
create policy "committee adjustments" on public.ranking_adjustments
  for all using (public.is_committee()) with check (public.is_committee());

create policy "read fee" on public.fee_settings for select using (true);
create policy "own payments" on public.payments
  for select using (member_id = public.my_member_id() or public.is_committee());

create policy "read announcements" on public.announcements for select using (true);
create policy "committee announcements" on public.announcements
  for all using (public.is_committee()) with check (public.is_committee());
create policy "own notifications" on public.notifications
  for select using (member_id is null or member_id = public.my_member_id());
create policy "own reads" on public.notification_reads
  for all using (member_id = public.my_member_id())
  with check (member_id = public.my_member_id());

create policy "read albums"   on public.gallery_albums    for select using (true);
create policy "read photos"   on public.gallery_photos    for select using (true);
create policy "read ajk"      on public.committee_members for select using (true);
create policy "read contacts" on public.contacts          for select using (true);
create policy "committee albums" on public.gallery_albums
  for all using (public.is_committee()) with check (public.is_committee());
create policy "committee photos" on public.gallery_photos
  for all using (public.is_committee()) with check (public.is_committee());
create policy "committee ajk" on public.committee_members
  for all using (public.is_committee()) with check (public.is_committee());
create policy "committee contacts" on public.contacts
  for all using (public.is_committee()) with check (public.is_committee());

grant select on public.player_rankings to anon, authenticated;
grant execute on function public.register_for_tournament(uuid, text, text[]) to authenticated;
grant execute on function public.verify_member(text) to authenticated;
grant execute on function public.application_status(uuid) to anon, authenticated;

-- ------------------------------------------------------------- storage
insert into storage.buckets (id, name, public) values ('avatars', 'avatars', true)
on conflict (id) do nothing;

create policy "upload own avatar" on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "replace own avatar" on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
