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

Migrations `20261210000000` and `20261210000001`. Design:
`docs/superpowers/specs/2026-12-08-club-hosted-tournaments-design.md`, from its Revision
section.

**The SOP (perlembagaan):**
1. A club asks BBSA's approval to hold a tournament **by official letter**.
2. Once BBSA approves, an officer creates the tournament in the app, as today, and picks
   the host club.

There is no in-app request or approval. Clubs never write `tournaments`.

Every change is additive: the v0.4.1 app keeps working.

### 9.1 New tournament columns

| Column | Meaning |
|---|---|
| `host_club_id` | The hosting club, or null for BBSA. The officer sets it in the tournament editor. `on delete restrict`: a club that hosts tournaments cannot be deleted. Use Tamatkan instead. |
| `cancel_reason` | Why an officer cancelled it. |
| `status` | Gains `cancelled` (Dibatalkan), alongside `upcoming` and `completed`. |

### 9.2 Officers: host club and cancelling

- **The tournament editor** gains an **Anjuran** picker: BBSA (null), or a club from
  `public_clubs()`. Save it in `host_club_id` through REST, like the other fields.
- **`cancel_tournament(p_id, p_reason)`** -> `{ok, status:'cancelled'}`.
  - Needs `tournaments.manage`.
  - Codes:
    - `not_authorized`;
    - `not_found`;
    - `reason_required` (Sila nyatakan sebab.);
    - `not_cancellable` (Kejohanan ini tidak boleh dibatalkan.), when the status is not
      `upcoming`.
  - A cancelled tournament stays in the lists with a **Dibatalkan** chip and
    `cancel_reason`.
  - `register_entry` returns `closed` for it.
  - Player IDs are cleared 30 days after `ends_on`, as usual.
  - Officers can still delete it later.

### 9.3 The host club runs its tournament

Host rights last while the host club is `aktif` or `tamat`. A terminated club loses
them; its tournaments stay public, and officers run them.

- **`entry_list` and `cancel_entry`** allow the host club as well as officers.
  - For other clubs, `entry_list` raises `42501` and `cancel_entry` returns
    `not_authorized`.
- **`save_results(p_tournament_id, p_rows, null)`:** the host club saves **drafts**.
  - Passing `p_publish`, or touching results that are already published, returns
    `not_authorized`.
  - Officers are notified, and they publish as before.
  - The host club reads its own draft results through REST `tournament_results`.
- **In the app:** a club login sees its tournaments with REST
  `tournaments?host_club_id=eq.<club id>`. The club id is `id` from REST `clubs` for its
  own row. Each tournament opens the entries and results screens, without Terbit
  (publish) or Selesai (completed).

### 9.4 Takwim and public host names

- **`takwim`** gains:
  - `host_name`: "BBSA" or the club name;
  - `note`: the `cancel_reason`, when `status = 'cancelled'`;
  - `album_id`: the newest Galeri album linked to the tournament, or null.
    - In the app, show **Lihat Gambar** on a finished tournament when it is set.
    - The button opens that album, which is public and can be downloaded.
    - Albums are deleted 1 year after the event, so the button then disappears.
- Cancelled tournaments are listed. It lists cancelled tournaments. Show them with the
  Dibatalkan chip.
- **`public_clubs()`**, for anyone: `club_id, club_no, name, logo_path` of every club
  that is not terminated, by name.
  - REST cards map `host_club_id` through it to show "Anjuran: <name>" and the logo.
  - A null `host_club_id` means "Anjuran: BBSA".

### 9.5 Club logos

- **`clubs.logo_path`:** the logo's **path** in the public bucket `gallery`, never a URL.
  - It must match `club-logos/<club id>/<name>.png|jpg|jpeg|webp`, where the name uses
    letters, digits, `_` and `-` only.
  - Build the URL with `_sb.storage.from('gallery').getPublicUrl(path)`.
- **A club manages its own logo**, unless it is terminated:
  - Upload into `club-logos/<its club id>/`. The club id is `id` from REST `clubs` for
    its own row. Only png, jpg, jpeg and webp are accepted.
  - Then call `set_my_club_logo(p_path)`. Pass null to remove the logo.
  - It returns `{ok, logo_path, old_path}`. Delete `old_path` through Storage.
  - Codes:
    - `not_club` (Hanya akaun kelab boleh menukar logo.);
    - `club_not_active` (Kelab anda telah ditamatkan.);
    - `bad_image` (Logo tidak sah. Sila muat naik semula.).
- **Officers** with `members.edit` can also change any club's logo, by PATCHing
  `clubs.logo_path` with the same path rule. Anything else fails with `23514`.
- **`my_club()` and `public_clubs()`** return `logo_path`.
- **The `gallery` bucket** now accepts images only (jpeg, png, webp, heic), at most 15 MB
  each.

### 9.6 Notifications

| Title | To | When |
|---|---|---|
| Butiran kejohanan dikemas kini | host club | an officer changes dates, venue, category or capacity |
| Kejohanan dibatalkan | host club | an officer cancels it (with the reason) |
| Kejohanan dipadam | host club | an officer deletes it (no link) |
| Penyertaan dibatalkan oleh BBSA | host club | an officer cancels one of its entries |
| Keputusan diterbitkan | host club | an officer publishes its results |
| Keputusan <title> sedia untuk diterbitkan | officers | the host club saves results |

Every notification except "Kejohanan dipadam" has `link_type = 'tournament'`.

### 9.7 Announcements (Pengumuman): officers only, optional expiry

Migration `20261210000002`.

- **Who can publish:** only holders of `announcements.manage`, which means the 4
  officers (Pengerusi, Timbalan Pengerusi, Setiausaha, Bendahari) and the system admin.
  Clubs and the public cannot, as before.
- **`announcements.expires_on date`:** optional. It must be on or after `published_on`;
  otherwise the insert fails with a check violation (`23514`). Show "Tarikh tamat mesti
  selepas tarikh terbit."
- **After the expiry day** (Malaysia time), the public and clubs no longer see the
  announcement. Officers still see it: mark it **Tamat** in their list, so they can
  extend or delete it.
- **In the editor:** add an optional **Tarikh tamat** date field, with a clear button.

## 10. Notices, officer dashboard and faster login (v0.5.1)

Migrations `20261211000000` and `20261211000001`. Nothing here breaks v0.5.0.

### 10.1 Broadcast notices

- **When an officer adds an announcement**, the database adds one notice for every club and
  officer:
  - `title` "Pengumuman baharu";
  - `body` the announcement title;
  - `link_type` `announcement`, `link_id` the announcement id.
- **When an officer adds a tournament with status `upcoming`**, the notice has:
  - `title` "Kejohanan baharu: <tournament title>";
  - `body` "DD/MM/YYYY, <venue_short>";
  - `link_type` `tournament`, `link_id` the tournament id.
- Edits add no notice. Deleting the announcement or tournament deletes its notice.
- A broadcast has `member_id` and `club_id` both null. It is read the same way as other
  notices (`notifications`, `mark_notifications_read`), and each reader has their own read
  state.
- **Only signed-in clubs and officers see notices.** The public (no login) gets an empty list:
  hide the bell for them.
- **A reader sees only broadcasts sent after their account was created.** A new club login
  does not start with a pile of old unread notices.

### 10.2 `officer_dashboard()`

POST `/rest/v1/rpc/officer_dashboard` with `{}`. It needs `tournaments.manage`, which the 4
officers and the admin hold. Anyone else gets `{ok: false, code: "not_authorized"}`.

```json
{
  "ok": true,
  "total_entries": 12,
  "active_tournaments": 2,
  "tournaments": [
    {"id": "…", "title": "…", "category": "beregu", "starts_on": "2027-03-01", "ends_on": "2027-03-01", "entries": 8}
  ],
  "trend": [{"month": "2026-07", "entries": 0}, "… 6 months, oldest first, empty months included"]
}
```

- `total_entries`: confirmed teams in upcoming tournaments.
- `active_tournaments`: tournaments with status `upcoming`.
- `tournaments`: the upcoming ones by start date, each with its confirmed team count.
- `trend`: confirmed entries per month for the last 6 months, Malaysia time.

### 10.3 Login returns the whole session

The `login` function now also returns `session`: the full Supabase session (`access_token`,
`refresh_token`, `expires_at`, `expires_in`, `token_type`, `user`). `access_token` and
`refresh_token` stay at the top level for older apps.

- **The app should call `auth.recoverSession(jsonEncode(session))`** instead of
  `setSession(refresh_token)`. That skips one network round trip, because `setSession`
  refreshes the token first.

### 10.4 Results: revision check, and no results for a cancelled tournament

- **`tournaments.results_rev int`** starts at 0 and goes up by 1 on every `save_results`.
- **`save_results`** takes an optional `p_expected_rev int`:
  - send the `results_rev` the editor loaded;
  - if someone saved since then, it returns
    `{ok: false, code: "stale_results", rev: <current>}` and writes nothing;
  - show "Keputusan telah dikemas kini oleh orang lain. Muat semula dan cuba lagi." (EN
    "Results were changed by someone else. Reload and try again."), then reload;
  - a successful save returns `rev`, the new revision;
  - apps before v0.5.1 send no revision and skip the check.
- **A cancelled tournament takes no results:** `{ok: false, code: "cancelled"}`. Show
  "Kejohanan ini telah dibatalkan." (EN "This tournament was cancelled.").

### 10.5 Officers' "results ready" notice

- The notice "Keputusan <title> sedia untuk diterbitkan" now has `link_type` `results`, and
  `link_id` is the tournament.
- For an officer with `results.publish`, open `/admin/kejohanan/<id>/keputusan`.

### 10.6 Registration dates in Malaysia time

`register_entry` now runs in Malaysia time (Asia/Kuching). Registration closes when the start
day begins in Bintulu, and the 45+ year rule uses the Malaysian year. Nothing changes in the app.

### 10.7 Password reset: limited tries (counted per account since v0.7.1, §14)

- `reset-password` allows 5 requests per identifier per hour. The identifier is compared
  without case or spaces.
- The 6th request returns HTTP 429 `{ok: false, code: "too_many"}`. Show "Terlalu banyak
  cubaan. Cuba lagi selepas 1 jam." (EN "Too many tries. Try again in 1 hour.").

## 11. Registration fee per tournament (v0.6)

Migration `20261212000000_tournament_entry_fee.sql`.

The organiser sets each tournament's registration fee: BBSA itself, or the host club for a
club-hosted tournament (§9). An officer enters the fee with the rest of the tournament,
through the same insert and update on `tournaments` as before. Permission:
`tournaments.manage`.

| Column | Type | Meaning |
|---|---|---|
| `tournaments.entry_fee` | `numeric(8,2)`, nullable | RM per team. `null` = not stated, `0` = free. Allowed range 0 to 10000; anything else is refused with `23514` (check violation). |

- Anyone can read the column, including the public (the existing "read tournaments" policy).
- Clubs and the public cannot change it.
- **Payment.** Teams pay the organiser outside the app. The organiser's payment instructions
  go in the tournament `description`. Registration (`register_entry`) does not change:
  there is no in-app payment step and no fee snapshot on the entry.

**App use**
- The tournament editor has an optional "Yuran Pendaftaran (RM)" field: empty means
  `null`, `0` means free.
- **Fee row on cards, details and the registration form:**
  - "Yuran Pendaftaran RM30.00" when the fee is above 0;
  - "Percuma" (EN "Free") when it is 0;
  - no row when it is `null`.
- Older apps ignore the column, so they keep working.

## 12. Contribution payments and the About Us page (v0.6.1)

Migration `20261213000000_entry_payments_about.sql`.

The tournament fee is called **"Sumbangan" / "Contribution"** in the app (`tournaments.entry_fee`,
§11).

### 12.1 The team chooses how to pay

When the contribution is above 0, a team pays one of two ways:

- **Cash (`cash`):** the team pays a BBSA officer in person, with no receipt photo. The officer
  marks the team paid.
- **QR or bank transfer (`qr`):** the team pays to the BBSA account or DuitNow QR set in
  `payment_info` (§ fees), then uploads a receipt photo. The officer checks it and marks the
  team paid.

**Only officers (`tournaments.manage`) can see or change who has paid.** The public, clubs and
host clubs cannot. `public_entries` still shows names only.

**`register_entry(p_tournament_id, p_team_name, p_contact_phone, p_players, p_pay_method)`**
(new 5-argument form, anon allowed). `p_pay_method` is `'cash'` or `'qr'`, and is required
when the contribution is above 0.

- Missing or invalid when the contribution is above 0: `{ok:false, code:'pay_method_required'}`,
  checked **before** anything is saved.
- Other errors are the same as the 4-argument form, plus `"payment": null`.
- Success: `{ok:true, entry_id, payment}`.
  - `payment` is `null` when the contribution is `null` or 0.
  - Otherwise `payment` is:

```json
{ "method": "qr", "amount": 20.00, "pay_code": "<32 hex, secret>", "reference": "1A2B3C4D",
  "paid": false, "receipt_sent": false, "cancelled": false,
  "bank": { "bank_name": "...", "account_name": "...", "account_no": "...",
            "qr_path": "duitnow.png", "instructions": "..." } }
```

- `bank` appears only for `qr`. `qr_path` is in the private `payment_qr` bucket, which anon
  may now read. Use `createSignedUrl`.
- `reference` is a short code the team writes in its transfer reference.
- `cancelled` is true when an officer cancelled the entry or the tournament. Then `bank` is
  null and the team calls below refuse with `cancelled`: show "Pendaftaran dibatalkan" and no
  payment actions.
- **Keep `entry_id` and `pay_code` on the device for this registration.** They are the team's
  only key to its payment; the app shows no account.

The 4-argument `register_entry` stays for older apps. It saves no payment row; an officer can
still mark those teams paid (12.3).

### 12.2 Team calls (anon allowed, all need `entry_id` + `pay_code`)

| Call | Result |
|---|---|
| `entry_payment_details(p_entry_id, p_pay_code)` | `{ok:true, payment}` or `{ok:false, code:'not_found'}` |
| `set_entry_payment_method(p_entry_id, p_pay_code, p_method)` | Switch cash ↔ qr while unpaid. Codes `not_found`, `bad_method`, `already_paid`, `cancelled`. |
| Storage upload to bucket **`entry_receipts`** at `<entry_id>/<pay_code>-<file>` | Allowed only for an unpaid `qr` payment with the right code, not cancelled, **at most 5 files per entry**. File name `[A-Za-z0-9_.-]{1,80}`. Max 5 MB; JPEG, PNG, WebP or PDF. No upsert, so use a unique name such as `resit_<millis>.jpg`. |
| `attach_entry_receipt(p_entry_id, p_pay_code, p_path)` | Call after the upload: `{ok:true, payment}` with `receipt_sent:true`. Codes `not_found`, `already_paid`, `not_qr`, `cancelled`, `no_file`. Officers get a notice (at most one per entry every 10 minutes). |

**Officer notice:** title "Resit sumbangan baharu", body "<team> · <tournament>",
`link_type: 'entries'` (new), `link_id: tournament_id`. The app should open
`/admin/kejohanan/<link_id>/penyertaan`.

### 12.3 Officer calls (`tournaments.manage`)

- **Read:** `entry_payments`, with columns `entry_id, tournament_id, method, amount, pay_code,
  receipt_path, receipt_at, paid_at, paid_by, created_at, updated_at`. Filter by
  `tournament_id` and join with the entries the app already loads. An entry with no row has
  "no payment chosen" (older app, or a free tournament).
- **Receipt:** a signed URL from `entry_receipts/<receipt_path>`.
- **`mark_entry_paid(p_entry_id, p_paid boolean, p_method text default null)`:**
  - returns `{ok:true, paid, method, paid_at}`;
  - `p_method` (`cash`/`qr`) changes the method; null keeps it, or `cash` when there is no row
    yet;
  - `p_paid:false` undoes a payment;
  - codes `not_authorized`, `not_found`, `bad_method`, `bad_request` when `p_paid` is
    missing, and `no_contribution` when the entry has no payment row and the tournament has no
    contribution;
  - officers may still mark a cancelled entry (for example, cash taken before the cancel).

**Audit.** The audit log records each payment change under the entry id, with method, amount,
paid time, officer and whether a receipt was sent. It never stores `pay_code` or the receipt
path.

**Retention.** The daily `retention` job deletes receipt files 30 days after the tournament ends
(as with player ID numbers) and clears `receipt_path` and `receipt_at`. The paid status and
method stay. Use `receipt_path` (not `receipt_at`) to decide whether a receipt is waiting. Its
result adds `receipts_deleted` and `failed_receipts`.

### 12.3b Gallery thumbnails (faster lists)

The server cannot resize images on this plan, so the app uploads a small copy itself.

- New columns: `gallery_photos.thumb_path` and `gallery_albums.cover_thumb_path` (text,
  nullable). Officers write them with the same policies as `path` and `cover_path`.
- When uploading a photo or cover, also upload a JPEG about 480 px on the long side (quality
  about 75) to the **same album folder**, for example `<album_id>/<uuid>_t.jpg`, and save its
  path. Use `cacheControl: '31536000'`, since each path is new.
- Lists and grids show the thumbnail and fall back to the full photo when it is null (older
  photos). Opening, saving and downloading use the full photo.
- Deleting a photo or album removes its thumbnails too. The yearly album retention now
  deletes every file under `<album_id>/`, so thumbnails and stray files go with the album.

### 12.4 About Us page (`about_page`, one row, `id = 1`)

| Column | Meaning |
|---|---|
| `leader_name` | e.g. the President's name (max 120) |
| `leader_title_ms`, `leader_title_en` | default "Presiden" / "President" (max 60 each) |
| `photo_path` | object in the **public** `about` bucket (JPEG, PNG or WebP, max 3 MB) |
| `body_ms`, `body_en` | the About text in BM and EN (max 6000 each; longer is refused with `22001`) |
| `updated_by`, `updated_at` | set by the server |

- **Read:** everyone, anon included (`select * from about_page`).
- **Edit:** officers with `association.manage` edit the row (`update ... where id = 1`) and
  upload, replace or delete photos in the `about` bucket.
- **The app shows** the BM or EN text by the user's language, falling back to the other
  language when one is empty.

### 12.5 Presiden Kelab Gabungan (`club_presidents`) (v0.7.1)

Migration `20261216000000_club_presidents.sql`. About Us shows the presidents of the
affiliated clubs **below the About Us text**: BBSA President (photo, name, title), then the text,
then the club presidents.

| Column | Notes |
|---|---|
| `id` | uuid, set by the server |
| `name` | 2-120 characters |
| `club_name` | 2-120 characters. Plain text, not linked to `clubs`: the club may have no login yet |
| `photo_path` | File in the public `about` bucket, or null |
| `sort` | Whole number, smallest first (default 0) |
| `updated_by`, `updated_at` | Set by the server |

- **Read:** everyone, no login. `select=id,name,club_name,photo_path,sort&order=sort,name`.
- **Write:** officers (`association.manage`), with REST insert, `PATCH` and `DELETE`.
- **Text is tidied by the server:** outer and repeated spaces are removed.
- **Errors** (`message`, code `22023`): `bad_name`, `bad_club_name`.
- **Photo:** upload to `about` as in 12.4 (JPEG, PNG or WebP, 3 MB) under a new name for each
  upload, such as `president_<millis>.jpg`. Save the row, then delete the old file. If the
  save fails, delete the new file. After deleting a row, delete its file.
- **Reorder:** `order_club_presidents(p_ids uuid[])` with every id in the new order. It saves the
  whole order in one step: `{ok:true}`, or `{ok:false, code:'not_authorized'}`.
- Changes are in the audit log as `club_presidents`.
- Show nothing, not even the heading, when the list is empty or cannot be loaded.

## 13. Aduan (complaints) (v0.7)

Migration `20261214000000_complaints.sql`. Design:
`docs/superpowers/specs/2026-12-13-aduan-design.md`. Nothing here breaks v0.6.2 apps.

Clubs and the public send an aduan. Officers read it, reply and set its status. A club
follows its own aduan under its login. The public follows it by **ticket number**.

### 13.1 Statuses

| `status` | BM | EN |
|---|---|---|
| `baru` | Baru diterima | Received |
| `siasatan` | Dalam siasatan | Under investigation |
| `menunggu` | Menunggu tindakan | Awaiting action |
| `selesai` | Selesai | Resolved |

Any status can move to any other. `selesai` sets `closed_at`; leaving `selesai` clears it.

### 13.2 Sending an aduan (anon or club)

**`submit_complaint(p_sender_name, p_sender_phone, p_title, p_body, p_club_id default null)`**
returns `{ok:true, complaint_id, ticket, upload_code}`.

- `p_sender_name`: 2–80 characters. A club login still gives the name of the person writing.
- `p_sender_phone`: **required for the public**, optional for a club. 8–15 digits once spaces,
  dashes and `+` are removed (foreign numbers allowed), at most 20 characters as typed.
- `p_title`: 3–120. `p_body`: 10–2000. Text is trimmed.
- `p_club_id`: optional for the public: the club the aduan is about or from (pick from
  `public_clubs()`). **Ignored for a club login**: the server uses the club's own id.
- `ticket` looks like `AD-2026-7K3QX9MP` (the year, then 8 random characters from
  `23456789ABCDEFGHJKMNPQRSTUVWXYZ`). Show it after sending, large, with a copy button.
  Keep `{ticket, title, sent_at}` on the phone in an "Aduan saya" list (shared_preferences),
  so the public sender does not need to write it down.
- `upload_code` is a secret used only for the evidence upload right after sending. Do not
  show it or store it after the uploads finish.

| Code | BM | EN |
|---|---|---|
| `bad_name` | Nama mesti 2 hingga 80 aksara. | Name must be 2 to 80 characters. |
| `bad_phone` | Masukkan nombor telefon yang sah. | Enter a valid phone number. |
| `bad_title` | Tajuk mesti 3 hingga 120 aksara. | Title must be 3 to 120 characters. |
| `bad_body` | Penerangan mesti 10 hingga 2000 aksara. | Description must be 10 to 2000 characters. |
| `bad_club` | Kelab tidak dijumpai. | Club not found. |
| `too_many` | Had aduan untuk hari ini telah dicapai. Cuba esok atau hubungi BBSA. | You have reached today's limit. Try tomorrow or contact BBSA. |
| `busy` | Terlalu banyak aduan hari ini. Sila hubungi BBSA terus. | Too many complaints today. Please contact BBSA directly. |

Limits per Malaysia day: 3 per phone number for the public (`+60…` and `0…` count as the
same number), 5 per club login, 30 from the public in total. On `busy`, show the Hubungi
Kami screen link.

A terminated club can still send aduan under its login (it may be complaining about the
termination).

### 13.3 Evidence files (up to 3)

1. Upload to the private bucket **`complaint_files`** at
   `<complaint_id>/<upload_code>-<file>`. File name `[A-Za-z0-9_.-]{1,80}`, unique (for
   example `bukti_<millis>.jpg`). JPEG, PNG, WebP or PDF, **max 3 MB**. No upsert. Compress
   photos as for receipts.
2. Then call **`attach_complaint_file(p_complaint_id, p_upload_code, p_path)`**
   → `{ok:true, files:<count>}`.

Uploads are allowed only while the status is `baru` and the bucket holds fewer than 3 files
for the aduan. An uploaded file counts even if `attach_complaint_file` then fails, so retry
the attach call rather than uploading again.

| Code | BM | EN |
|---|---|---|
| `not_found` | Aduan tidak dijumpai. | Complaint not found. |
| `closed` | Aduan ini sudah diproses; lampiran tidak boleh ditambah. | This complaint is being handled; no more attachments. |
| `too_many_files` | Maksimum 3 lampiran. | At most 3 attachments. |
| `no_file` | Fail tidak dimuat naik. Cuba lagi. | The file did not upload. Try again. |

If an upload fails, the aduan is still sent: tell the sender and show the ticket anyway.

### 13.4 Following up

**`complaint_status(p_ticket)`** (anon allowed). Case, spaces and dashes are ignored.
Returns:

```json
{ "ok": true, "complaint": {
  "ticket": "AD-2026-7K3QX9MP", "title": "...", "status": "siasatan",
  "created_at": "...", "updated_at": "...",
  "replies": [ { "body": "...", "created_at": "..." } ] } }
```

or `{ok:false, code:"not_found"}` ("Tiket tidak dijumpai. Semak semula nombor tiket." /
"Ticket not found. Check the number."). The ticket view **never** includes the sender's name,
phone, description or files.

**`my_club_complaints()`** (club login) → `{ok:true, complaints:[…]}`, newest first. Each item
is the ticket view above plus `id`, `sender_name`, `body` and
`files:[{path, name, size}]`. Only aduan the club sent itself, not those where a public
sender picked the club. Open files with a signed URL from `complaint_files`. Anyone else
gets `{ok:false, code:"not_club"}`.

### 13.5 Officers (`complaints.manage`: the 4 officers and the admin)

- **List:** `complaints` with `select=*,club:clubs(name),complaint_files(id,path,name,size),complaint_replies(id,body,author_member_id,created_at)`,
  ordered by `created_at.desc`. Filter by `status`. Search by ticket, sender name, club name
  or title on the device, or with `or=(ticket.ilike.*x*,sender_name.ilike.*x*,title.ilike.*x*)`.
  `from_club` tells whether a club login sent it; `club` may be a club named by the public.
- **Counts per status** for the tabs: count the loaded rows, or one `head` count per status.
- **Attachments:** signed URL from `complaint_files/<path>`; PDF opens outside the app.
- **`reply_complaint(p_complaint_id, p_body)`** → `{ok:true, reply_id}`. Codes
  `not_authorized`, `not_found`, `bad_body` (1–2000 characters). Replies cannot be edited.
  An officer can delete their own reply: `delete from complaint_replies where id = …`.
- **`set_complaint_status(p_complaint_id, p_status)`** → `{ok:true, status}`. Codes
  `not_authorized`, `not_found`, `bad_status`. Setting the same status again is OK and
  sends no notice.
- **Delete (spam):** first remove the files under `<id>/` from `complaint_files`, then
  `delete from complaints where id = …`. Replies and notices go with it. Ask to confirm.
- **Warn in the reply box:** "Balasan boleh dibaca oleh sesiapa yang ada nombor tiket.
  Jangan tulis maklumat peribadi." / "Anyone with the ticket can read replies. Do not write
  personal details."
- **`officer_dashboard()`** adds `open_complaints` (every aduan not `selesai`).

### 13.6 Notices (`link_type: 'complaint'`, `link_id`: the aduan id)

| Title | To | When |
|---|---|---|
| Aduan baharu | officers | a new aduan arrives (at most one every 10 minutes); body "<ticket> · <title>" |
| Aduan <ticket> dikemas kini | the club that sent it | an officer replies ("Maklum balas baharu daripada BBSA") or changes the status ("Status: Dalam siasatan") |

The public gets no notices. Tapping a `complaint` notice opens Pengurusan Aduan at that aduan
(officers) or the club's aduan (club).

### 13.7 Audit and retention

- The audit log records the ticket, status, club and `closed_at` of each change, and who
  added or deleted each reply and its length. It never stores the phone number,
  `upload_code`, title or any text, so nothing personal outlives the retention.
- The daily `retention` job deletes an aduan, its replies and its files **1 year after
  `closed_at`**. It also removes evidence files more than a day old whose aduan was deleted.
  Its result adds `complaints_deleted`, `orphan_files_deleted` and `failed_complaints`.
- **Older apps:** v0.6.2 officers get "Aduan baharu" notices that open nothing until they
  update. Mention it in the release notes.

## 14. Fixes in v0.7.1

Migrations `20261216000001_bug_scan_fixes.sql` and `20261216000002_second_scan_fixes.sql`, plus the functions `login`, `members-admin`,
`reset-password` and `retention`. Older apps keep working.

- **Views are read only.** `association_committee` and `player_rankings` can only be selected.
  New tables and views in `public` give `anon` and `authenticated` no insert, update or delete
  by default: each migration must grant what it needs.
- **Handing over a position.** `assign_position` also works when the officer gives away their
  own position. That officer loses access at once, so the app should call `my_access()` again
  after any successful call.
- **Notices.** Officers read only their own notices and the broadcasts, like everyone else.
- **Password reset.** The limit of 5 an hour counts the account, however its number or phone
  is typed (replaces the identifier rule in 10.7).
- **Phones.** Member and club phones are stored as digits with `+60` written as `0`, for REST
  edits too. A club `PATCH` with a phone under 9 digits fails with `invalid_phone` (`22023`).
- **Deleting a club or a member** also deletes its sign-in, so the email can be used again.
- **The admin account:** only an admin can delete an admin (`not_authorized`), and the last admin
  cannot be deleted (`last_admin`).
- **Membership status and renewal** use the Malaysia date.
- **Results:** `save_results` refuses to publish, or to empty published results, without a row:
  `no_results`. Show "Masukkan sekurang-kurangnya satu pemenang sebelum terbitkan." (EN "Enter at
  least one winner before publishing."). Empty drafts still save.
- **Cancelling a team twice** returns `ok` and sends the host club one notice.
- **Registration** locks the tournament, so a team cannot get in while an officer cancels it, closes
  it or changes the contribution.
- **Retention** also deletes receipts left by a deleted tournament after 1 day, counted in
  `receipts_deleted`.

## 15. v0.7.2: unused files

Migration `20261217000000_unused_files.sql` and the function `retention`. The app needs no change.

- The daily `retention` job deletes files in `receipts`, `payment_qr`, `about`, `gallery` and `albums`
  that no row points to, once they are 7 days old: at most 500 per bucket a day. They come from
  a lost connection or a form that was never saved. It also returns `unused_files_deleted` and
  `failed_buckets`.
- **A new column that holds a file path or URL must be added to `unused_files()`**, or the job
  deletes its files. The server tests fail until it is added there and to their own list.

## 16. Fix: creating a club failed with `create_failed`

Migration `20261217000001_club_number_grant.sql`. The app needs no change.

- `members-admin {action:"create_club"}` returned HTTP 500 `create_failed` for every club on the
  live server: `service_role` was not allowed to run `next_club_no()`.
- **A function that an Edge Function calls as `service_role` needs its own
  `grant execute ... to service_role`.** The live project does not grant it by default.
  `supabase/roles.sql` gives the local stack the same rule, so a missing grant fails the server
  tests.
