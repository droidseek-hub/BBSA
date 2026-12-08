# Club-hosted Tournaments Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** let affiliated clubs propose tournaments that BBSA officers approve. Once
approved, a club tournament works like a BBSA one: it is on Takwim and open for public
registration. The host club helps run it.

**Architecture:**
- One `tournaments` table gains a host club, an approval state and a `cancelled` status.
- Row-level security hides tournaments that are not approved. Every security-definer
  public function filters the same way.
- Clubs write only through RPCs. Officers keep REST plus new approval RPCs.
- The app work goes to Codex through a brief, as in v0.4.

**Tech Stack:** Supabase Postgres (migrations, RLS, plpgsql RPCs), the PowerShell e2e suite
`tool/e2e_supabase.ps1`, and Flutter (Codex).

**Spec:** `docs/superpowers/specs/2026-12-08-club-hosted-tournaments-design.md`.

## Global Constraints

- Backend work in `C:\Users\Ali Morshidi\Documents\BBSA-Backend` (branch
  `claude/roles-fees`). App work in `BBSA-Frontend` (branch `codex/roles-fees-ui`), done by
  Codex only.
- The v0.4.1 app must keep working:
  - existing rows become `approved`;
  - the column default is `'approved'`;
  - no existing RPC changes its signature.
- Every RPC returns `jsonb {ok:true,…}` or `{ok:false, code, …}`, like `CLUBS_API.md`.
  Table functions raise `42501` without permission.
- Every new function is `security definer set search_path = public`. Execute is revoked
  from `public` and `anon`, and granted to `authenticated` and `service_role` unless stated.
- BM text for each new code goes in `CLUBS_API.md` §9.
- Run the e2e suite from `BBSA-Backend` with
  `bash .superpowers/sdd/2026-12-08-club-hosted-tournaments/e2e.sh`, a wrapper like v0.4's.
  It needs Docker, `supabase start`, and `supabase functions serve --env-file supabase/functions/.env`
  running.
- Git author `droidseek-hub <droidseek-hub@users.noreply.github.com>`, trailer
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Nothing goes live without the owner's yes for that step.

## Review Focus

1. **A pending, rejected or withdrawn tournament reaching anon** by its known ID:
   `rest/v1/tournaments?id=eq.<id>`, `public_entries`, `register_entry`, a `takwim` year
   filter. The expected result is no row, or `not_found`. This is pinned in Task 1.
2. **Club A acting on club B's tournament** through any club RPC, or through `entry_list`
   or `save_results` by ID. The expected result is `not_found` or `42501`, with nothing
   changed. Pinned in Tasks 2 and 4.
3. **A club escaping its folder,** for example a flyer `image_url` that points outside
   `club-posters/<own uid>/`, or at another site. The expected result is `bad_image`.
   Pinned in Task 2.
4. **Removing a team versus the date lock.** A club cancels its last confirmed entry, and
   the date and category then unlock. A cancelled entry must not count as "has entries".
   Pinned in Task 2.
5. **A terminated club in the middle of an event.** Its pending requests are rejected, and
   it loses host rights. Its approved tournament still shows publicly, and officers can
   run it. Pinned in Task 4.

---

### Revision R (2026-12-08): approval by official letter

The spec's Revision section replaces Tasks 1 to 3. Tasks 4 and 4b stay, minus the
termination rule. Nothing is live, so the 5 unreleased migrations are rewritten as 2:

- **`20261210000000_club_hosted_tournaments.sql`:**
  - `host_club_id` (`on delete restrict`), `cancel_reason`, and status `cancelled`;
  - `is_host`;
  - `takwim` with `host_name` and `note` (the `cancel_reason`);
  - `cancel_tournament`;
  - the host-notice trigger;
  - the host paths in `entry_list`, `cancel_entry` and `save_results`;
  - the results read policy for the host.
- **`20261210000001_club_logos.sql`:** the logo column, `my_club`, `public_clubs`,
  `set_my_club_logo` and the storage policies.

**Tests:** one v0.5 section that replaces the 5 sections:
- an officer creates a club tournament, and anon sees it with its host on Takwim;
- a club cannot insert or update tournaments through REST;
- cancel: a reason is needed, the tournament shows as Dibatalkan, registration is closed,
  and the host is notified;
- officer edits notify the host;
- the host's entry list, cancelling and drafts, and the "results ready" notice;
- a `tamat` host keeps its rights, a terminated host loses them, and a hosting club cannot
  be deleted;
- the logos.

The app (Task 6) drops the club request screens and the approval queue. It keeps the
officer's host-club picker, "Anjuran", Dibatalkan, the host's entries and results
screens, the logos, and the Home refresh.

### Task 0: Setup

**Files:** the gitignored workspace `.superpowers/sdd/2026-12-08-club-hosted-tournaments/`
(ledger and `e2e.sh`).

- [ ] **Step 1:** In `BBSA-Backend`, run `git merge --ff-only main`. Expected: HEAD at the
  design and plan commits.
- [ ] **Step 2:** Create the workspace and `e2e.sh`, copied from the v0.4 wrapper. Start the
  functions server. Run the suite.
  Expected: `223 passed, 0 failed`.

### Task 1: Host, approval and cancelled status; nothing unapproved goes public

**Files:**
- Create: `supabase/migrations/20261210000000_club_hosted_tournaments.sql`
- Modify: `supabase/tests/test_data.sql`, `tool/e2e_supabase.ps1`

**Interfaces:**
- Produces these columns on `tournaments`:
  - `host_club_id uuid references clubs(id) on delete restrict`;
  - `approval text not null default 'approved' check (approval in ('pending','approved','rejected'))`;
  - `review_note text`, `reviewed_by uuid references members(id) on delete set null`;
  - `reviewed_at timestamptz`, `submitted_at timestamptz`.
- `status` check: `('upcoming','completed','cancelled')`.
- Helper `public.is_host(p_tournament uuid) returns boolean`. It is true when the
  tournament's `host_club_id = my_club_id()` and that club's `club_state` is in
  `('aktif','tamat')`. Grant it to `authenticated`.
- New `tournaments` select policy, replacing "read tournaments":
  ```
  approval = 'approved' or has_perm('tournaments.manage') or host_club_id = my_club_id()
  ```
- `takwim`, `public_entries` and `register_entry` ignore rows where
  `approval <> 'approved'`. `register_entry` returns `not_found` for them, and `closed`
  for `status = 'cancelled'`.

**Fixtures** (`test_data.sql`):
- **Club K903:** active, auth uid `c3000000-0000-0000-0000-000000000003`, phone
  `0100007009`, password `ujian1234`.
- **Club K904:** status active but `expires_on` = yesterday (state `tamat`), uid
  `c4000000-0000-0000-0000-000000000004`, phone `0100007010`.
- **Tournament `b…0c`:** "Kelab Pending", hosted by K901, `approval='pending'`, category
  `beregu`, upcoming in 2027.
- **Tournament `b…0d`:** "Kelab Ditolak", hosted by K901, `approval='rejected'`,
  `review_note='Tarikh bertembung'`.

- [ ] **Step 1: Write the failing tests.** Add a section "Club-hosted tournaments (v0.5)"
  before the "v0.4 review minors" block. `$club3 = Get-Token 'BBSA-K903'` and
  `$club4 = Get-Token 'BBSA-K904'`.
  - `'existing tournaments are approved'`: GET `tournaments?select=approval&id=eq.$tB` as
    anon. Expect `approved`.
  - `'anon cannot see pending tournament'`: GET `tournaments?id=eq.<b…0c>` as anon. Expect
    a count of 0.
  - `'anon cannot see rejected tournament'`: the same check for `b…0d`.
  - `'host club sees its pending tournament'`: the same GET with `$club`. Expect 1.
  - `'other club cannot see pending tournament'`: the same GET with `$club3`. Expect 0.
  - `'officer sees pending tournament'`: the same GET with `$bnd`. Expect 1.
  - `'takwim hides pending'`: `takwim` with `p_year = 2027` as anon has no `b…0c`.
  - `'public_entries of pending is empty'`: `public_entries(b…0c)`. Expect 0 rows.
  - `'cannot register for pending tournament'`: `Register-Entry` on `b…0c`. Expect
    `not_found`.
  - `'new officer tournament approved by default'`: insert through REST as `$bnd`. Expect
    `approval = 'approved'` and `host_club_id` null.
- [ ] **Step 2:** Run the suite. Expected: FAIL, because the `approval` column and the
  fixture load fail. Accept a fixture-load failure as RED, the same ruling as v0.4 Task 2.
- [ ] **Step 3:** Write the migration and fixtures. Backfill:
  `update tournaments set approval = 'approved'`, which happens through the default.
  Redefine `takwim`, `public_entries` and `register_entry` from their latest definitions
  (`20261209000003` and `20261209000005`), adding the approval filter. In `register_entry`,
  `t.status <> 'upcoming'` already yields `closed`; keep that, and put the `not_found`
  check for unapproved rows before it.
  Ledger a ruling: "officer-created tournaments are approved by the column default
  `'approved'`, not by a trigger. Clubs can only insert through `submit_tournament`, which
  sets `pending` explicitly."
- [ ] **Step 4:** Run the suite. Expected: all checks pass.
- [ ] **Step 5:** Commit with the message "Club-hosted tournaments: host, approval, hidden
  until approved".

### Task 2: Club RPCs: submit, update, withdraw, booked dates and flyers

**Files:**
- Create: `supabase/migrations/20261210000001_club_tournament_actions.sql`
- Modify: `tool/e2e_supabase.ps1`

**Interfaces:**
- Consumes: Task 1 columns, `is_host`, `club_state(clubs)`, `my_club_id()` and
  `members_with_perm(text)`. It also uses the officer notifier pattern of
  `notify_payment_waiting`, which inserts one notification per member with
  `tournaments.manage`.
- `p_fields jsonb` keys:
  - `title`, `starts_on`, `ends_on`, `venue`, `venue_short`, `category`;
  - `capacity`, `registration_closes` (timestamptz), `description`;
  - `image_url`: null, or a public URL whose path contains
    `/object/public/gallery/club-posters/<auth.uid()>/`.
- **Produces `submit_tournament(p_fields jsonb) returns jsonb`.**
  - On success: `{ok, tournament_id, approval:'pending'}`.
  - Codes:
    - `not_club`, `club_not_active` (state is not `aktif`);
    - `too_many_pending` (3 or more already pending);
    - `title_required`, `venue_required`;
    - `bad_dates` (start before today, or end before start);
    - `bad_category`, `bad_capacity` (not null and below 1);
    - `bad_closing` (`registration_closes` on or after the start date);
    - `bad_image`.
  - `venue_short` defaults to `venue`.
  - It sets `submitted_at = now()` and notifies officers: "Permohonan kejohanan baharu",
    with link type `tournament`.
- **Produces `update_my_tournament(p_id uuid, p_fields jsonb) returns jsonb`.**
  - On success: `{ok, approval}`. Only the keys given are changed.
  - Codes:
    - `not_found`: not own, or `is_host` is false (for example the club is terminated);
    - `not_editable`: status is not `upcoming`;
    - `has_entries`: the dates or category change while confirmed entries exist;
    - `capacity_below_entries`;
    - plus the validation codes above.
  - It returns to `pending` when the dates or category change on an approved tournament,
    or when any edit is made to a rejected one. It then sets `submitted_at` and notifies
    officers.
- **Produces `withdraw_my_tournament(p_id uuid) returns jsonb`.**
  - On success: `{ok}`.
  - Codes: `not_found`, and `not_withdrawable` (approval is `approved`).
  - It deletes the row and its flyer object from `storage.objects`.
- **Produces `booked_dates(p_from date, p_to date)`.**
  - Returns a table: `tournament_id uuid, title text, starts_on date, ends_on date, host_name text, approval text`.
  - It includes approved and pending tournaments that are not cancelled and overlap the
    range. `host_name` is the club name, or `'BBSA'`.
  - Raises `42501` unless `is_club()` or `tournaments.manage`.
- **Produces a storage policy:** a club may insert, update and delete in bucket `gallery`
  where `name like 'club-posters/' || auth.uid() || '/%'` and `is_club()`.

- [ ] **Step 1: Write the failing tests.** Helper `New-TFields($title, $start)` returns a
  valid hashtable: category `beregu`, venue `Padang Ujian`, dates in 2027.
  - `'club submits tournament, pending'`: `$club`. Expect `ok` and `approval = 'pending'`.
  - `'officers notified of tournament request'`: `$bnd` notifications contain the title
    "Permohonan kejohanan baharu".
  - `'expired club cannot submit'`: `$club4`. Expect `club_not_active`.
  - `'terminated club cannot submit'`: `$club2`. Expect `club_not_active`.
  - `'fourth pending request refused'`: `$club` already has `b…0c` and the one above
    pending. Submit 1 more (ok), then 1 more. Expect `too_many_pending`.
  - `'past start refused'`. Expect `bad_dates`.
  - `'closing after start refused'`. Expect `bad_closing`.
  - `'foreign flyer url refused'`: `image_url` = `https://contoh.com/a.png`. Expect
    `bad_image`.
  - `'flyer in another club folder refused'`: an `image_url` with K903's uid. Expect
    `bad_image`.
  - `'club uploads flyer to own folder'`: `Send-File $club 'gallery'` to
    `club-posters/<K901 uid>/f.png`. Expect success.
  - `'club cannot upload outside its folder'`: the same upload to `club-posters/<K903 uid>/f.png`.
    Expect a code of 400 or more.
  - `'other club cannot update tournament'`: `$club3` calls `update_my_tournament` on
    `b…0c`. Expect `not_found`.
  - `'editing rejected request resubmits'`: `$club` edits the title of `b…0d`. Expect
    `approval = 'pending'`.
  - `'booked dates show pending and approved'`: `$club3` calls `booked_dates` for 2027.
    Expect `b…0c` (`pending`) and `$tB` (`approved`).
  - `'anon cannot read booked dates'`. Expect a code of 400 or more.
  - `'withdraw pending request'`: `$club` withdraws its new request. Expect `ok`, and the
    row is gone for `$bnd`.
- [ ] **Step 2:** Run the suite. Expected: FAIL. Each new RPC returns 404, "function not
  found".
- [ ] **Step 3:** Write the migration.
- [ ] **Step 4:** Run the suite. Expected: all checks pass.
- [ ] **Step 5:** Commit with the message "Clubs submit, edit and withdraw tournament
  requests".

### Task 3: Officer approval, cancellation and notices to the host club

**Files:**
- Create: `supabase/migrations/20261210000002_tournament_approval.sql`
- Modify: `tool/e2e_supabase.ps1`

**Interfaces:**
- **`approve_tournament(p_id uuid, p_note text default null) returns jsonb`.**
  - On success: `{ok, approval:'approved'}`.
  - Codes: `not_authorized` (no `tournaments.manage`), `not_found`, `not_pending`.
  - It sets `reviewed_by`, `reviewed_at` and `review_note`, and notifies the host:
    "Kejohanan diluluskan".
- **`reject_tournament(p_id uuid, p_reason text) returns jsonb`.**
  - Codes: `not_authorized`, `not_found`, `not_pending`, `reason_required`.
  - It notifies the host: "Kejohanan tidak diluluskan", with the reason.
- **`cancel_tournament(p_id uuid, p_reason text) returns jsonb`.**
  - On success: `{ok, status:'cancelled'}`.
  - Codes: `not_authorized`, `not_found`, `reason_required`, and `not_cancellable` (status
    is not `upcoming`).
  - It stores the reason in `review_note` and notifies the host, if any: "Kejohanan
    dibatalkan".
- **`tournament_queue()`** returns a table of pending tournaments, oldest `submitted_at`
  first. Columns:
  - `tournament_id, title, starts_on, ends_on, venue, category, capacity`;
  - `registration_closes, description, image_url, host_club_no, host_name, submitted_at`.

  It raises `42501` without `tournaments.manage`.
- **`takwim`** gains the columns `host_name text` and `note text`. The note is
  `review_note` when the tournament is cancelled, otherwise null. Drop the function and
  recreate it, because its return type changes. The v0.4.1 app reads columns by name, so
  extra columns are harmless.
- **Trigger `notify_host_on_officer_change`**, after update or delete on `tournaments`.
  - It acts only when `host_club_id` is not null and the caller has `tournaments.manage`.
  - **On update:** if `starts_on`, `ends_on`, `venue`, `category` or `capacity` changed, it
    notifies "Butiran kejohanan dikemas kini". If `results_published` became true, it
    notifies "Keputusan diterbitkan".
  - **On delete:** it notifies "Kejohanan dipadam".

- [ ] **Step 1: Write the failing tests.**
  - `'non-officer cannot approve'`: `$club` approves `b…0c`. Expect `not_authorized`.
  - `'officer queue lists pending oldest first'`: `$bnd` calls `tournament_queue`. It
    contains `b…0c` with `host_club_no = 'BBSA-K901'`.
  - `'reject needs reason'`. Expect `reason_required`.
  - `'officer approves club tournament'`: `$bnd` approves `b…0c`, then anon GET finds 1
    row.
  - `'club notified of approval'`: `$club` notifications contain "Kejohanan diluluskan".
  - `'approved club tournament on takwim with host'`: `takwim(2027)` row `b…0c` has
    `host_name` equal to K901's name.
  - `'approve twice refused'`. Expect `not_pending`.
  - `'officer edit notifies host'`: `$bnd` PATCHes the `venue` of `b…0c`. `$club`
    notifications contain "Butiran kejohanan dikemas kini".
  - `'cancel needs reason'`, and `'officer cancels tournament'`: `b…0c` becomes
    `cancelled`, anon still sees it, and `takwim.note` equals the reason.
  - `'cannot register for cancelled tournament'`. Expect `closed`.
  - `'cancel twice refused'`. Expect `not_cancellable`.
- [ ] **Step 2:** Run the suite. Expected: FAIL. The functions are missing.
- [ ] **Step 3:** Write the migration. A cancelled tournament keeps its `ends_on`, so
  `purge_player_ids` needs no change. Record a ruling that this was confirmed by reading
  its `where` clause.
- [ ] **Step 4:** Run the suite. Expected: all checks pass.
- [ ] **Step 5:** Commit with the message "Officers approve, reject and cancel tournaments;
  hosts notified".

### Task 4: The host club runs its tournament; lapse rules

**Files:**
- Create: `supabase/migrations/20261210000003_host_runs_tournament.sql`
- Modify: `tool/e2e_supabase.ps1`

**Interfaces:**
- **`entry_list(p_tournament_id)` and `cancel_entry(p_entry_id)`:** keep the signatures.
  Allow `has_perm('tournaments.manage') or is_host(tournament)`. When an officer cancels an
  entry of a club tournament, the host is notified: "Penyertaan dibatalkan oleh BBSA".
- **`save_results(p_tournament_id, p_rows, p_publish)`:** keep the signature, and add a
  host path.
  - `is_host(...)` may save only when `p_publish` is null and the tournament is not
    published. Otherwise it returns `not_authorized`.
  - After a host saves, officers are notified: "Keputusan <title> sedia untuk diterbitkan".
- **`tournament_results` select policy:** also `is_host(tournament_id)`.
- **`terminate_club`:** also sets that club's pending tournaments to `rejected`, with
  `review_note = 'Kelab ditamatkan'`.

- [ ] **Step 1: Write the failing tests.** Use the approved club tournament `b…0c` from
  Task 3, set back to `upcoming` by `$bnd` through PATCH. Alternatively create a new one
  and approve it: `$tH`. Register 2 teams with `Register-Entry`.
  - `'host club sees entry list with IDs'`: `$club` calls `entry_list($tH)`. Expect 2
    teams, with `id_no` present.
  - `'other club cannot see entry list'`: `$club3`. Expect a code of 400 or more.
  - `'host locked from date change with entries'`: `$club` calls `update_my_tournament`
    with a new `starts_on`. Expect `has_entries`.
  - `'capacity below entries refused'`: capacity 1. Expect `capacity_below_entries`.
  - `'host cancels an entry'`: `$club` calls `cancel_entry` on one entry. Expect `ok`.
  - `'date unlocks after last entry cancelled'`: cancel the second entry, then change
    `starts_on`. Expect `ok` and `approval = 'pending'`.

    Re-approve with `$bnd`, then register a team again.
  - `'host saves draft results'`: `$club` calls `save_results($tH, rows, $null)`. Expect
    `ok` and `published = false`.
  - `'officers notified results ready'`: `$bnd` notifications contain "sedia untuk
    diterbitkan".
  - `'host cannot publish results'`: `save_results(..., $true)` as `$club`. Expect
    `not_authorized`.
  - `'host reads its draft results'`: `$club` GETs `tournament_results?tournament_id=eq.$tH`.
    Expect 3 rows or more.
  - `'expired host keeps rights'`: create and approve a tournament hosted by K904 (`$bnd`
    inserts it through REST with `host_club_id` set). Then `$club4` calls `entry_list`.
    Expect 200.
  - `'terminating club rejects its pending requests'`: `$club3` submits, then `$ajk`
    terminates K903. Expect the request `approval = 'rejected'` with the note "Kelab
    ditamatkan".
  - `'terminated host loses entry list'`: a K903 tournament approved before termination,
    then `$club3` calls `entry_list`. Expect a code of 400 or more. Then reinstate K903.
  - `'club hosting tournaments cannot be deleted'`: `$bnd` DELETEs club K903. Expect a
    code of 400 or more, and the row stays.
- [ ] **Step 2:** Run the suite. Expected: FAIL. `entry_list` refuses clubs, and
  `terminate_club` leaves the request pending.
- [ ] **Step 3:** Write the migration. Redefine each function from its latest definition:
  - `entry_list` and `cancel_entry` from `20261209000003`;
  - `save_results` from `20261208000006`;
  - `terminate_club` from `20261209000001`.
- [ ] **Step 4:** Run the suite. Expected: all checks pass.
- [ ] **Step 5:** Commit with the message "Host clubs run their tournaments; lapse rules".

### Task 4b: Club logos and public club names (owner request)

**Files:**
- Create: `supabase/migrations/20261210000004_club_logos.sql`
- Modify: `tool/e2e_supabase.ps1`

**Interfaces:**
- Produces `clubs.logo_url text`, column update granted to `authenticated` (the
  "officers edit clubs" policy limits it to `members.edit`).
- `my_club()` adds the key `logo_url`.
- `public_clubs() returns table (club_id uuid, club_no text, name text, logo_url text)`,
  security definer, granted to `anon` and `authenticated`. Clubs with
  `status <> 'terminated'`, ordered by name.
- Storage: insert, update and delete on `gallery` objects under `club-logos/` for
  `has_perm('members.edit')`.

- [ ] **Step 1: Write the failing tests.**
  - `'officer sets club logo'`: upload a PNG to `gallery/club-logos/<K901 id>/logo.png` as
    `$bnd`, then PATCH `clubs?club_no=eq.BBSA-K901` with `logo_url`. Expect 2xx and the
    value read back.
  - `'club cannot upload a logo'`: the same upload as `$club3` to its own id. Expect >= 400.
  - `'my_club returns logo'`: `my_club` as `$club`. Expect the URL.
  - `'public_clubs lists active clubs without contacts'`: as anon. Expect K901 with the
    logo, no K902, and no `contact1_phone` property.
- [ ] **Step 2:** Run the suite. Expected: the 4 checks FAIL.
- [ ] **Step 3:** Write the migration.
- [ ] **Step 4:** Run the suite. Expected: all checks pass.
- [ ] **Step 5:** Commit with the message "Club logos and public club names".

### Task 5: Contract and docs

**Files:**
- Modify: `supabase/CLUBS_API.md`, adding a new §9 "Club-hosted tournaments (v0.5)".
- Modify: `AGENTS.md`, adding one line under "Current system".

- [ ] **Step 1:** In §9, list every RPC from Tasks 2 to 4: signature, who may call it,
  return value, and codes, each with BM text. Also cover:
  - the visibility rule;
  - the `cancelled` status and the `takwim.host_name` and `note` columns;
  - the flyer upload path `gallery/club-posters/<uid>/`;
  - the notification titles;
  - the locking rule from `has_entries`.
- [ ] **Step 2:** Run the suite once more. Expected: all checks pass. Commit with the
  message "Contract: club-hosted tournaments (CLUBS_API §9)".

### Task 6: App v0.5.0 (Codex brief, review, commit)

**Files:** the scratchpad file `codex_followup10.md`; the app files in `BBSA-Frontend` are
changed by Codex.

- [ ] **Step 1:** Fast-forward `BBSA-Frontend` to `claude/roles-fees`.
- [ ] **Step 2:** Write the brief from spec §App and contract §9.
  - **Club, "Anjur Kejohanan":**
    - the "my tournaments" list with state chips;
    - the form, with the filled fields of v0.4.1, a flyer upload to
      `club-posters/<uid>/`, and a date picker that shows `booked_dates`;
    - an approved tournament opens the entries and results screens, without Terbit
      (publish) or Selesai (completed).
  - **Officer, "Kelulusan Kejohanan":** the queue with a badge; Lulus, Tolak (with a
    reason) and Sunting; a "Batalkan kejohanan" button (with a reason) in the editor.
  - **Public:**
    - "Anjuran: <host_name>" on cards, the detail screen and Takwim;
    - a Dibatalkan chip and the note;
    - cancelled tournaments listed in Takwim.
  - **Stale Home (owner report, 2026-12-08):** Home loads tournaments once and kept
    showing a tournament deleted by an officer. Home (and the Kejohanan list) must reload
    on pull-to-refresh, when the user returns to it, and when the app resumes.
  - **Club logos (Task 4b):** the logo on the club card (`my_club().logo_url`), beside
    "Anjuran: <club>" (map `host_club_id` through `public_clubs()`), and in the officers'
    club list. A club picks, uploads (`gallery/club-logos/<its club id>/`) and removes its
    own logo from its club card (`set_my_club_logo`). Officers can do the same in the club
    editor.
  - Set `pubspec` to `0.5.0+11`.
  - Tests: code-to-BM mapping for every new code; layouts at 343×740 and 360×690 with a
    24 dp inset; repository parsing of `tournament_queue`, `booked_dates` and `takwim`
    `host_name`.
- [ ] **Step 3:** Run Codex with the one-line prompt. Review the diff. Run analyze and the
  tests yourself. Commit with the message "v0.5.0: club-hosted tournaments", then
  fast-forward `main`.

### Task 7: Go live (each step needs the owner's yes)

- [ ] **Step 1:** Push `main`. Then run `supabase db push --remote --yes`, which applies the
  4 migrations. No function changes are expected; if a task changed one, deploy it with
  `--remote --yes`.
- [ ] **Step 2:** Run read-only live checks: the `approval` column exists, every row is
  `approved`, and anon `takwim` works.
- [ ] **Step 3:** Build, sign and verify the APK as v0.5.0. Release it with `release.ps1`
  and notes covering v0.4.1 and v0.5.0.
