-- THROWAWAY TEST DATA for tool/e2e_supabase.ps1 on the LOCAL stack only.
-- Never load this into the live project.
--
-- Test logins (password ujian1234):
--   Member   : BBSA-9001 or 0100009001
--   Official : BBSA-9099 or 0100009099   (can verify QR cards)
--   Committee: BBSA-9050 or 0100009050   (Setiausaha: admin screens, no role changes)
--   Bendahari: BBSA-9060 / Pen. Bendahari: BBSA-9061 / Pemeriksa: BBSA-9070 / AJK: BBSA-9080
--   Admin    : BBSA-9100 or 0100009100   (admin screens + roles)

do $$
declare
  u record;
begin
  for u in select * from (values
    ('11111111-1111-1111-1111-111111111111'::uuid, 'ahli.ujian@bbsa.test'),
    ('99999999-9999-9999-9999-999999999999'::uuid, 'pegawai.ujian@bbsa.test'),
    ('55555555-5555-5555-5555-555555555555'::uuid, 'ajk.ujian@bbsa.test'),
    ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'::uuid, 'admin.ujian@bbsa.test'),
    ('66666666-6666-6666-6666-666666666660'::uuid, 'bendahari.ujian@bbsa.test'),
    ('66666666-6666-6666-6666-666666666661'::uuid, 'pbendahari.ujian@bbsa.test'),
    ('77777777-7777-7777-7777-777777777770'::uuid, 'pemeriksa.ujian@bbsa.test'),
    ('88888888-8888-8888-8888-888888888880'::uuid, 'ajkbiasa.ujian@bbsa.test')
  ) as t(id, email) loop
    insert into auth.users (instance_id, id, aud, role, email, encrypted_password,
      email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, recovery_token, email_change_token_new, email_change)
    values ('00000000-0000-0000-0000-000000000000', u.id, 'authenticated', 'authenticated',
      u.email, crypt('ujian1234', gen_salt('bf')), now(),
      '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', '');
    insert into auth.identities (id, user_id, provider_id, identity_data, provider,
      last_sign_in_at, created_at, updated_at)
    values (gen_random_uuid(), u.id, u.id::text,
      jsonb_build_object('sub', u.id::text, 'email', u.email), 'email', now(), now(), now());
  end loop;
end $$;

insert into public.members (id, user_id, member_no, full_name, short_name, phone, email,
  gender, category, role, joined_on, expires_on) values
  ('a0000000-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111',
   'BBSA-9001', 'Ahli Ujian', 'Ahli Ujian', '0100009001', 'ahli.ujian@bbsa.test',
   'L', 'Ahli Biasa', 'member', '2024-01-01', '2026-12-31'),
  ('a0000000-0000-0000-0000-000000000099', '99999999-9999-9999-9999-999999999999',
   'BBSA-9099', 'Pegawai Ujian', null, '0100009099', 'pegawai.ujian@bbsa.test',
   'L', 'Pegawai', 'official', '2024-01-01', '2026-12-31'),
  ('a0000000-0000-0000-0000-000000000050', '55555555-5555-5555-5555-555555555555',
   'BBSA-9050', 'AJK Ujian', null, '0100009050', 'ajk.ujian@bbsa.test',
   'W', 'AJK', 'committee', '2024-01-01', '2027-12-31'),
  ('a0000000-0000-0000-0000-000000000100', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
   'BBSA-9100', 'Admin Ujian', null, '0100009100', 'admin.ujian@bbsa.test',
   'L', 'AJK', 'admin', '2024-01-01', '2027-12-31'),
  ('a0000000-0000-0000-0000-000000000060', '66666666-6666-6666-6666-666666666660',
   'BBSA-9060', 'Bendahari Ujian', null, '0100009060', 'bendahari.ujian@bbsa.test',
   'W', 'AJK', 'committee', '2024-01-01', '2027-12-31'),
  ('a0000000-0000-0000-0000-000000000061', '66666666-6666-6666-6666-666666666661',
   'BBSA-9061', 'Pen Bendahari Ujian', null, '0100009061', 'pbendahari.ujian@bbsa.test',
   'L', 'AJK', 'committee', '2024-01-01', '2027-12-31'),
  ('a0000000-0000-0000-0000-000000000070', '77777777-7777-7777-7777-777777777770',
   'BBSA-9070', 'Pemeriksa Ujian', null, '0100009070', 'pemeriksa.ujian@bbsa.test',
   'L', 'AJK', 'committee', '2024-01-01', '2027-12-31'),
  ('a0000000-0000-0000-0000-000000000080', '88888888-8888-8888-8888-888888888880',
   'BBSA-9080', 'AJK Biasa Ujian', null, '0100009080', 'ajkbiasa.ujian@bbsa.test',
   'L', 'AJK', 'committee', '2024-01-01', '2027-12-31');

-- Association positions (test accounts).
update public.members set position = 'setiausaha' where member_no = 'BBSA-9050';
update public.members set position = 'bendahari' where member_no = 'BBSA-9060';
-- 9061, 9070 and 9080 hold no position: plain accounts with no permissions (v0.4).
update public.members set role = 'member' where member_no in ('BBSA-9061', 'BBSA-9070', 'BBSA-9080');

insert into public.members (member_no, full_name, phone, gender, expires_on)
select 'BBSA-91' || lpad(n::text, 2, '0'), 'Pemain Ujian ' || n, '01000091' || lpad(n::text, 2, '0'), g, '2026-12-31'
from (values (1, 'L'), (2, 'L'), (3, 'L'), (4, 'W'), (5, 'W')) as t(n, g);

insert into public.ranking_adjustments (member_id, points)
select id, 1000 - (row_number() over (order by member_no))::int * 10
from public.members where member_no like 'BBSA-91%' or member_no = 'BBSA-9001';

insert into public.payments (member_id, amount, status, provider, provider_ref, covers_until, created_at, paid_at)
values
  ('a0000000-0000-0000-0000-000000000001', 50, 'success', 'manual', 'TEST-2026', '2026-12-31', '2026-01-01', '2026-01-01'),
  ('a0000000-0000-0000-0000-000000000001', 50, 'success', 'manual', 'TEST-2025', '2025-12-31', '2025-01-01', '2025-01-01'),
  ('a0000000-0000-0000-0000-000000000001', 50, 'success', 'manual', 'TEST-2024', '2024-12-31', '2024-01-01', '2024-01-01');

-- Clubs (v0.4). Logins: BBSA-K901 / 0100007001 (active), BBSA-K902 (terminated),
-- BBSA-K903 (active), BBSA-K904 (fee expired: tamat), password ujian1234.
do $$
declare
  u record;
begin
  for u in select * from (values
    ('c1000000-0000-0000-0000-000000000001'::uuid, 'kelab1.ujian@bbsa.test'),
    ('c2000000-0000-0000-0000-000000000002'::uuid, 'kelab2.ujian@bbsa.test'),
    ('c3000000-0000-0000-0000-000000000003'::uuid, 'kelab3.ujian@bbsa.test'),
    ('c4000000-0000-0000-0000-000000000004'::uuid, 'kelab4.ujian@bbsa.test')
  ) as t(id, email) loop
    insert into auth.users (instance_id, id, aud, role, email, encrypted_password,
      email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, recovery_token, email_change_token_new, email_change)
    values ('00000000-0000-0000-0000-000000000000', u.id, 'authenticated', 'authenticated',
      u.email, crypt('ujian1234', gen_salt('bf')), now(),
      '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', '');
    insert into auth.identities (id, user_id, provider_id, identity_data, provider,
      last_sign_in_at, created_at, updated_at)
    values (gen_random_uuid(), u.id, u.id::text,
      jsonb_build_object('sub', u.id::text, 'email', u.email), 'email', now(), now(), now());
  end loop;
end $$;

insert into public.clubs (id, user_id, club_no, name, contact1_name, contact1_phone,
  contact2_name, contact2_phone, joined_on, expires_on, status, terminated_at, terminate_reason) values
  ('d0000000-0000-0000-0000-000000000901', 'c1000000-0000-0000-0000-000000000001', 'BBSA-K901',
   'Kelab Ujian Satu', 'Ketua Satu', '0100007001', 'Ahli Satu', '0100007011',
   '2024-01-01', (date_trunc('year', current_date) + interval '1 year - 1 day')::date, 'active', null, null),
  ('d0000000-0000-0000-0000-000000000902', 'c2000000-0000-0000-0000-000000000002', 'BBSA-K902',
   'Kelab Ujian Dua', 'Ketua Dua', '0100007002', null, null,
   '2024-01-01', '2025-12-31', 'terminated', now(), 'Yuran 2026 tidak dibayar'),
  ('d0000000-0000-0000-0000-000000000903', 'c3000000-0000-0000-0000-000000000003', 'BBSA-K903',
   'Kelab Ujian Tiga', 'Ketua Tiga', '0100007009', null, null,
   '2024-01-01', (date_trunc('year', current_date) + interval '1 year - 1 day')::date, 'active', null, null),
  ('d0000000-0000-0000-0000-000000000904', 'c4000000-0000-0000-0000-000000000004', 'BBSA-K904',
   'Kelab Ujian Empat', 'Ketua Empat', '0100007010', null, null,
   '2024-01-01', current_date - 1, 'active', null, null);

insert into public.tournaments (id, title, starts_on, ends_on, venue, venue_short,
  format, team_size, capacity, status, results_published, sort) values
  ('b0000000-0000-0000-0000-000000000001', 'Ujian Beregu', '2026-11-14', '2026-11-15',
   'Gelanggang Ujian', 'Ujian', 'beregu', 3, 32, 'upcoming', false, 1),
  ('b0000000-0000-0000-0000-000000000003', 'Ujian Individu', '2026-12-05', '2026-12-06',
   'Gelanggang Ujian', 'Ujian', 'individu', 1, 64, 'upcoming', false, 2),
  ('b0000000-0000-0000-0000-000000000004', 'Ujian Selesai', '2026-08-15', '2026-08-16',
   'Gelanggang Ujian', 'Ujian', 'individu', 1, 64, 'completed', true, 3);

-- v0.4 categories and public entries. Fixture tournaments in 2027 (age rule
-- counts by the tournament's year: 2027 - 45 = born 1982 or earlier).
update public.tournaments set category = 'beregu'
 where id in ('b0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-000000000004');
insert into public.tournaments (id, title, starts_on, ends_on, venue, venue_short, capacity,
  status, results_published, sort, category) values
  ('b0000000-0000-0000-0000-000000000005', 'Ujian Beregu 2027', '2027-03-06', '2027-03-07', 'Gelanggang Ujian', 'Ujian', 2, 'upcoming', false, 5, 'beregu'),
  ('b0000000-0000-0000-0000-000000000006', 'Ujian Veteran 2027', '2027-04-03', '2027-04-03', 'Gelanggang Ujian', 'Ujian', 32, 'upcoming', false, 6, 'veteran'),
  ('b0000000-0000-0000-0000-000000000007', 'Ujian Veteran Mix 2027', '2027-05-01', '2027-05-01', 'Gelanggang Ujian', 'Ujian', 32, 'upcoming', false, 7, 'veteran_mix'),
  ('b0000000-0000-0000-0000-000000000008', 'Ujian Triple Mix 2027', '2027-06-05', '2027-06-05', 'Gelanggang Ujian', 'Ujian', 32, 'upcoming', false, 8, 'triple_mix'),
  ('b0000000-0000-0000-0000-000000000009', 'Ujian Wanita 2027', '2027-07-03', '2027-07-03', 'Gelanggang Ujian', 'Ujian', 32, 'upcoming', false, 9, 'wanita');

-- Retention fixtures: a tournament that ended 40 days ago and one 10 days ago.
insert into public.tournaments (id, title, starts_on, ends_on, venue, venue_short, status,
  results_published, sort, category) values
  ('b0000000-0000-0000-0000-00000000000a', 'Ujian Lama', current_date - 41, current_date - 40, 'Gelanggang Ujian', 'Ujian', 'completed', false, 10, 'beregu'),
  ('b0000000-0000-0000-0000-00000000000b', 'Ujian Baru Selesai', current_date - 11, current_date - 10, 'Gelanggang Ujian', 'Ujian', 'completed', false, 11, 'beregu');
insert into public.tournament_entries (id, tournament_id, team_name, contact_phone) values
  ('e0000000-0000-0000-0000-00000000000a', 'b0000000-0000-0000-0000-00000000000a', 'Pasukan Lama', '0123456789'),
  ('e0000000-0000-0000-0000-00000000000b', 'b0000000-0000-0000-0000-00000000000b', 'Pasukan Baru', '0123456789');
insert into public.entry_players (entry_id, tournament_id, ord, full_name, id_type, id_no, country, birth_year, gender) values
  ('e0000000-0000-0000-0000-00000000000a', 'b0000000-0000-0000-0000-00000000000a', 1, 'Lama Satu', 'mykad', '800101135671', 'Malaysia', 1980, 'L'),
  ('e0000000-0000-0000-0000-00000000000a', 'b0000000-0000-0000-0000-00000000000a', 2, 'Lama Dua', 'other', 'B7654321', 'Brunei', 1985, 'W'),
  ('e0000000-0000-0000-0000-00000000000b', 'b0000000-0000-0000-0000-00000000000b', 1, 'Baru Satu', 'mykad', '810101135673', 'Malaysia', 1981, 'L'),
  ('e0000000-0000-0000-0000-00000000000b', 'b0000000-0000-0000-0000-00000000000b', 2, 'Baru Dua', 'mykad', '820101135672', 'Malaysia', 1982, 'W');

-- v0.5 club-hosted tournaments: a pending and a rejected request by K901.
insert into public.tournaments (id, title, starts_on, ends_on, venue, venue_short, capacity,
  status, results_published, sort, category, host_club_id, approval, review_note, submitted_at) values
  ('b0000000-0000-0000-0000-00000000000c', 'Kelab Pending', '2027-08-07', '2027-08-07', 'Gelanggang Kelab', 'Kelab', 16,
   'upcoming', false, 12, 'beregu', 'd0000000-0000-0000-0000-000000000901', 'pending', null, now()),
  ('b0000000-0000-0000-0000-00000000000d', 'Kelab Ditolak', '2027-09-04', '2027-09-04', 'Gelanggang Kelab', 'Kelab', 16,
   'upcoming', false, 13, 'beregu', 'd0000000-0000-0000-0000-000000000901', 'rejected', 'Tarikh bertembung', now());

insert into public.tournament_results (tournament_id, position, entry_label) values
  ('b0000000-0000-0000-0000-000000000004', 1, 'Pemain Ujian 1'),
  ('b0000000-0000-0000-0000-000000000004', 2, 'Pemain Ujian 2');

insert into public.announcements (title, body, published_on) values
  ('Pengumuman Ujian', 'Teks ujian.', '2026-09-12');
insert into public.notifications (title, body, created_at) values
  ('Notifikasi Ujian', 'Teks ujian.', '2026-09-12 09:00+08');
insert into public.gallery_albums (title, event_date) values ('Album Ujian', '2026-08-15');
insert into public.committee_members (name, role, sort) values ('AJK Ujian', 'Presiden', 1);
insert into public.contacts (kind, label, value, sort) values ('phone', 'Telefon', '+60 00-000 0000', 1);
