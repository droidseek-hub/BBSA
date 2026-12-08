# BBSA v0.4 Customer Requirements Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development
> (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps
> use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rebuild the BBSA backend for the customer's model, then brief Codex to rebuild
the app and release v0.4.0. The model is:

- affiliated clubs with one login each and RM60 a year;
- public tournament entry, Takwim and gallery, with no login;
- 7 tournament categories with an age rule;
- 4 officers who each have full access.

**Architecture:**

- New migrations add these on top of the v0.3 schema:
  - `clubs`;
  - `tournament_entries` and `entry_players`;
  - anon-callable security-definer RPCs.
- Fee RPCs move from `members` to `clubs`.
- Permissions shrink to 4 positions that each hold `all_perms()`.
- A daily Edge Function deletes gallery albums older than 1 year, and clears player ID
  numbers 30 days after a tournament.

**Tech Stack:**

- Supabase: Postgres 15, RLS, `pg_cron` and `pg_net`.
- Deno Edge Functions.
- The PowerShell e2e harness, `tool/e2e_supabase.ps1`.
- Flutter, built by Codex.

**Spec:** `docs/superpowers/specs/2026-12-08-customer-requirements-design.md`

## Global Constraints

- **Worktrees:**
  - Backend work happens in `C:\Users\Ali Morshidi\Documents\BBSA-Backend`, branch
    `claude/roles-fees`, fast-forwarded to `main` first.
  - App work happens in `BBSA-Frontend`, branch `codex/roles-fees-ui`, on v0.3.4. Codex
    owns it.
- **Migration names:** new migrations use the versions `20261209000000` to
  `20261209000004`. Each version must be unique.
- **Fee:** `fee_settings.annual_fee = 60.00`.
- **Renewal:** `renewal_until()` stays the same: membership runs to 31 December.
- **Positions:** only `pengerusi`, `timbalan_pengerusi`, `setiausaha` and `bendahari`
  exist. Each holds `all_perms()`. `admin` keeps `all_perms()`.
- **Categories:** `beregu`, `triple`, `triple_mix`, `veteran`, `triple_veteran`,
  `veteran_mix` and `wanita`.
- **Age rule:** a player is 45+ when `extract(year from starts_on) - birth_year >= 45`.
- **Veteran mix:** exactly 1 player is 45+, and 2 are under 45.
- **MyKad:** the ID is 12 digits.
  - Birth year: YY from the first two digits. It is `19YY` if YY is greater than the
    current two-digit year; otherwise it is `20YY`.
  - Gender: the last digit; odd is `L`, even is `W`.
- **Foreign ID:** `id_type = 'other'`. The player types the country, the gender (`L` or
  `W`) and the birth year (1900 to the current year).
- **Public visibility:** anyone can see team and player names, and nothing more. `id_no`
  is never readable by anon or by club logins.
- **Retention:**
  - albums whose `event_date` is older than today minus 1 year are deleted;
  - `entry_players.id_no` is set to null when `ends_on` is older than today minus 30
    days.
- **Error codes:** RPCs return `{ok:false, code:'...'}` using the codes named in each
  task. The app maps them to BM text.
- **Repo and secrets:**
  - No bank details or keys in the repo.
  - Never print `service_role` or `sb_secret`.
  - Every live step (`db push`, `functions deploy`, release) needs the owner's yes.
- **Git:**
  - Author: `droidseek-hub <droidseek-hub@users.noreply.github.com>`.
  - Trailer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **The same ID entered twice in one tournament,** in different teams. Expect the second
   entry to be refused with `duplicate_player`. Tested in Task 4.
2. **MyKad with a non-digit or 11-digit value,** or a foreign birth year in the future.
   Expect `bad_id` or `bad_birth_year`, and no row written. Tested in Task 4.
3. **A terminated club tries to pay,** or logs in after termination. Expect the login to
   succeed, but `submit_fee_payment` to return `club_terminated`. Tested in Task 2.
4. **Anon reads `entry_players` directly through REST.** Expect 0 rows, or an error. The
   `public_entries()` RPC exposes names only. Tested in Task 4.
5. **A registration after `registration_closes`,** or past `capacity`. Expect `closed`, or
   `full`. Tested in Task 4.

---

### Task 0: Sync and commit the docs

**Files:**
- Commit: `docs/superpowers/specs/2026-12-08-customer-requirements-design.md`
- Commit: this plan

- [ ] **Step 1:** In `BSSA` (`main`), commit both docs. Message: `Add v0.4 customer
  requirements design and plan`.
- [ ] **Step 2:** In `BBSA-Backend`, run `git merge --ff-only main`. Expected: the HEAD
  equals the head of `main`.

### Task 1: Four officers, full access

**Files:**
- Create: `supabase/migrations/20261209000000_four_officers.sql`
- Modify: `supabase/functions/members-admin/index.ts` (the `POSITIONS` list, and the
  `ajk` exception in `createAccount`)
- Modify: `tool/e2e_supabase.ps1` (the position and permission checks)
- Modify: `supabase/tests/test_data.sql` (the fixtures that use removed positions)

**Interfaces:**
- Produces: `position_perms(p text) returns text[]`:
  - `all_perms()` for the 4 positions;
  - `array[]` for anything else.
- Produces: the `members.position` check is one of the 4 positions. The unique index
  `members_single_office` now covers every position.
- Produces: `acting_assignments` is emptied. `my_perms()` no longer reads it, and the
  `set_acting` RPC is dropped.

- [ ] **Step 1: Write the failing e2e checks.**
  - `'setiausaha has fees.settings'`: `my_access` for the Setiausaha fixture lists
    `fees.settings`.
  - `'bendahari can create tournaments'`: a Bendahari insert into `tournaments` returns
    201.
  - `'ajk position refused'`: `assign_position(<no>, 'ajk')` returns `code =
    'bad_position'`.
  - `'removed position refused on create'`: members-admin create with
    `position='ajk'` returns 400 `bad_position`.
- [ ] **Step 2:** Run `powershell -ExecutionPolicy Bypass -File tool\e2e_supabase.ps1`.
  Expected: the 4 new checks FAIL.
- [ ] **Step 3: Write the migration.**
  - Set `position = null` where the position is not one of the 4.
  - Delete from `acting_assignments`.
  - Replace the check constraint.
  - Recreate the unique index without the `ajk` exclusion.
  - Redefine `position_perms`, `position_rank` and `my_perms`.
  - Drop `set_acting`.
  - Update `members-admin` so `POSITIONS` holds only the 4.
  - Fix the fixtures that use the removed positions: make them hold no position, or
    change them to one of the 4.
- [ ] **Step 4:** Run the e2e tests. Expected: the new checks PASS. Delete or rewrite the
  old checks that assert assistant or AJK limits; list them in the commit message.
- [ ] **Step 5: Commit.** Message: `Four officers with full access`.

### Task 2: Clubs, club login, RM60 fees, termination

**Files:**
- Create: `supabase/migrations/20261209000001_clubs.sql`
- Modify: `supabase/functions/_shared/common.ts`:
  - `findMember`: when no member matches, also look up `clubs` by `club_no` or by
    `contact1_phone`.
  - Return the club's `user_id`.
- Modify: `supabase/functions/members-admin/index.ts`: new action `create_club`.
- Modify: `supabase/tests/test_data.sql`: 2 clubs.
  - `BBSA-K901` is active, password `ujian1234`.
  - `BBSA-K902` is terminated.
- Modify: `tool/e2e_supabase.ps1`

**Interfaces:**
- Produces the table `clubs`:
  - `id uuid pk`;
  - `club_no text unique` (`'BBSA-K' || lpad(seq, 3, '0')`);
  - `name text not null`;
  - `contact1_name`, `contact1_phone`, `contact2_name`, `contact2_phone` (text; the
    `contact2_*` columns are nullable);
  - `user_id uuid unique references auth.users`;
  - `joined_on date`, `expires_on date`;
  - `status text check in ('active', 'terminated') default 'active'`;
  - `terminated_at`, `terminated_by uuid → members`, `terminate_reason text`;
  - `created_at`.
- RLS on `clubs`:
  - a club reads its own row (`user_id = auth.uid()`);
  - holders of `members.view` read all rows;
  - holders of `members.edit` update them;
  - no anon access.
- Produces `club_state(c clubs) returns text`: `'ditamatkan'` if terminated, otherwise
  `member_status(c.expires_on)` (`aktif`, `tamat` or `tidak_aktif`).
- Produces `my_club() returns jsonb`: `{club_no, name, contacts…, expires_on, state}`,
  or null.
- Produces `is_club() returns boolean`.
- Produces `my_access()`, extended:
  - for a club login it returns `{kind:'club', perms:[]}`;
  - for officers it returns `{kind:'officer', role, position, perms}`;
  - an officer has a members row; a club does not.
- `payments`:
  - add `club_id uuid references clubs on delete cascade`;
  - `member_id` becomes nullable;
  - add a check that exactly one of `member_id` and `club_id` is set;
  - replace `payments_one_pending` with one pending payment per `club_id`.
- `notifications`: add `club_id uuid references clubs on delete cascade`. The policy
  "own notifications" also matches `club_id = (select id from clubs where user_id =
  auth.uid())`. `notification_reads` gets `club_id` (nullable), with `member_id` now
  nullable as well.
- Rewritten, each keeping its signature except where noted:
  - `submit_fee_payment(p_receipt_path, p_note)`: resolves the club from `auth.uid()`.
    Codes: `not_club`, `club_terminated`, `receipt_required`, `already_pending`.
  - `record_payment(p_club_no text, p_method text, p_receipt_path text, p_note text)`:
    the first parameter is renamed. Code: `club_not_found`.
  - `apply_payment`, `review_payment` and `void_payment`: update `clubs.expires_on` and
    notify the club through `notify_club(p_club uuid, …)`.
  - `payment_queue(p_status)`: returns `club_no`, `club_name` in place of `member_no`,
    `full_name`.
- Produces `terminate_club(p_club_no text, p_reason text) returns jsonb`:
  - needs `members.edit`;
  - codes `not_authorized`, `club_not_found`, `reason_required`;
  - notifies the club.
- Produces `reinstate_club(p_club_no text) returns jsonb`.
- Produces `list_clubs(p_query text default null) returns table(club_no, name,
  contact1_name, contact1_phone, contact2_name, contact2_phone, expires_on, state)`.
  Needs `members.view`.
- Produces `verify_club(p_club_no text) returns table(club_no, name, state, expires_on)`.
  Needs `card.scan`.
- Policies:
  - The `receipts` bucket insert policy allows `is_member() or is_club()`.
  - `payment_info` and the `payment_qr` read policies also allow `is_club()`.
- `update fee_settings set annual_fee = 60.00`.
- `members-admin` `create_club`:
  - input `{name, contact1_name, contact1_phone, contact2_name?, contact2_phone?, email,
    password}`;
  - needs `members.create`;
  - creates the auth user and the `clubs` row together, or neither;
  - returns `{ok, club_no}`;
  - 409 `phone_taken` if `contact1_phone` matches another club or member.

- [ ] **Step 1: Write the failing e2e checks.**
  - `'club login by club no'`: login with `BBSA-K901` / `ujian1234` returns 200 and a
    token.
  - `'club sees own club only'`: GET `/rest/v1/clubs` with the club token returns 1 row,
    `BBSA-K901`.
  - `'anon cannot list clubs'`.
  - `'club my_access kind'`: `my_access().kind = 'club'`.
  - `'club submits receipt'`: upload `receipts/<uid>/r.png`, then `submit_fee_payment`;
    expect ok and `amount = 60`.
  - `'bendahari approves club payment'`: `review_payment` returns ok, and the club's
    `expires_on` is 31 December.
  - `'club notified of approval'`: the club's notifications include `'Yuran
    diluluskan'`.
  - `'terminated club cannot pay'`: `BBSA-K902` gets `club_terminated`.
  - `'terminate needs reason'`: `reason_required`.
  - `'setiausaha terminates and reinstates'`: the state goes `ditamatkan`, then
    `aktif`.
  - `'officer creates club'`: `create_club` returns 200 and `club_no` like `BBSA-K*`.
    The new club can log in.
  - `'club cannot create club'`: 403.
- [ ] **Step 2:** Run the e2e tests. Expected: the new checks FAIL.
- [ ] **Step 3:** Write the migration, the `common.ts` change and `create_club`.
  - Notifications for clubs reuse the titles of the member versions.
- [ ] **Step 4:** Run the e2e tests.
  - Expected: all club checks PASS.
  - The old member-fee checks are rewritten to use the club fixtures.
  - The old member QR check moves to `verify_club`.
- [ ] **Step 5: Commit.** Message: `Clubs: login, RM60 fees, termination`.

### Task 3: Close in-app applications

**Files:**
- Create: `supabase/migrations/20261209000002_walk_in_only.sql`
- Modify: `tool/e2e_supabase.ps1`

**Interfaces:**
- `submit_application` and `application_status`: revoke execute from anon and
  authenticated. The tables stay, for history.
- `members-admin`: the `approve_application` and `reject_application` actions return 410
  `applications_closed`.

- [ ] **Step 1: Write the failing check.** `'public application closed'`: an anon
  `submit_application` returns a code of 400 or more.
- [ ] **Step 2:** Run the e2e tests. Expected: it FAILs, and the old application checks
  still pass.
- [ ] **Step 3:** Write the migration and the members-admin change. Delete the old
  application e2e checks.
- [ ] **Step 4:** Run the e2e tests. Expected: PASS.
- [ ] **Step 5: Commit.** Message: `Applications are walk-in only`.

### Task 4: Categories and public tournament entries

**Files:**
- Create: `supabase/migrations/20261209000003_public_entries.sql`
- Modify: `supabase/functions/` (none)
- Modify: `supabase/tests/test_data.sql`:
  - set `category` on the fixture tournaments;
  - add a `veteran_mix` and a `triple_mix` upcoming tournament.
- Modify: `tool/e2e_supabase.ps1`

**Interfaces:**
- `tournaments`:
  - add `category text check in (7 values)`, nullable for old rows;
  - `team_size` is derived by `category_size(c text) returns int`: 2 for `beregu`,
    `veteran` and `wanita`; 3 for the others;
  - `active_member_only` is ignored.
- Produces `parse_mykad(p text) returns table(birth_year int, gender text)`. It returns no
  rows when the value is not 12 digits.
- Produces `tournament_entries`:
  - `id`, `tournament_id → tournaments on delete cascade`;
  - `team_name text not null`, `contact_phone text not null`;
  - `club_id uuid null → clubs`;
  - `status text check in ('confirmed', 'cancelled') default 'confirmed'`;
  - `created_at`.
- Produces `entry_players`:
  - `entry_id → tournament_entries on delete cascade`, `tournament_id`;
  - `full_name text not null`;
  - `id_type text check in ('mykad', 'other')`, `id_no text` (nullable after the purge);
  - `country text not null default 'Malaysia'`;
  - `birth_year int not null`, `gender text check in ('L', 'W')`;
  - `unique (tournament_id, id_no)`.
- RLS on both tables:
  - select needs `tournaments.manage`;
  - no direct insert, update or delete for anyone except through RPCs and the
    `tournaments.manage` holders.
- Produces `register_entry(p_tournament_id uuid, p_team_name text, p_contact_phone text,
  p_players jsonb) returns jsonb`:
  - anon and authenticated can execute it;
  - each player is `{full_name, id_type, id_no, country?, gender?, birth_year?}`;
  - it sets `club_id` when the caller `is_club()`.
  - Codes, checked in this order:
    1. `not_found`
    2. `closed`: not upcoming, or outside the open and close window
    3. `team_name_required`
    4. `phone_required`
    5. `team_size` (with `team_size`)
    6. `bad_id` (with `index`)
    7. `bad_birth_year` (with `index`)
    8. `bad_gender` (with `index`)
    9. `duplicate_player` (with `index`)
    10. `category_rule` (with `rule`):
        - `veteran_age`
        - `veteran_mix`
        - `mix_gender`
        - `wanita_only`
    11. `full`
  - It returns `{ok:true, entry_id}`.
- Produces `public_entries(p_tournament_id uuid) returns table(entry_id, team_name,
  players text[])`. Anon can execute it. It returns names only, for confirmed entries.
- Produces `entry_list(p_tournament_id uuid) returns table(...)`, for officers only. It
  returns every column plus `check_on_site boolean` (`id_type = 'other'`).
- Produces `cancel_entry(p_entry_id uuid) returns jsonb`. Needs `tournaments.manage`.
- Produces `takwim(p_year int default null) returns table(tournament_id, title,
  category, starts_on, ends_on, venue_short, status, winners jsonb)`:
  - anon can execute it;
  - `winners` holds the top 3 `{position, entry_label}` of published results;
  - for upcoming tournaments it is null.
- `tournament_results` `read published` stays readable by anon.
- The old `register_for_tournament`: revoke execute.

- [ ] **Step 1: Write the failing e2e checks**, using the anon key with no token.
  - `'anon registers beregu with mykad'`: 2 players with valid IC numbers return ok.
  - `'public entries show names only'`: the `public_entries` row has `players` and no
    `id_no` key.
  - `'anon cannot read entry_players'`: GET `/rest/v1/entry_players` returns 0 rows or
    401.
  - `'duplicate player refused'`: the same IC in a second team returns
    `duplicate_player`.
  - `'bad mykad refused'`: an 11-digit value returns `bad_id`, `index 0`.
  - `'future birth year refused'`: `other` with `birth_year` next year returns
    `bad_birth_year`.
  - `'veteran age enforced'`: a player born in the tournament year minus 44 returns
    `veteran_age`.
  - `'veteran age counts by year'`: a player born in the tournament year minus 45 is
    accepted, whatever the birth month.
  - `'veteran mix needs exactly one 45+'`: two players aged 45+ and one under return
    `veteran_mix`; one aged 45+ and two under are accepted.
  - `'triple mix needs both genders'`: 3 men return `mix_gender`.
  - `'wanita women only'`: one man returns `wanita_only`.
  - `'foreign player accepted'`: `id_type other`, country `Brunei`, gender `L`, birth
    year 1980 are accepted, and `entry_list` shows `check_on_site = true`.
  - `'closed tournament refused'`: a completed tournament returns `closed`.
  - `'full tournament refused'`: when capacity is reached, the response is `full`.
  - `'takwim lists winners'`: a completed tournament has `winners[0].position = 1`.
  - `'old register_for_tournament revoked'`.
- [ ] **Step 2:** Run the e2e tests. Expected: the new checks FAIL.
- [ ] **Step 3:** Write the migration.
  - IC check: `^\d{12}$`.
  - The mix rule:

    ```sql
    -- per category, with n45 = count(players aged 45+), nw = count(gender='W')
    -- veteran, triple_veteran: n45 = size        else 'veteran_age'
    -- veteran_mix:             n45 = 1           else 'veteran_mix'
    -- triple_mix:              nw in (1, 2)      else 'mix_gender'
    -- wanita:                  nw = size         else 'wanita_only'
    ```

  - Old member-based tournament checks: delete them from the e2e tests.
- [ ] **Step 4:** Run the e2e tests. Expected: PASS.
- [ ] **Step 5: Commit.** Message: `Public tournament entries with categories`.

### Task 5: Public gallery and retention job

**Files:**
- Create: `supabase/migrations/20261209000004_public_gallery.sql`
- Create: `supabase/functions/retention/index.ts`
- Modify: `supabase/config.toml` (`[functions.retention] verify_jwt = false`)
- Modify: `tool/e2e_supabase.ps1`

**Interfaces:**
- `gallery_albums`:
  - add `tournament_id uuid null → tournaments on delete set null`;
  - the select policies on albums and photos become `using (true)`;
  - grant select to anon.
- The `albums` bucket becomes `public = true`. Photos load from
  `/storage/v1/object/public/albums/<path>`.
- Produces `expired_albums() returns table(album_id uuid, paths text[])`:
  - albums with `event_date < current_date - interval '1 year'`;
  - only `service_role` can execute it.
- Produces `purge_player_ids() returns int`:
  - sets `id_no = null` for players of tournaments with `ends_on < current_date - 30`;
  - only `service_role` can execute it.
- The Edge Function `retention`:
  - It needs the header `x-cron-secret` equal to the `CRON_SECRET` env. Otherwise it
    returns 403.
  - It removes each album's storage objects through `db.storage.from('albums').remove`,
    then deletes the album rows.
  - It calls `purge_player_ids`.
  - It returns `{ok, albums_deleted, ids_cleared}`.
- Schedule: a `pg_cron` job `bbsa-retention`, daily at 03:00 Malaysia time (19:00 UTC).
  - It uses `net.http_post` to `<project url>/functions/v1/retention`.
  - It reads the secret from `vault.decrypted_secrets`.
  - It is set up live after deploy, by a SQL snippet in the contract. It is not in the
    migration, because the URL and secret differ per environment.

- [ ] **Step 1: Write the failing e2e checks.**
  - `'anon lists albums'`: anon GET `/rest/v1/gallery_albums` returns 200 and at least
    one row.
  - `'anon downloads album photo'`: anon GET on the public object URL returns 200.
  - `'retention needs secret'`: a POST to `retention` without the header returns 403.
  - `'retention deletes old album'`: the fixture album dated 2 years ago is gone after
    the POST with the local secret.
  - `'retention clears ids after 30 days'`: the fixture entry of a tournament that ended
    40 days ago has `id_no` null.
  - `'retention keeps recent'`: an album from last month and an entry from 10 days ago
    remain.
- [ ] **Step 2:** Run the e2e tests. Expected: the new checks FAIL.
- [ ] **Step 3:** Write the migration and the function. The local `CRON_SECRET` goes in
  `supabase/functions/.env`, which is gitignored, with a test value.
- [ ] **Step 4:** Run the e2e tests, with `supabase functions serve --env-file
  supabase/functions/.env`. Expected: PASS.
- [ ] **Step 5: Commit.** Message: `Public gallery and retention job`.

### Task 6: Contract and AGENTS.md

**Files:**
- Create: `supabase/CLUBS_API.md`. It covers every interface from Tasks 1 to 5: inputs,
  outputs, codes with their BM text, and the live cron setup snippet.
- Modify: `AGENTS.md`:
  - the owner decisions table, replaced by the 2026-12-08 customer decisions;
  - the permissions section: 4 positions, full access;
  - "Current system", pointing to `CLUBS_API.md` from v0.4.
- Modify: `supabase/ROLES_FEES_API.md`: add a note at the top that v0.4 replaces it.

- [ ] **Step 1:** Write both documents.
- [ ] **Step 2:** Check that every RPC named in `CLUBS_API.md` exists. Run `grep -c` for
  each function name in `migrations/2026120900000*.sql`. Expected: at least 1 for each.
- [ ] **Step 3: Commit.** Message: `CLUBS_API contract and AGENTS.md for v0.4`.

### Task 7: Codex brief for the v0.4 app

**Files:**
- Create: scratchpad `codex_followup7.md`.

The brief covers these screens, on the v0.3.4 look:

- **Public home**, with no login: upcoming tournaments, Takwim, Galeri, and a login
  button.
- **Tournament detail:** the category, and a **Daftar** form.
  - It asks for the team, the phone and N players.
  - For each player, MyKad or Pasport/ID lain. Other ID shows the country, gender and
    birth year.
  - All codes map to BM text.
  - The tournament shows the entries list through `public_entries`.
- **Takwim:** a calendar or list of upcoming bookings, plus finished tournaments with the
  top 3.
- **Galeri:** public, grouped by tournament. Download one photo or in bulk.
- **Club login:**
  - the club card with a QR code: `club_no`, state and expiry;
  - Yuran, with the RM60 payment sheet;
  - payment history;
  - notifications.
- **Officers:**
  - **Kelab:** list, create (`create_club`), terminate and reinstate;
  - entries per tournament (`entry_list`, with "semak di tapak" and cancel);
  - tournament form with the category dropdown;
  - results;
  - gallery album with a tournament link;
  - Jawatan with 4 positions;
  - Kewangan, unchanged but club-based.
- **Remove:** Ranking, the application form, the personal member card, and the AJK and
  assistant positions.
- **Version:** `pubspec` `version: 0.4.0+9`. Tests for the register form validation and
  the code mapping.

- [ ] **Step 1:** Write the brief.
- [ ] **Step 2:** Run it: `codex.cmd exec --cd BBSA-Frontend --sandbox workspace-write`,
  in the background.
- [ ] **Step 3:** Review the diff. Check that `flutter analyze --no-pub` and
  `flutter test --no-pub` pass. Commit as `v0.4.0: clubs, public tournaments, Takwim,
  public gallery`.

### Task 8: Go live (each step needs the owner's yes)

- [ ] **Step 1:** Fast-forward `main`, and push the backend and app commits.
- [ ] **Step 2:** Ask the owner the open questions:
  - existing person-member rows: keep them or delete them;
  - which accounts become the 4 officers.
- [ ] **Step 3:** Run `supabase db push --yes`. Expected: migrations `20261209000000` to
  `20261209000004` are applied.
- [ ] **Step 4:** Run `supabase functions deploy members-admin login retention`, and set
  `CRON_SECRET` with `supabase secrets set`, without printing it.
- [ ] **Step 5:** Run the cron setup snippet from `CLUBS_API.md`, with the owner's yes.
- [ ] **Step 6:** Build the APK as `0.4.0+9`, sign it, verify the certificate, and
  release `v0.4.0` with `release.ps1`.
