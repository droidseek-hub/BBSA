# Club-hosted tournaments: design

Date: 2026-12-08. Status: draft for the owner's approval.
Builds on: `2026-12-08-customer-requirements-design.md` (v0.4) and `bbsa_connect/supabase/CLUBS_API.md`.

## Revision, 2026-12-08: approval is by official letter (customer SOP)

The customer says the constitution (perlembagaan) sets the SOP: a club informs BBSA of
the tournament it wants to hold, and asks for approval **by official letter**. The owner
chose: **the letter first, then an officer enters the tournament in the app.** This
revision **replaces** every in-app request and approval step below.

**Removed:**
- the club RPCs `submit_tournament`, `update_my_tournament`, `withdraw_my_tournament` and
  `booked_dates`, and the club flyer folder `club-posters/`;
- the `approval`, `reviewed_by`, `reviewed_at` and `submitted_at` columns;
- the officer RPCs `approve_tournament`, `reject_tournament` and `tournament_queue`, and
  the "Kelulusan Kejohanan" screen;
- the rejection of pending requests on Tamatkan. There are no pending requests any more.

**Kept:**
- `host_club_id`. The officer picks the host club when creating the tournament. Null
  means BBSA.
- "Anjuran: <club>", with the club's logo, through `public_clubs()` and `takwim.host_name`.
- The `cancelled` status, set with `cancel_tournament(p_id, p_reason)`. The reason is
  kept in a new column, `cancel_reason`, and shown as **Dibatalkan**.
- **Host rights (owner confirmed):** while the club is `aktif` or `tamat`, the host club
  can see the entry list with IDs, cancel entries and save draft results. Only officers
  publish results.
- Notices to the host when an officer changes, cancels or deletes its tournament,
  cancels one of its entries, or publishes its results.
- The officers are notified when the host saves results.
- Club logos (`clubs.logo_url`, `set_my_club_logo`, `public_clubs()`).

Clubs never write `tournaments`. Every tournament is public as soon as an officer saves
it, as in v0.4. Sections below that describe requests, approval, booked dates or club
flyers are history.

## Intent

BBSA's affiliated clubs (Kelab gabungan) organise tournaments under BBSA, as well as
BBSA itself. Today only the 4 officers can create a tournament, so a club has to ask an
officer to type it in.

The owner wants this:

1. A club picks a date to host a tournament, posts its **flyer** and chooses the
   **category**.
2. A BBSA officer **approves** it.
3. The tournament then appears on **Takwim** and in the tournament list. The public
   registers teams directly, with no login, through the v0.4 registration.

**What success looks like:**
- A club can go from idea to open registration without retyping anything.
- Officers keep control of what the public sees under BBSA's name.
- Two clubs do not book the same date without knowing.

## Decisions made with the owner

| Topic | Decision |
|---|---|
| Who can host | A Kelab gabungan (its club login) or BBSA (officers). |
| Approval | A club's tournament waits for a BBSA officer's approval before the public sees it or can register. |
| Clashes | Officers decide. They can edit or move any tournament, before or after approval. |
| Running the tournament | **Both** the host club and the officers can see the entry list (with player IDs), cancel entries and enter results. |
| Results | The host club enters them. **Only officers publish** results to Takwim. |
| Approach | **A**: one `tournaments` table with a host club and an approval state, and the database enforces who sees what. Option B, a separate requests table copied on approval, was rejected: every field and the flyer would exist twice, and editing after approval would need a second path. |

## Goals

- A club creates a tournament request with the same fields officers use:
  - title, start and end dates, venue and short venue;
  - category, which sets the team size and the women-only rule;
  - flyer (poster), capacity, registration closing time and description.
- The club sees which dates are already taken (approved or pending) before it picks one.
- The 4 officers are notified of each request. They approve it or reject it with a reason,
  and can edit it first. The club is notified of the decision.
- An approved club tournament works exactly like a BBSA tournament:
  - it appears on Home, in Kejohanan and on Takwim;
  - registration, `public_entries`, retention and the gallery link are unchanged.
- The public sees the host: "Anjuran: <club name>", or "Anjuran: BBSA".
- For its own tournament, the host club can:
  - see the entry list with IDs;
  - cancel entries;
  - save draft results.
  Officers are notified when results are ready to publish.

## Non-goals

- No online request form for organisers who are not affiliated clubs. They go through BBSA
  in person, and officers create the tournament.
- No entry fees and no payments for tournaments.
- Clubs never publish results, never mark a tournament completed, and never delete an
  approved tournament.
- No calendar sync and no push notifications. Notifications stay in-app.

## Anti-goals (failure even if it "works")

- **A pending or rejected tournament reaching the public:**
  - through the tournament list, Home, Takwim, `public_entries`;
  - or through registering for it by ID.
- **A club reading or changing another club's tournament,** its entries (with IC numbers)
  or its results.
- **A club changing the date or category of an approved tournament** without it going back
  for approval.

## Constraints

- The backend is Claude's (`bbsa_connect/supabase/`). The app is Codex's. The contract goes
  in `CLUBS_API.md` as a new section.
- The v0.4.1 app must keep working against the new backend:
  - every existing tournament becomes `approved`;
  - every change is additive for officers and the public.
- The repo is public: no secrets, no owner bank details.
- Live deploys and releases need the owner's yes each time.
- BM first, EN second. The layout rules of v0.4.1 apply: filled fields, aligned edges, no
  overflow at 343×740.

## Design

### Data

New columns on `tournaments`:

| Column | Type | Meaning |
|---|---|---|
| `host_club_id` | uuid, references `clubs`, `on delete set null` | The hosting club. Null means BBSA. |
| `approval` | text, `pending` / `approved` / `rejected`, not null | Existing rows and officer-created rows are `approved`. |
| `review_note` | text | The rejection reason, or an officer's note to the club. |
| `reviewed_by`, `reviewed_at` | member uuid, timestamptz | The last approval decision. |
| `submitted_at` | timestamptz | When the club last sent it for approval. |

### Who sees what (enforced in the database)

- **`tournaments` select:**
  - `approval = 'approved'`;
  - or the caller has `tournaments.manage`;
  - or `host_club_id = my_club_id()`.

  The existing public read-all policy is replaced. Because of this, every REST read in the
  app (Home, Kejohanan, detail) hides pending and rejected rows with no app change.
- **Security-definer functions** bypass these rules, so each one must filter explicitly:
  - `takwim`, `public_entries` and `register_entry` treat a tournament that is not
    approved as missing;
  - `register_entry` returns `not_found`, which reveals nothing.
- **`tournament_results`** select also allows the host club to read its own tournament's
  draft results.

### Club actions (RPCs; clubs never write `tournaments` through REST)

**`submit_tournament(p_fields jsonb)`**
- Only for a club in state `aktif`. A club whose fee has expired (`tamat`) or that was
  terminated (`ditamatkan`) is refused, which also nudges it to pay. *(Owner confirmed.)*
- It validates the same rules as the officer form:
  - the dates are in order and not in the past;
  - the category is one of the 7;
  - the capacity is positive or null;
  - the closing time is before the start.
- It creates a row with `approval = 'pending'`, `host_club_id = my club` and
  `status = 'upcoming'`.
- It notifies the officers.
- At most **3 pending requests per club**, to stop spam. *(Owner confirmed.)*

**`update_my_tournament(p_id, p_fields jsonb)`**
- Only for the host club's own tournament, while it is `pending`, `rejected` or `approved`
  and `upcoming`.
- **Before any team registers:** if the dates or category change on an approved tournament,
  it goes back to `pending` and officers are notified.
- **Once any confirmed team exists:** the dates and category are locked for the club. The
  call returns `has_entries` ("Hubungi BBSA untuk menukar tarikh atau kategori"), and only
  officers can change them. *(Owner decided.)*
- The capacity can change at any time while it stays at or above the current number of
  teams. It never needs re-approval.
- A flyer, description, venue text or closing-time change keeps it approved.
- Editing a rejected request sends it back for approval.

**`withdraw_my_tournament(p_id)`**
- Deletes the club's own tournament while it is `pending` or `rejected`.
- An approved tournament can only be cancelled by officers, because teams may already be
  registered.

**`booked_dates(p_from date, p_to date)`**
- For clubs and officers.
- Returns approved and pending tournaments in the range: dates, title, host name and
  approval.
- The app greys these dates out in the picker and lists them under it.
- It does not block a clash. Officers decide.

### Officer actions

- **`approve_tournament(p_id, p_note?)`** and **`reject_tournament(p_id, p_reason)`**
  (reason required). Both need `tournaments.manage` and notify the host club.
- Officers keep editing any tournament through REST, as today.
- An officer can set `host_club_id` when creating a tournament on a club's behalf.
- Officer-created tournaments are `approved` at once. A trigger sets this when the inserter
  is an officer.
- **`tournament_queue()`:** the pending list for the officers' approval screen, oldest
  first, with the host club's name.

### Cancelling an approved tournament *(Owner decided)*

- **A new status, `cancelled`,** is added alongside `upcoming` and `completed`. Officers set
  it with **`cancel_tournament(p_id, p_reason)`**, where the reason is required.
- A cancelled tournament stays on Takwim and in the tournament list, marked **Dibatalkan**
  with the reason. `register_entry` returns `closed`, and the host club is notified.
- Officers can still delete it later.
- `takwim` returns the status. The v0.4.1 app filters on `upcoming` or `completed`, so it
  simply does not list cancelled tournaments; v0.5.0 shows them.
- Retention treats a cancelled tournament like one that has ended: IDs are cleared 30 days
  after `ends_on`.

### Running a club tournament

- **`entry_list`** and **`cancel_entry`** allow `tournaments.manage` **or** the host club.
- **`save_results`** gets a host-club path, because clubs do not hold `results.enter`. It
  allows the host club to save results for its own tournament, but only as a draft:
  - `p_publish` must be null;
  - results that are already published cannot be changed (the existing guard).
- After a club saves results, officers get "Keputusan <title> sedia untuk diterbitkan"
  (ready to publish).
- Publishing and marking the tournament completed stay with officers.

### When the host club lapses *(Claude's call)*

- **Host rights:** the entry list, cancelling entries, saving results and editing need the
  club to be `aktif` **or** `tamat`.
  - A club whose fee has just expired can still run a tournament that is already approved.
  - It cannot submit new requests, because submitting needs `aktif`.
- **On termination:** a `ditamatkan` club loses all host rights at once. Its pending
  requests are rejected automatically, with the note "Kelab ditamatkan". Its approved
  tournaments stay, and officers run them.
- **Deleting a club:** `host_club_id` is `on delete restrict`, so a club that hosts
  tournaments cannot be deleted. Use Tamatkan. This matches the payments rule, so a pending
  request never quietly turns into a BBSA tournament.

### Flyers

- Clubs upload the flyer to the public `gallery` bucket, under `club-posters/<auth uid>/`.
- A new storage policy allows insert, update and delete there for `is_club()`, in the
  club's own folder only.
- A pending flyer has an unlisted, random URL. Nothing in the app or the API lists it
  until approval. This is accepted as "not reaching the public". *(Claude's call)*
- `withdraw_my_tournament`, and deleting a tournament, remove its flyer file.

### Notifications (in-app, existing tables)

| Event | Who is notified |
|---|---|
| A club submits a request, or a change sends it back for approval | The 4 officers |
| An officer approves or rejects it | The host club, with the reason or note |
| A club saves results | The 4 officers |
| An officer edits the dates, venue, category or capacity of a club's tournament, publishes its results, cancels one of its entries or deletes it | The host club. A trigger on `tournaments` fires only when the editor is an officer, not the club's own RPC. *(Claude's call)* |

### App (Codex)

- **Club:** an "Anjur Kejohanan" entry on Home or in the drawer, for clubs only.
  - *My tournaments:* a list with state chips: Menunggu kelulusan, Diluluskan, Ditolak
    (with the reason).
  - *The form:* the same fields and look as the officer editor, plus a flyer picker and a
    date picker that shows booked dates.
  - *For an approved tournament:* the entry list, cancel, and results entry, reusing the
    officer screens with the club's limits (no publish, no completed).
- **Officer:** "Kelulusan Kejohanan" under Pentadbiran, with a count badge.
  - Each request shows its details and flyer.
  - Actions: **Lulus**, **Tolak** (with a reason), and **Sunting** (opens the existing
    editor).
  - A "Keputusan menunggu terbitan" list, or a marker on the tournament list.
- **Public:** "Anjuran: …" on the tournament card, the detail screen and Takwim. Nothing
  else changes.

## Club logos and public host names (owner request, 2026-12-08)

The owner asked for club logos in v0.5. Nothing about real clubs goes into the public
repo.

- `clubs.logo_url text`: the full public URL of the logo in the `gallery` bucket, under
  `club-logos/<club id>/`. Officers (`members.edit`) upload, replace and remove it, and
  set the column through REST.
- **Update, owner 2026-12-08:** the 4 logos sent are discarded. Each club will register
  itself in the app later (a separate feature after v0.5) and manages its own logo.
  - `set_my_club_logo(p_url)` lets a club set or remove it, in
    `club-logos/<its club id>/` only.
  - Officers can still change any club's logo.
- `my_club()` also returns `logo_url`, for the club card.
- **`public_clubs()`**, for anyone, no login: `club_id, club_no, name, logo_url` of each
  club that is not terminated, by name. No phones and no contact names.
  - This also closes a gap: the public cannot read `clubs`, so a tournament card read
    through REST had no way to show "Anjuran: <club>". The app maps `host_club_id`
    through `public_clubs()`.
  - A terminated club's tournaments still show its name through `takwim.host_name`.
- The logo shows on the club card, beside "Anjuran: <club>", and in the officers' club
  list.

## Left to the builder

- Exact BM wording of the new notifications and codes, following the style of
  `CLUBS_API.md`.
- Whether `booked_dates` returns one row per tournament or one per day.
- Test fixtures.

## Delivery

- **Backend:**
  - one migration;
  - extended contract (`CLUBS_API.md` §9);
  - e2e tests, including every anti-goal above as a test.
- **App:** a Codex brief. Released as **v0.5.0**, together with the unreleased v0.4.1
  layout fixes.
- **Deploy:** the backend can go live before the app, because it is additive. The new
  screens arrive with v0.5.0.
