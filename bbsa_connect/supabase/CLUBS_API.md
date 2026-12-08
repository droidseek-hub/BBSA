# BBSA clubs, public tournaments, Takwim and gallery API (backend contract v0.4)

This is the contract for the Flutter app from **v0.4.0**. It replaces the parts of
`ROLES_FEES_API.md` and `REGISTRATION_API.md` that it names.

- Backend: migrations `20261209000000` to `20261209000004`, plus the functions
  `members-admin`, `login` and `retention`.
- Owner and customer decisions: `AGENTS.md`.
- Design: `docs/superpowers/specs/2026-12-08-customer-requirements-design.md`.

Errors work as before:

- RPCs return HTTP 200 with `{ok:false, code}`.
- An RPC marked "raises `42501`" fails with a `PostgrestException` code `42501`. Treat it
  as `not_authorized`.
- Every code below has its Bahasa Melayu text. Put both the BM and the EN text in
  `l10n.dart`.

---

## 0. Who uses the app

| Who | Login | Can do |
|---|---|---|
| **Public** | none | See tournaments, register a team, see Takwim, see and download the gallery, read announcements and the AJK page. |
| **Club** (Kelab gabungan) | one login per club | The above, plus: the club card with QR, fee status, paying the fee (receipt), payment history, notifications. |
| **Officer** (Pengerusi, Timbalan Pengerusi, Setiausaha, Bendahari) | person login | Everything: all permissions. |
| **Admin** (system) | person login | Everything. |

The roles `member`, `official` and `committee` are legacy. An `official` keeps only
`card.scan`. Old person "members" have no permissions.

### 0.1 Login (`functions/v1/login`): no change to the call

`identifier` accepts any of these:

- an officer's member number (`BBSA-0001`) or phone;
- a **club number** (`BBSA-K001`);
- the **club's first contact phone**.

The response is the same as before.

**Lupa kata laluan** (`functions/v1/reset-password`, `{identifier, phone_last4}`) works
for clubs too: give the club number or the first contact's phone, and the last 4 digits
of **either** contact's phone. The link goes to the club's login email.

### 0.2 `my_access()`: call it after login

```jsonc
// officer / admin
{"kind":"officer","role":"admin|committee|member","position":"bendahari"|null,"perms":[...]}
// club
{"kind":"club","club_no":"BBSA-K001","role":null,"position":null,"perms":[]}
// person account without a position (legacy)
{"kind":"member","role":"member","position":null,"perms":[]}
```

`acting_as` and `acting_until` are gone.

- Build the officer menus from `perms`, as before.
- When `kind == 'club'`, show the club screens (section 2).

---

## 1. Officers: 4 positions, full access

- **Positions:** `pengerusi`, `timbalan_pengerusi`, `setiausaha`, `bendahari`.
  - Each position has one holder, and each holder has **every** permission.
  - The AJK, Penolong, Pemeriksa and acting positions are removed.
- `assign_position(p_member_no, p_position)` (needs `positions.assign`) hands an office
  over.
  - Passing `null` removes the position.
  - Taking a held office moves it, and the response has `replaced_member_no`.
  - Codes:
    - `not_authorized`
    - `bad_position`
    - `member_not_found`
- `set_acting` no longer exists.
- **members-admin `create`:** `position` must be one of the 4. Otherwise it returns 400
  `bad_position`. A held position returns 409 `position_taken` with `holder`.
- **AJK BBSA page:** the `association_committee` view lists only the 4 positions, in
  order.

| Code | BM |
|---|---|
| `bad_position` | Jawatan tidak sah. |
| `position_taken` | Jawatan ini sudah dipegang oleh {holder}. |

---

## 2. Clubs

### 2.1 Club account: `my_club()`

```jsonc
{"club_no":"BBSA-K001","name":"Kelab ...","contact1_name":"...","contact1_phone":"0123456789",
 "contact2_name":"..."|null,"contact2_phone":"..."|null,"joined_on":"2026-12-08",
 "expires_on":"2026-12-31"|null,"state":"aktif|tamat|tidak_aktif|ditamatkan",
 "terminate_reason":"..."|null}
```

- **Club card:** show the name, `club_no`, both contacts, the state and the expiry, with
  a QR code of `club_no`.
- **States:**

  | State | BM | Colour |
  |---|---|---|
  | `aktif` | Aktif | green |
  | `tamat` | Tamat | red |
  | `tidak_aktif` | Tidak aktif (belum bayar) | grey |
  | `ditamatkan` | Ditamatkan oleh BBSA | red; also show `terminate_reason` |

- A club can read its own row with `from('clubs')`. It cannot change it.

### 2.2 Club pays the fee (RM60 a year, valid to 31 December)

The flow is the same as in v0.3.2. Only the payer has changed.

1. Read the amount from `fee_settings.annual_fee`. It is `60.00`.
2. Read `payment_info` (the bank details and the QR). Clubs can read both the table and
   the `payment_qr` bucket.
3. Upload the receipt to `receipts/<auth uid>/<file>`, as a PDF or an image, up to 5 MB.
4. Call `submit_fee_payment(p_receipt_path, p_note)`. It returns
   `{ok, payment_id, amount, status:'pending'}`.

| Code | BM |
|---|---|
| `not_club` | Hanya akaun kelab boleh membayar yuran. |
| `club_terminated` | Keahlian kelab telah ditamatkan. Sila hubungi BBSA. |
| `receipt_required` | Sila muat naik resit bayaran. |
| `already_pending` | Bayaran sebelum ini masih menunggu pengesahan. |

- **Payment history:** use `from('payments').select(...)`. A club sees only its own
  payments.
- **Notifications:**
  - The club gets these titles:
    - "Yuran diluluskan"
    - "Bayaran yuran tidak diluluskan"
    - "Bayaran yuran dibatalkan"
    - "Yuran diterima"
    - "Keahlian kelab ditamatkan"
    - "Keahlian kelab diaktifkan semula"
  - A row with `club_id` is for that club only.
  - A row with both `member_id` and `club_id` null is for everyone.
- **Mark notifications as read:** call `mark_notifications_read(p_ids uuid[])`. It returns
  the count marked. It works for clubs and for people. Use it instead of writing to
  `notification_reads` directly, whose primary key has changed.

### 2.3 Officers: clubs screen ("Kelab")

| Call | Needs | Returns, codes |
|---|---|---|
| `list_clubs(p_query text default null)` | `members.view` | A table: `club_no, name, contact1_name, contact1_phone, contact2_name, contact2_phone, joined_on, expires_on, state, terminate_reason`. Raises `42501` without the permission. |
| members-admin `{action:"create_club", name, contact1_name, contact1_phone, contact2_name?, contact2_phone?, email, password}` | `members.create` | `{ok, club_no, name}`. Errors: 400 `invalid_input`, 400 `weak_password` (fewer than 8 characters), 409 `phone_taken`, 409 `email_taken`, 403. |
| `terminate_club(p_club_no, p_reason)` | `members.edit` | `{ok, club_no, state:'ditamatkan'}`. Codes: `not_authorized`, `reason_required`, `club_not_found`. It notifies the club. |
| `reinstate_club(p_club_no)` | `members.edit` | `{ok, club_no, state}`. It notifies the club. |
| `verify_club(p_club_no)`, for the QR scan | `card.scan` | A table: `club_no, name, contact1_name, contact2_name, state, expires_on`. Raises `42501` without the permission. |

Clubs apply **in person**. The officer creates the club **after** approving the paper
form, and gives the club its login in person. The club signs in with its club number or
the first contact's phone, and that password.

Officers can delete a club row (REST `DELETE /rest/v1/clubs`, needs `members.delete`)
only if it has **no payments**: a club with payment history is kept, and the delete
fails with HTTP 409 (foreign key). Use **Tamatkan** for those.

Officers can edit **only** a club's `name`, `contact1_name`, `contact1_phone`,
`contact2_name` and `contact2_phone` directly (REST `PATCH`, needs `members.edit`). Any
other column returns HTTP 401/403: use `terminate_club`, `reinstate_club` and the payment
calls instead.

A club's login phone (`contact1_phone`) and a member's phone are never the same.
`create_club`, members-admin `create` and `update_member` return `phone_taken`, and a
direct `PATCH` fails with HTTP 409. Club and member numbers are matched case-insensitively
at login, with no wildcards.

| Code | BM |
|---|---|
| `phone_taken` | Nombor telefon ini sudah digunakan. |
| `email_taken` | E-mel ini sudah digunakan. |
| `reason_required` | Sila nyatakan sebab. |
| `club_not_found` | Kelab tidak dijumpai. |

### 2.4 Treasury: changes from v0.3

- `record_payment(p_club_no, p_method, p_receipt_path?, p_note?)`.
  - **The first parameter is renamed** from `p_member_no`.
  - It returns `club_no` in place of `member_no`.
  - Its unknown-payer code is `club_not_found`.
  - A terminated club returns `club_terminated`. Reinstate the club first.
- `payment_queue(p_status)` returns `club_no` and `club_name` in place of `member_no` and
  `full_name`. Older person payments show their member number and name in the same two
  columns.
- `review_payment`: approving a payment of a terminated club returns `club_terminated`.
  Rejecting still works. `void_payment`: no change.

---

## 3. Applications are walk-in only

- `submit_application` and `application_status` are closed. Remove the "Mohon
  keahlian" screen.
- members-admin `approve_application` and `reject_application` return 410
  `applications_closed`.
- Remove the Permohonan Ahli screen.

---

## 4. Tournaments (public, no login)

### 4.1 Categories

Use `tournaments.category`, one of the values below. The officer's tournament form needs
a category dropdown. `team_size`, `format` and `gender` are filled in automatically from
the category.

| Value | BM label | Players | Rule |
|---|---|---|---|
| `beregu` | Beregu | 2 | – |
| `triple` | Triple | 3 | – |
| `triple_mix` | Triple Campuran | 3 | 2 lelaki + 1 wanita, atau 2 wanita + 1 lelaki |
| `veteran` | Veteran | 2 | kedua-dua 45 tahun ke atas |
| `triple_veteran` | Triple Veteran | 3 | semua 45 tahun ke atas |
| `veteran_mix` | Veteran Campuran | 3 | seorang 45 tahun ke atas, dua lagi bawah 45 |
| `wanita` | Wanita | 2 | kedua-dua wanita |

**Age:** "45 tahun ke atas" means the tournament year minus the birth year is at least 45.
Show the rule under the registration form.

### 4.2 Register a team: `register_entry`

```dart
await _sb.rpc('register_entry', params: {
  'p_tournament_id': id,
  'p_team_name': 'Pasukan A',
  'p_contact_phone': '012-345 6789',
  'p_players': [
    {'full_name': 'Ali', 'id_type': 'mykad', 'id_no': '900101-13-5671'},
    {'full_name': 'Nur', 'id_type': 'other', 'id_no': 'A1234567',
     'country': 'Brunei', 'gender': 'W', 'birth_year': 1990},
  ],
});  // -> {ok:true, entry_id} | {ok:false, code, index?, rule?, team_size?}
```

- **Who can call it:** anyone. With no login, the app uses the anon key. When a club is
  signed in, the entry is linked to that club.
- **The form:**
  - A team name, a contact phone, and N player blocks, where N is the category's size.
  - Each player block has a toggle: **MyKad** / **Pasport / ID lain**.
  - **MyKad:** the name and the IC number, with dashes allowed. Gender and age are read
    from the IC.
  - **Pasport / ID lain:** the name, the ID number, the country (with a dropdown of
    common choices: Brunei, Thailand, Indonesia, Lain-lain), the gender (L/W), and the
    birth year. Malaysians must use MyKad: a 12-digit IC or the country Malaysia is
    refused with `use_mykad`.
  - Foreign IDs are stored with letters and digits only, in capitals
    (`a 987-6543` is stored as `A9876543`), so punctuation never hides a duplicate.
- **`index`** is the 0-based player number. Highlight that player block.

| Code | BM |
|---|---|
| `not_found` | Kejohanan tidak dijumpai. |
| `no_category` | Kejohanan ini belum dibuka untuk pendaftaran. |
| `closed` | Pendaftaran ditutup. |
| `team_name_required` | Sila isi nama pasukan. |
| `phone_required` | Sila isi nombor telefon yang sah. |
| `team_size` | Kategori ini memerlukan {team_size} pemain. |
| `name_required` | Sila isi nama pemain {index+1}. |
| `bad_id` | No. IC / ID pemain {index+1} tidak sah. |
| `country_required` | Sila pilih negara pemain {index+1}. |
| `use_mykad` | Pemain {index+1} warganegara Malaysia: sila guna MyKad. |
| `bad_birth_year` | Tahun lahir pemain {index+1} tidak sah. |
| `bad_gender` | Sila pilih jantina pemain {index+1}. |
| `duplicate_player` | Pemain {index+1} sudah didaftarkan dalam kejohanan ini. |
| `category_rule` + `rule=veteran_age` | Semua pemain mesti berumur 45 tahun ke atas pada tahun kejohanan. |
| `category_rule` + `rule=veteran_mix` | Mesti seorang pemain 45 tahun ke atas dan dua pemain bawah 45 tahun. |
| `category_rule` + `rule=mix_gender` | Pasukan mesti 2 lelaki + 1 wanita atau 2 wanita + 1 lelaki. |
| `category_rule` + `rule=wanita_only` | Kategori ini untuk pemain wanita sahaja. |
| `full` | Kejohanan penuh. |

### 4.3 The public entry list: `public_entries(p_tournament_id)`

It returns `entry_id, team_name, players text[]`: confirmed teams, with **names only**.

### 4.4 Officers: entries and results

- `entry_list(p_tournament_id)` (needs `tournaments.manage`; raises `42501` otherwise)
  returns:
  - `entry_id, team_name, contact_phone, status, created_at, club_no, check_on_site`;
  - `players`, a JSON list of `{full_name, id_type, id_no, country, birth_year, gender,
    check_on_site}`.
- A player with `check_on_site = true` gave a non-MyKad ID. Show **"Semak di tapak"** for
  that player.
- `id_no` becomes null 30 days after the tournament.
- `cancel_entry(p_entry_id)`. Codes: `not_authorized`, `not_found`. A cancelled team's
  players may register again.
- **Results:** use `save_results`, as before. The `entry_label` is the team name.
  `member_nos` is optional now: public players have no member numbers.
- `register_for_tournament` (member registration) is **revoked**. Remove its UI.

### 4.5 Takwim: `takwim(p_year int default null)` (public)

It returns rows of `tournament_id, title, category, starts_on, ends_on, venue_short,
status, winners`.

- `winners` is `[{position, entry_label}]` (places 1 to 3) once results are published.
  Otherwise it is null.
- The Takwim screen has two parts:
  - **Akan datang:** booked dates of upcoming tournaments;
  - **Selesai:** finished tournaments, with the winners.

---

## 5. Gallery: public, deleted after 1 year

- `gallery_albums` and `gallery_photos` can be read by anyone.
- The `albums` bucket is **public**. Photo URL:
  `<SUPABASE_URL>/storage/v1/object/public/albums/<path>`.
  - Download one photo or many, without a login.
  - Signed URLs still work, but are not needed.
- `gallery_albums.tournament_id` is optional and links an album to a tournament. Group
  the gallery by finished tournament, and add a tournament picker to the album form.
- Albums, with all their photos, are deleted automatically **1 year after `event_date`**.
  Show this line in the album form: "Album akan dipadam secara automatik setahun selepas
  tarikh acara."

---

## 6. Rankings removed

Remove the Ranking screen and its menu entries. The backend views stay unused.

---

## 7. Retention job (operations)

The Edge Function `retention` does the following when called with the header
`x-cron-secret: <CRON_SECRET>`:

- it deletes expired albums, both the files and the rows;
- it clears `entry_players.id_no` 30 days after the tournament (this runs first, so an
  album problem never delays it);
- it returns `{ok, albums_deleted, files_deleted, ids_cleared, failed_albums}`. `ok` is
  false when any album could not be removed; those albums are listed in `failed_albums`
  and retried on the next run.

Without the secret, it returns 403.

**Set it up live.** Each step needs the owner's approval. Never print the secret.

1. Create a long random value and set it as the secret:
   `supabase secrets set CRON_SECRET=<value>`.
2. Deploy the function: `supabase functions deploy retention --no-verify-jwt`. The secret
   protects the function.
3. Store the same value in Vault, and schedule the job in the SQL editor:

```sql
select vault.create_secret('<value>', 'bbsa_cron_secret');
create extension if not exists pg_cron;
create extension if not exists pg_net;
select cron.schedule('bbsa-retention', '0 19 * * *', $$   -- 03:00 Malaysia time
  select net.http_post(
    url := 'https://<project-ref>.supabase.co/functions/v1/retention',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets
                        where name = 'bbsa_cron_secret')),
    body := '{}'::jsonb);
$$);
```

---

## 8. Breaking changes for v0.3 apps

v0.4.0 must ship **together with** the backend. On v0.3.x these break:

- fee payment by person accounts (`not_club`);
- `record_payment` (the parameter name);
- `payment_queue` (the column names);
- member tournament registration (revoked);
- `set_acting`;
- the application form;
- the ranking-dependent screens;
- writes to `notification_reads`.

The gallery, announcements and login keep working.

---
## 9. Club-hosted tournaments (v0.5)

Migrations `20261210000000` to `20261210000004`. Design:
`docs/superpowers/specs/2026-12-08-club-hosted-tournaments-design.md`.

An affiliated club (Kelab gabungan) can ask to host a tournament. A BBSA officer approves
it, and only then does the public see it or register for it. Once approved, it works
like any BBSA tournament.

Every change is additive: the v0.4.1 app keeps working. Every existing tournament is
`approved`, and officers' new tournaments are `approved` by default.

### 9.1 New tournament columns and the visibility rule

| Column | Meaning |
|---|---|
| `host_club_id` | The hosting club, or null for BBSA. `on delete restrict`: a club that hosts tournaments cannot be deleted. Use Tamatkan instead. |
| `approval` | `pending`, `approved` or `rejected`. |
| `review_note` | The rejection reason, the officer's approval note, or the cancellation reason. |
| `reviewed_by`, `reviewed_at`, `submitted_at` | Who decided and when, and when the club last sent the request. |
| `status` | Gains `cancelled` (Dibatalkan), alongside `upcoming` and `completed`. |

- **REST reads of `tournaments`** return a row only if:
  - it is `approved`;
  - or the caller has `tournaments.manage`;
  - or the caller is the host club.

  Home, Kejohanan and the detail screen therefore hide pending and rejected rows with no
  app change.
- **`takwim`, `public_entries` and `register_entry`** treat a tournament that is not
  approved as missing. `register_entry` returns `not_found`, and returns `closed` for a
  cancelled tournament.
- **Clubs never write `tournaments` through REST.** They use only the RPCs below.

### 9.2 Club: request a tournament

```dart
await _sb.rpc('submit_tournament', params: {'p_fields': {
  'title': 'Jepak Terbuka 2027', 'starts_on': '2027-03-06', 'ends_on': '2027-03-07',
  'venue': 'Padang Petanque Jepak', 'venue_short': 'Jepak', 'category': 'triple',
  'capacity': 32, 'registration_closes': '2027-03-01T23:59:00+08:00',
  'description': '...', 'image_url': '<public url of the flyer>',
}});  // -> {ok:true, tournament_id, approval:'pending'} | {ok:false, code}
```

- **Who can call it:** a club in state `aktif` only.
- **Fields:**
  - Keys other than those above are ignored.
  - `venue_short` defaults to `venue`.
  - `capacity` and `registration_closes` are optional.
- **Flyer:**
  - Upload it first to bucket `gallery` at `club-posters/<auth uid>/<any name>`. A club
    may insert, update and delete only in its own folder.
  - Pass the file's public URL as `image_url`.
- **On success:** the officers are notified. A club may have **at most 3 pending
  requests**.

**`update_my_tournament(p_id, p_fields)`** -> `{ok, approval, old_image_path}`
- **Who can call it:** the host club, for its own tournament while it is `upcoming`.
- **Fields:** only the keys given change.
- **Back to `pending`, with officers notified,** when:
  - the request was `rejected`, and any edit resubmits it;
  - or it was `approved` and the dates or the category change.
- **Locked once teams register:** if any confirmed team exists, a change of dates or
  category returns `has_entries`. Only officers can make that change.
- **Always allowed:** changes to capacity, flyer, description, venue text and closing
  time keep the tournament approved.
- **`old_image_path`:** set when the flyer changed. Delete that file through the Storage
  API.

**`withdraw_my_tournament(p_id)`** -> `{ok, image_path}`
- Deletes the club's own `pending` or `rejected` request.
- Delete `image_path` from bucket `gallery` through the Storage API. The database cannot
  delete storage files.

**`booked_dates(p_from date, p_to date)`**
- **Who can call it:** clubs and officers. Anyone else gets `42501`.
- **Returns:** `tournament_id, title, starts_on, ends_on, host_name, approval`, for
  approved and pending tournaments that are not cancelled and overlap the range.
- **In the app:** grey these dates out in the date picker and list them under it. A clash
  is allowed: officers decide.

| Code | BM |
|---|---|
| `not_club` | Hanya akaun kelab boleh memohon menganjurkan kejohanan. |
| `club_not_active` | Kelab anda tidak aktif. Sila jelaskan yuran tahunan dahulu. |
| `too_many_pending` | Anda sudah ada 3 permohonan menunggu kelulusan. |
| `title_required` | Sila isi nama kejohanan. |
| `venue_required` | Sila isi tempat kejohanan. |
| `bad_dates` | Tarikh tidak sah. Tarikh mula tidak boleh lepas, dan tarikh tamat mesti selepas tarikh mula. |
| `bad_category` | Sila pilih kategori. |
| `bad_capacity` | Kuota mesti sekurang-kurangnya 1. |
| `bad_closing` | Pendaftaran mesti ditutup sebelum tarikh mula. |
| `bad_image` | Poster tidak sah. Sila muat naik semula. |
| `bad_fields` | Maklumat tidak sah. Sila semak borang. |
| `not_found` | Kejohanan tidak dijumpai. |
| `not_editable` | Kejohanan ini tidak boleh disunting lagi. |
| `has_entries` | Pasukan sudah mendaftar. Hubungi BBSA untuk menukar tarikh atau kategori. |
| `capacity_below_entries` | Kuota tidak boleh kurang daripada bilangan pasukan berdaftar. |
| `not_withdrawable` | Kejohanan yang diluluskan tidak boleh ditarik balik. Hubungi BBSA. |

### 9.3 Officers: approve, reject, cancel

All of these need `tournaments.manage`. A caller without it gets `not_authorized`
(`tournament_queue` raises `42501`).

| RPC | Returns | Codes |
|---|---|---|
| `tournament_queue()` | `tournament_id, title, starts_on, ends_on, venue, category, capacity, registration_closes, description, image_url, host_club_no, host_name, submitted_at`, pending only, oldest first | |
| `approve_tournament(p_id, p_note default null)` | `{ok, approval:'approved'}` | `not_found`, `not_pending` |
| `reject_tournament(p_id, p_reason)` | `{ok, approval:'rejected'}` | `not_found`, `not_pending`, `reason_required` |
| `cancel_tournament(p_id, p_reason)` | `{ok, status:'cancelled'}` | `not_found`, `reason_required`, `not_cancellable` (not approved, or not upcoming) |

- Officers keep editing and deleting any tournament through REST, and may set
  `host_club_id` when they create one for a club.
- A cancelled tournament stays in the lists with a **Dibatalkan** chip and the reason
  (`review_note`). Its player IDs are cleared 30 days after `ends_on`, as usual.

| Code | BM |
|---|---|
| `not_pending` | Permohonan ini sudah diputuskan. |
| `reason_required` | Sila nyatakan sebab. |
| `not_cancellable` | Kejohanan ini tidak boleh dibatalkan. |

### 9.4 Running a club tournament

- **`entry_list` and `cancel_entry`** also allow the host club while it is `aktif` or
  `tamat`.
  - For other clubs, `entry_list` raises `42501` and `cancel_entry` returns
    `not_authorized`.
- **`save_results(p_tournament_id, p_rows, null)`:** the host club may save **drafts**
  only.
  - Passing `p_publish`, or touching results that are already published, returns
    `not_authorized`.
  - Officers are notified, and they publish as before.
  - The host club can read its own draft results through REST `tournament_results`.
- **Lapse rules:**
  - A `tamat` club keeps its host rights but cannot submit new requests.
  - Terminating a club (Tamatkan) rejects its pending requests with the note
    "Kelab ditamatkan" and removes all its host rights. Its approved tournaments stay,
    and officers run them.

### 9.5 Takwim and public host names

- **`takwim`** gains `host_name` ("BBSA" or the club name) and `note` (the cancellation
  reason when `status = 'cancelled'`). It lists cancelled tournaments. Show them with the
  Dibatalkan chip.
- **`public_clubs()`**, for anyone: `club_id, club_no, name, logo_url` of every club
  that is not terminated, by name.
  - REST cards map `host_club_id` through it to show "Anjuran: <name>" and the logo.
  - A null `host_club_id` means "Anjuran: BBSA".

### 9.6 Club logos

- `clubs.logo_url`: the public URL of the logo in bucket `gallery`, at
  `club-logos/<club id>/<name>`.
- **A club manages its own logo:**
  - Upload it to `gallery` at `club-logos/<its club id>/<name>`. The club id is `id` from
    REST `clubs`, which a club can read for its own row.
  - Then call `set_my_club_logo(p_url)`. Pass null to remove the logo.
  - It returns `{ok, logo_url, old_image_path}`. Delete `old_image_path` through Storage.
  - Codes: `not_club`, and `bad_image` (a URL outside the club's own folder).
- **Officers** with `members.edit` can also upload, replace and remove any club's logo,
  and PATCH `clubs.logo_url`.
- `my_club()` returns `logo_url` for the club card.

### 9.7 Notifications

| Title | To | When |
|---|---|---|
| Permohonan kejohanan baharu | officers | a club submits a request |
| Permohonan kejohanan dihantar semula | officers | a club's edit sends it back for approval |
| Kejohanan diluluskan | host club | approved (with the note) |
| Kejohanan tidak diluluskan | host club | rejected (with the reason) |
| Kejohanan dibatalkan | host club | cancelled (with the reason) |
| Butiran kejohanan dikemas kini | host club | an officer changes dates, venue, category or capacity |
| Keputusan diterbitkan | host club | an officer publishes results |
| Kejohanan dipadam | host club | an officer deletes it |
| Penyertaan dibatalkan oleh BBSA | host club | an officer cancels an entry |
| Keputusan <title> sedia untuk diterbitkan | officers | the host club saves results |

All of them have `link_type = 'tournament'` and `link_id` set to the tournament, except
"Kejohanan dipadam", which has no link.
