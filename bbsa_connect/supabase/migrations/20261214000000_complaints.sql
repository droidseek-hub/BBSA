-- v0.7: Aduan (complaints) from clubs and the public.
--   Anyone sends an aduan; officers (complaints.manage) read it, reply and set one of
--   4 statuses: baru (Baru diterima), siasatan (Dalam siasatan), menunggu (Menunggu
--   tindakan), selesai (Selesai). A club follows its own aduan under its login; the
--   public follows by a random ticket number. Closed aduan are deleted after 1 year.
-- Contract: CLUBS_API.md section 13. Design: docs/superpowers/specs/2026-12-13-aduan-design.md

-- ============================================================ permission
create or replace function public.all_perms() returns text[]
language sql immutable as $$
  select array[
    'applications.review', 'members.view', 'members.edit', 'members.create', 'members.delete',
    'positions.assign', 'fees.settings', 'payments.view', 'payments.record', 'payments.confirm',
    'payments.void', 'tournaments.manage', 'results.enter', 'results.publish', 'rankings.adjust',
    'announcements.manage', 'gallery.upload', 'gallery.delete', 'association.manage',
    'audit.read', 'card.scan', 'complaints.manage'];
$$;

-- ============================================================ tables
create table if not exists public.complaints (
  id            uuid primary key default gen_random_uuid(),
  ticket        text not null unique,
  club_id       uuid references public.clubs (id) on delete set null,
  from_club     boolean not null default false,
  sender_name   text not null check (length(sender_name) between 2 and 80),
  sender_phone  text check (length(sender_phone) <= 20),
  title         text not null check (length(title) between 3 and 120),
  body          text not null check (length(body) between 10 and 2000),
  status        text not null default 'baru'
                check (status in ('baru', 'siasatan', 'menunggu', 'selesai')),
  upload_code   text not null default replace(gen_random_uuid()::text, '-', ''),
  closed_at     timestamptz,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create unique index if not exists complaints_ticket_key on public.complaints (replace(ticket, '-', ''));
create index if not exists complaints_status on public.complaints (status, created_at desc);
create index if not exists complaints_club on public.complaints (club_id) where from_club;

create table if not exists public.complaint_files (
  id            uuid primary key default gen_random_uuid(),
  complaint_id  uuid not null references public.complaints (id) on delete cascade,
  path          text not null unique,
  name          text not null,
  size          bigint,
  created_at    timestamptz not null default now()
);
create index if not exists complaint_files_complaint on public.complaint_files (complaint_id);

create table if not exists public.complaint_replies (
  id                uuid primary key default gen_random_uuid(),
  complaint_id      uuid not null references public.complaints (id) on delete cascade,
  body              text not null check (length(body) between 1 and 2000),
  author_member_id  uuid references public.members (id) on delete set null,
  created_at        timestamptz not null default now()
);
create index if not exists complaint_replies_complaint on public.complaint_replies (complaint_id, created_at);

-- Officers read and delete directly; everything else goes through the functions below.
alter table public.complaints enable row level security;
alter table public.complaint_files enable row level security;
alter table public.complaint_replies enable row level security;
revoke all on public.complaints, public.complaint_files, public.complaint_replies from anon, authenticated;
grant select, delete on public.complaints to authenticated;
grant select on public.complaint_files to authenticated;
grant select, delete on public.complaint_replies to authenticated;

drop policy if exists "officers read complaints" on public.complaints;
create policy "officers read complaints" on public.complaints for select to authenticated
  using (public.has_perm('complaints.manage'));
drop policy if exists "officers delete complaints" on public.complaints;
create policy "officers delete complaints" on public.complaints for delete to authenticated
  using (public.has_perm('complaints.manage'));
drop policy if exists "officers read complaint files" on public.complaint_files;
create policy "officers read complaint files" on public.complaint_files for select to authenticated
  using (public.has_perm('complaints.manage'));
drop policy if exists "officers read complaint replies" on public.complaint_replies;
create policy "officers read complaint replies" on public.complaint_replies for select to authenticated
  using (public.has_perm('complaints.manage'));
drop policy if exists "officers delete own replies" on public.complaint_replies;
create policy "officers delete own replies" on public.complaint_replies for delete to authenticated
  using (public.has_perm('complaints.manage') and author_member_id = public.my_member_id());

-- ============================================================ audit
-- The sender's phone, the upload code, the title and the text stay out of the log, so
-- nothing personal outlives the 1-year retention.
create or replace function public.audit_complaint() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  b jsonb;
  a jsonb;
begin
  if tg_op <> 'INSERT' then
    b := jsonb_build_object('ticket', old.ticket, 'status', old.status,
                            'from_club', old.from_club, 'club_id', old.club_id,
                            'closed_at', old.closed_at);
  end if;
  if tg_op <> 'DELETE' then
    a := jsonb_build_object('ticket', new.ticket, 'status', new.status,
                            'from_club', new.from_club, 'club_id', new.club_id,
                            'closed_at', new.closed_at);
  end if;
  if tg_op = 'UPDATE' and a = b then return null; end if;
  insert into public.audit_log (actor_id, action, table_name, row_id, before, after)
  values (public.my_member_id(), lower(tg_op), tg_table_name,
          coalesce(new.id, old.id)::text, b, a);
  return null;
end;
$$;
revoke execute on function public.audit_complaint() from public, anon, authenticated;
drop trigger if exists audit_complaints on public.complaints;
create trigger audit_complaints after insert or update or delete on public.complaints
  for each row execute function public.audit_complaint();
-- Replies: who and when, never the text.
create or replace function public.audit_complaint_reply() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  r public.complaint_replies := coalesce(new, old);
  j jsonb := jsonb_build_object('complaint_id', r.complaint_id, 'author_member_id',
                                r.author_member_id, 'length', length(r.body));
begin
  insert into public.audit_log (actor_id, action, table_name, row_id, before, after)
  values (public.my_member_id(), lower(tg_op), tg_table_name, r.id::text,
          case when tg_op = 'DELETE' then j end, case when tg_op = 'INSERT' then j end);
  return null;
end;
$$;
revoke execute on function public.audit_complaint_reply() from public, anon, authenticated;
drop trigger if exists audit_complaint_replies on public.complaint_replies;
create trigger audit_complaint_replies after insert or delete on public.complaint_replies
  for each row execute function public.audit_complaint_reply();

-- Deleting a reply marks the aduan updated (the sender's view changes).
create or replace function public.touch_complaint_on_reply_delete() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update public.complaints set updated_at = now() where id = old.complaint_id;
  return null;
end;
$$;
revoke execute on function public.touch_complaint_on_reply_delete() from public, anon, authenticated;
drop trigger if exists complaint_replies_touch on public.complaint_replies;
create trigger complaint_replies_touch after delete on public.complaint_replies
  for each row execute function public.touch_complaint_on_reply_delete();

-- ============================================================ notices
alter table public.notifications drop constraint if exists notifications_link_type_check;
alter table public.notifications add constraint notifications_link_type_check
  check (link_type in ('announcement', 'tournament', 'payment', 'gallery', 'results', 'entries',
                       'complaint'));

-- A deleted aduan takes its notices with it.
create or replace function public.drop_complaint_notices() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  delete from public.notifications where link_type = 'complaint' and link_id = old.id;
  return old;
end;
$$;
revoke execute on function public.drop_complaint_notices() from public, anon, authenticated;
drop trigger if exists complaints_drop_notices on public.complaints;
create trigger complaints_drop_notices after delete on public.complaints
  for each row execute function public.drop_complaint_notices();

-- ============================================================ helpers
-- Phone number used for the daily limit: digits only, +60 / 60 written as 0.
create or replace function public.complaint_phone_key(p text) returns text
language sql immutable as $$
  select case when d like '60%' and length(d) >= 11 then substr(d, 2) else d end
    from (select regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g') as d) s;
$$;

-- What a sender sees: status, title, dates and the officers' replies (no author).
create or replace function public.complaint_public_json(p_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
           'ticket', c.ticket, 'title', c.title, 'status', c.status,
           'created_at', c.created_at, 'updated_at', c.updated_at,
           'replies', coalesce((select jsonb_agg(jsonb_build_object('body', r.body,
                                                                    'created_at', r.created_at)
                                                 order by r.created_at, r.id)
                                  from public.complaint_replies r where r.complaint_id = c.id),
                               '[]'::jsonb))
    from public.complaints c where c.id = p_id;
$$;
revoke execute on function public.complaint_public_json(uuid) from public, anon, authenticated;

-- ============================================================ send
create or replace function public.submit_complaint(p_sender_name text, p_sender_phone text,
                                                   p_title text, p_body text,
                                                   p_club_id uuid default null)
returns jsonb
language plpgsql security definer set search_path = public set timezone to 'Asia/Kuching' as $$
declare
  v_name  text := trim(coalesce(p_sender_name, ''));
  v_phone text := nullif(trim(coalesce(p_sender_phone, '')), '');
  v_key   text := public.complaint_phone_key(p_sender_phone);
  v_title text := trim(coalesce(p_title, ''));
  v_body  text := trim(coalesce(p_body, ''));
  v_mine  uuid := public.my_club_id();
  v_club  uuid;
  v_tick  text;
  c       public.complaints;
  i       int;
begin
  if length(v_name) not between 2 and 80 then
    return jsonb_build_object('ok', false, 'code', 'bad_name');
  end if;
  if (v_phone is not null or v_mine is null)
     and (length(v_key) not between 8 and 15 or length(v_phone) > 20) then
    return jsonb_build_object('ok', false, 'code', 'bad_phone');
  end if;
  if length(v_title) not between 3 and 120 then
    return jsonb_build_object('ok', false, 'code', 'bad_title');
  end if;
  if length(v_body) not between 10 and 2000 then
    return jsonb_build_object('ok', false, 'code', 'bad_body');
  end if;
  if v_mine is not null then
    v_club := v_mine;
  elsif p_club_id is not null then
    if not exists (select 1 from public.clubs where id = p_club_id) then
      return jsonb_build_object('ok', false, 'code', 'bad_club');
    end if;
    v_club := p_club_id;
  end if;

  -- Spam limits, per Malaysia day. The lock makes parallel sends count one by one.
  perform pg_advisory_xact_lock(hashtext(coalesce('aduan:club:' || v_mine::text, 'aduan:public')));
  if v_mine is not null then
    if (select count(*) from public.complaints
         where from_club and club_id = v_mine and created_at >= current_date) >= 5 then
      return jsonb_build_object('ok', false, 'code', 'too_many');
    end if;
  else
    if (select count(*) from public.complaints
         where not from_club and created_at >= current_date
           and public.complaint_phone_key(sender_phone) = v_key) >= 3 then
      return jsonb_build_object('ok', false, 'code', 'too_many');
    end if;
    if (select count(*) from public.complaints
         where not from_club and created_at >= current_date) >= 30 then
      return jsonb_build_object('ok', false, 'code', 'busy');
    end if;
  end if;

  for i in 1..20 loop
    v_tick := 'AD-' || to_char(current_date, 'YYYY') || '-' ||
              (select string_agg(substr('23456789ABCDEFGHJKMNPQRSTUVWXYZ',
                                        1 + floor(random() * 31)::int, 1), '')
                 from generate_series(1, 8));
    exit when not exists (select 1 from public.complaints
                           where replace(ticket, '-', '') = replace(v_tick, '-', ''));
  end loop;

  insert into public.complaints (ticket, club_id, from_club, sender_name, sender_phone,
                                 title, body)
  values (v_tick, v_club, v_mine is not null, v_name, v_phone, v_title, v_body)
  returning * into c;

  -- Tell the officers, at most once every 10 minutes.
  if not exists (select 1 from public.notifications
                  where link_type = 'complaint' and title = 'Aduan baharu'
                    and created_at > now() - interval '10 minutes') then
    insert into public.notifications (member_id, title, body, link_type, link_id)
    select m, 'Aduan baharu', left(c.ticket || ' · ' || c.title, 200), 'complaint', c.id
      from public.members_with_perm('complaints.manage') m;
  end if;

  return jsonb_build_object('ok', true, 'complaint_id', c.id, 'ticket', c.ticket,
                            'upload_code', c.upload_code);
end;
$$;
revoke execute on function public.submit_complaint(text, text, text, text, uuid) from public;
grant execute on function public.submit_complaint(text, text, text, text, uuid) to anon, authenticated, service_role;

-- ============================================================ evidence files
-- Object name '<complaint_id>/<upload_code>-<file name>', while the aduan is new,
-- at most 3 files. Used by the storage insert policy below.
create or replace function public.complaint_upload_ok(p_name text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare
  v_id uuid;
begin
  if p_name !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{32}-[A-Za-z0-9_.-]{1,80}$' then
    return false;
  end if;
  v_id := split_part(p_name, '/', 1)::uuid;
  return exists (select 1 from public.complaints
                  where id = v_id and status = 'baru'
                    and upload_code = left(split_part(p_name, '/', 2), 32))
     and (select count(*) from storage.objects
           where bucket_id = 'complaint_files' and name like v_id::text || '/%') < 3;
exception when others then
  return false;
end;
$$;
revoke execute on function public.complaint_upload_ok(text) from public;
grant execute on function public.complaint_upload_ok(text) to anon, authenticated, service_role;

-- A club may open the files of an aduan it sent itself.
create or replace function public.complaint_file_is_my_club(p_name text) returns boolean
language plpgsql stable security definer set search_path = public as $$
begin
  return exists (select 1 from public.complaints
                  where id = split_part(p_name, '/', 1)::uuid
                    and from_club and club_id = public.my_club_id());
exception when others then
  return false;
end;
$$;
revoke execute on function public.complaint_file_is_my_club(text) from public, anon;
grant execute on function public.complaint_file_is_my_club(text) to authenticated, service_role;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('complaint_files', 'complaint_files', false, 3 * 1024 * 1024,
        array['image/jpeg', 'image/jpg', 'image/png', 'image/webp', 'application/pdf'])
on conflict (id) do update
  set public = false, file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "senders upload complaint files" on storage.objects;
create policy "senders upload complaint files" on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'complaint_files' and public.complaint_upload_ok(name));
drop policy if exists "read complaint files" on storage.objects;
create policy "read complaint files" on storage.objects for select to authenticated
  using (bucket_id = 'complaint_files'
         and (public.has_perm('complaints.manage') or public.complaint_file_is_my_club(name)));
drop policy if exists "officers delete complaint files" on storage.objects;
create policy "officers delete complaint files" on storage.objects for delete to authenticated
  using (bucket_id = 'complaint_files' and public.has_perm('complaints.manage'));

create or replace function public.attach_complaint_file(p_complaint_id uuid, p_upload_code text,
                                                        p_path text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c public.complaints;
  o storage.objects;
  n int;
begin
  select * into c from public.complaints
   where id = p_complaint_id and upload_code = coalesce(p_upload_code, '');
  if c.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if c.status <> 'baru' then
    return jsonb_build_object('ok', false, 'code', 'closed');
  end if;
  select * into o from storage.objects
   where bucket_id = 'complaint_files' and name = coalesce(p_path, '');
  if o.id is null or p_path not like c.id::text || '/' || c.upload_code || '-%' then
    return jsonb_build_object('ok', false, 'code', 'no_file');
  end if;
  if not exists (select 1 from public.complaint_files where path = p_path) then
    if (select count(*) from public.complaint_files where complaint_id = c.id) >= 3 then
      return jsonb_build_object('ok', false, 'code', 'too_many_files');
    end if;
    insert into public.complaint_files (complaint_id, path, name, size)
    values (c.id, p_path, substr(split_part(p_path, '/', 2), 34),
            nullif(o.metadata ->> 'size', '')::bigint);
  end if;
  select count(*) into n from public.complaint_files where complaint_id = c.id;
  return jsonb_build_object('ok', true, 'files', n);
end;
$$;
revoke execute on function public.attach_complaint_file(uuid, text, text) from public;
grant execute on function public.attach_complaint_file(uuid, text, text) to anon, authenticated, service_role;

-- ============================================================ follow up
create or replace function public.complaint_status(p_ticket text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_key text := upper(regexp_replace(coalesce(p_ticket, ''), '[\s-]', '', 'g'));
  v_id  uuid;
begin
  select id into v_id from public.complaints where replace(ticket, '-', '') = v_key;
  if v_id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  return jsonb_build_object('ok', true, 'complaint', public.complaint_public_json(v_id));
end;
$$;
revoke execute on function public.complaint_status(text) from public;
grant execute on function public.complaint_status(text) to anon, authenticated, service_role;

create or replace function public.my_club_complaints() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_club uuid := public.my_club_id();
begin
  if v_club is null then
    return jsonb_build_object('ok', false, 'code', 'not_club');
  end if;
  return jsonb_build_object('ok', true, 'complaints', coalesce((
    select jsonb_agg(public.complaint_public_json(c.id) || jsonb_build_object(
             'id', c.id, 'sender_name', c.sender_name, 'body', c.body,
             'files', coalesce((select jsonb_agg(jsonb_build_object('path', f.path, 'name', f.name,
                                                                    'size', f.size)
                                                 order by f.created_at)
                                  from public.complaint_files f where f.complaint_id = c.id),
                               '[]'::jsonb))
           order by c.created_at desc)
      from public.complaints c where c.from_club and c.club_id = v_club), '[]'::jsonb));
end;
$$;
revoke execute on function public.my_club_complaints() from public, anon;
grant execute on function public.my_club_complaints() to authenticated, service_role;

-- ============================================================ officers
create or replace function public.reply_complaint(p_complaint_id uuid, p_body text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_body text := trim(coalesce(p_body, ''));
  c      public.complaints;
  v_id   uuid;
begin
  if not public.has_perm('complaints.manage') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  select * into c from public.complaints where id = p_complaint_id;
  if c.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if length(v_body) not between 1 and 2000 then
    return jsonb_build_object('ok', false, 'code', 'bad_body');
  end if;
  insert into public.complaint_replies (complaint_id, body, author_member_id)
  values (c.id, v_body, public.my_member_id())
  returning id into v_id;
  update public.complaints set updated_at = now() where id = c.id;
  if c.from_club and c.club_id is not null then
    perform public.notify_club(c.club_id, 'Aduan ' || c.ticket || ' dikemas kini',
                               'Maklum balas baharu daripada BBSA', 'complaint', c.id);
  end if;
  return jsonb_build_object('ok', true, 'reply_id', v_id);
end;
$$;
revoke execute on function public.reply_complaint(uuid, text) from public, anon;
grant execute on function public.reply_complaint(uuid, text) to authenticated, service_role;

create or replace function public.set_complaint_status(p_complaint_id uuid, p_status text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_status text := lower(trim(coalesce(p_status, '')));
  c        public.complaints;
begin
  if not public.has_perm('complaints.manage') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  if v_status not in ('baru', 'siasatan', 'menunggu', 'selesai') then
    return jsonb_build_object('ok', false, 'code', 'bad_status');
  end if;
  select * into c from public.complaints where id = p_complaint_id;
  if c.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if c.status = v_status then
    return jsonb_build_object('ok', true, 'status', v_status);
  end if;
  update public.complaints
     set status = v_status,
         closed_at = case when v_status = 'selesai' then now() end,
         updated_at = now()
   where id = c.id;
  if c.from_club and c.club_id is not null then
    perform public.notify_club(c.club_id, 'Aduan ' || c.ticket || ' dikemas kini',
                               'Status: ' || case v_status
                                 when 'baru' then 'Baru diterima'
                                 when 'siasatan' then 'Dalam siasatan'
                                 when 'menunggu' then 'Menunggu tindakan'
                                 else 'Selesai' end,
                               'complaint', c.id);
  end if;
  return jsonb_build_object('ok', true, 'status', v_status);
end;
$$;
revoke execute on function public.set_complaint_status(uuid, text) from public, anon;
grant execute on function public.set_complaint_status(uuid, text) to authenticated, service_role;

-- ============================================================ officer dashboard
-- Same as v0.5.1, plus open_complaints (every aduan not yet Selesai).
create or replace function public.officer_dashboard() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  this_month date := date_trunc('month', (now() at time zone 'Asia/Kuching'))::date;
begin
  if not public.has_perm('tournaments.manage') then
    return jsonb_build_object('ok', false, 'code', 'not_authorized');
  end if;
  return jsonb_build_object(
    'ok', true,
    'total_entries', (select count(*) from public.tournament_entries e
                        join public.tournaments t on t.id = e.tournament_id
                       where e.status = 'confirmed' and t.status = 'upcoming'),
    'active_tournaments', (select count(*) from public.tournaments where status = 'upcoming'),
    'open_complaints', (select count(*) from public.complaints where status <> 'selesai'),
    'tournaments', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', t.id, 'title', t.title, 'category', t.category,
               'starts_on', t.starts_on, 'ends_on', t.ends_on,
               'entries', (select count(*) from public.tournament_entries e
                            where e.tournament_id = t.id and e.status = 'confirmed'))
             order by t.starts_on, t.id)
        from public.tournaments t where t.status = 'upcoming'), '[]'::jsonb),
    'trend', (
      select jsonb_agg(jsonb_build_object(
               'month', to_char(m, 'YYYY-MM'),
               'entries', (select count(*) from public.tournament_entries e
                            where e.status = 'confirmed'
                              and (e.created_at at time zone 'Asia/Kuching') >= m
                              and (e.created_at at time zone 'Asia/Kuching') < m + interval '1 month'))
             order by m)
        from generate_series(this_month - interval '5 months', this_month, interval '1 month') m));
end;
$$;
revoke execute on function public.officer_dashboard() from public, anon;
grant execute on function public.officer_dashboard() to authenticated;

-- ============================================================ retention
-- Aduan closed (Selesai) more than a year ago, with their storage files. The daily
-- retention function removes the files, then deletes the rows.
create or replace function public.expired_complaints()
returns table (complaint_id uuid, paths text[])
language sql stable security definer set search_path = public as $$
  select c.id,
         array(select o.name from storage.objects o
                where o.bucket_id = 'complaint_files' and o.name like c.id::text || '/%')
    from public.complaints c
   where c.status = 'selesai' and c.closed_at < now() - interval '1 year';
$$;
revoke execute on function public.expired_complaints() from public, anon, authenticated;
grant execute on function public.expired_complaints() to service_role;

-- Evidence files more than a day old whose aduan no longer exists (an officer deleted
-- it without removing the files first, or an upload for a deleted aduan).
create or replace function public.orphan_complaint_files() returns text[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(o.name), '{}')
    from storage.objects o
   where o.bucket_id = 'complaint_files'
     and o.created_at < now() - interval '1 day'
     and not exists (select 1 from public.complaints c
                      where c.id::text = split_part(o.name, '/', 1));
$$;
revoke execute on function public.orphan_complaint_files() from public, anon, authenticated;
grant execute on function public.orphan_complaint_files() to service_role;
