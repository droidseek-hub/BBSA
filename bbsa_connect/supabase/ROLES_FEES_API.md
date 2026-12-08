# BBSA roles, fees, gallery and rankings API (backend contract v0.3)

> **Superseded from v0.4 by `CLUBS_API.md`.** Clubs, 4 officers, public tournaments,
> public gallery and no rankings. Keep this file for history.

Contract for the Flutter app. The backend is migrations `20261208000000` to
`20261208000004` and `functions/members-admin`. The owner's decisions are in
`AGENTS.md`.

Error style is the same as `REGISTRATION_API.md`. RPCs return HTTP 200 with
`{ok:false, code}`. A few RPCs say "raises `42501`": they fail with
`PostgrestException` code `42501`, which the app should treat as `not_authorized`.

---

## 1. Who can do what

### 1.1 `my_access()`: call once after login, and again after changes

```dart
final a = await _sb.rpc('my_access') as Map<String, dynamic>;
// {"role":"member|official|committee|admin", "position":"bendahari"|null,
//  "acting_as":"bendahari"|null, "acting_until":"2026-12-31"|null,
//  "perms":["members.view","payments.confirm", ...]}
```

Build every admin menu and button from `perms`. **Never use the role or the position
for this.** Show the "Admin" entry when `perms` holds anything other than `card.scan`.

| Permission | Unlocks |
|---|---|
| `applications.review` | Permohonan Ahli screen: approve or reject (members-admin) |
| `members.view` | Member list and details (`from('members')`) |
| `members.edit` | Edit member details: `update_member` |
| `members.create` | members-admin `create` (direct account) |
| `members.delete` | Delete a member row |
| `positions.assign` | Assign positions: `assign_position`, `set_acting`, `set_member_role` |
| `fees.settings` | Change the annual fee (`fee_settings`) |
| `payments.view` | Payment queue and history: `payment_queue`, receipts |
| `payments.record` | Record cash or transfer for a member: `record_payment` |
| `payments.confirm` | Approve or reject pending payments: `review_payment` |
| `payments.void` | Void a confirmed payment: `void_payment` |
| `tournaments.manage` | Create, edit and delete tournaments; upload posters |
| `results.enter` | Enter and save results (not published) |
| `results.publish` | Publish or unpublish results (moves rankings) |
| `rankings.adjust` | Edit the points table and ranking adjustments |
| `announcements.manage` | Announcements and notifications |
| `gallery.upload` | Create and edit albums, upload photos |
| `gallery.delete` | Delete albums and photos |
| `association.manage` | Contacts (and the legacy `committee_members`) |
| `audit.read` | Change log: `audit_entries` |
| `card.scan` | QR card check: `verify_member` |

Which positions hold which permissions is in `AGENTS.md`. `role = admin` (system
administrator) holds all of them.

### 1.2 Positions

Position values, with the label to show in BM:

| Value | BM label |
|---|---|
| `pengerusi` | Pengerusi |
| `timbalan_pengerusi` | Timbalan Pengerusi |
| `setiausaha` | Setiausaha |
| `penolong_setiausaha` | Penolong Setiausaha |
| `bendahari` | Bendahari |
| `penolong_bendahari` | Penolong Bendahari |
| `ajk` | AJK |
| `pemeriksa_kira_kira` | Pemeriksa Kira-kira |

Every office has one holder, except `ajk`, which can have many. A person holds one
position at most.

```dart
await _sb.rpc('assign_position', params: {'p_member_no': 'BBSA-0005', 'p_position': 'bendahari'}); // null removes
// {ok:true, member_no, full_name, position, replaced_member_no}   (previous holder loses the office)
// codes: not_authorized, bad_position, member_not_found

await _sb.rpc('set_acting', params: {'p_member_no': 'BBSA-0006', 'p_until': '2027-01-31'}); // null ends acting
// {ok:true, member_no, acting_as, until}
// codes: not_authorized, member_not_found, cannot_act (position has no superior), bad_date (past or > 1 year)
```

**Acting.** These positions can act for their superior until a date:

- `timbalan_pengerusi` acts as `pengerusi`.
- `penolong_setiausaha` acts as `setiausaha`.
- `penolong_bendahari` acts as `bendahari`.

While acting, they hold both their own permissions and the superior's.

`set_member_role(p_member_no, p_role)` is unchanged in shape. It now needs
`positions.assign`, and only an admin can grant or remove `admin`.

### 1.3 AJK BBSA page: the public view `association_committee`

```dart
final rows = await _sb.from('association_committee').select().order('sort');
// [{member_id, member_no, name, position, sort, photo_url}]
```

This replaces `committee_members` as the page's data. Keep reading `contacts` as before.

### 1.4 Members (staff)

- **List:** `from('members').select(...)` returns every member to holders of
  `members.view`, and only your own row to everyone else.
- **Edit:** call `update_member`.

```dart
await _sb.rpc('update_member', params: {'p_member_no': no, 'p_fields': {
  'full_name': ..., 'short_name': ..., 'phone': ..., 'gender': 'L'|'W', 'category': ...}});
// Only the keys you send change. {ok:true, member_no}
// codes (with field): not_authorized, member_not_found, invalid_name, invalid_phone, phone_taken,
//   invalid_email, email_change_unsupported, invalid_gender, invalid_category
```

The edit can't change the email, expiry, role or position. Each has its own flow.

**Create with a position.** members-admin `create` takes an optional `position`, one
of the 8 keys in 1.2. Omit it or send `null` for an ordinary member.

```dart
final res = await _sb.functions.invoke('members-admin', body: {
  'action': 'create', 'full_name': ..., 'phone': ..., 'email': ..., 'gender': 'L',
  'category': 'Ahli Biasa', 'role': 'member', 'position': 'bendahari',   // or null
  'expires_on': '2026-12-31', 'password': ...});
// 200 {ok:true, member_no, full_name, role, position}
// 403 not_authorized: any position, or any role other than member, needs positions.assign
// 400 bad_position
// 409 position_taken {holder: 'BBSA-0005'}: the office is held. Move it on Jawatan with assign_position.
```

- Permissions come from the position, not the role. Keep `role: 'member'` unless the
  person needs the system `admin` or the QR-only `official` role.
- `category` is the membership type (for example Ahli Biasa), not a position.

**Player search.** Use this for result entry, teammates and tournament work. It needs
`results.enter`, `tournaments.manage` or `members.view`, so AJK can use it.

```dart
final rows = await _sb.rpc('search_members', params: {'p_query': 'ali', 'p_limit': 20}) as List;
// [{member_id, member_no, full_name, short_name, gender, status:'aktif'|'tamat'|'tidak_aktif'}]
// fewer than 2 characters -> []; raises 42501 without one of those perms
```

It matches the member number or the name, and an exact member number comes first. It
returns no phone, email or IC.

---

## 2. Membership fees (RM50 a year, valid to 31 December)

### 2.1 Member pays by bank transfer

1. **Upload the receipt.** Send the photo or PDF to the private bucket `receipts` at
   path `<auth.uid()>/<uuid>.<ext>`. Allowed types: jpeg, png, webp, heic, pdf. Max
   5 MB.

   ```dart
   final path = '${_sb.auth.currentUser!.id}/${_uuid()}.$ext';
   await _sb.storage.from('receipts').uploadBinary(path, bytes,
       fileOptions: FileOptions(contentType: mime));
   ```

2. **Submit the payment.**

   ```dart
   final r = await _sb.rpc('submit_fee_payment', params: {'p_receipt_path': path, 'p_note': note}) as Map;
   // {ok:true, payment_id, amount, status:'pending'}
   // codes: not_member, receipt_required (missing / not your folder), already_pending
   ```

3. **Show "Menunggu pengesahan Bendahari"** until the payment is reviewed. The member
   gets a notification (`link_type: 'payment'`) when it is approved, rejected or voided.

**Member history:** `from('payments').select()` returns your own rows. New columns:

| Column | Notes |
|---|---|
| `method` | `cash`, `transfer` or `gateway` |
| `receipt_path` | Path in `receipts` |
| `member_note` | The member's own note |
| `review_note` | The reviewer's note |
| `reviewed_at` | When it was reviewed |
| `covers_until` | Expiry this payment gave |

`status` values, with BM labels:

| Value | BM label |
|---|---|
| `pending` | Menunggu |
| `success` | Berjaya |
| `rejected` | Ditolak |
| `void` | Dibatalkan |
| `failed` | Gagal |

The old `functions/payments` gateway flow is off in production. Don't show the
gateway button.

### 2.2 Treasury screens

```dart
// Queue / history (payments.view). p_status: 'pending' | 'success' | 'rejected' | 'void' | null (all)
final rows = await _sb.rpc('payment_queue', params: {'p_status': 'pending'}) as List;
// [{payment_id, member_no, full_name, amount, method, status, receipt_path, member_note,
//   created_at, paid_at, covers_until, review_note, reviewed_by_name, recorded_by_name}]
// raises 42501 without payments.view

// View the receipt: signed URL (any payments.view holder, or the member who uploaded it)
final url = await _sb.storage.from('receipts').createSignedUrl(receiptPath, 300);

// Approve / reject (payments.confirm). A note is REQUIRED to reject.
await _sb.rpc('review_payment', params: {'p_payment_id': id, 'p_approve': true, 'p_note': null});
// approve: {ok:true, payment_id, status:'success', expires_on}
// reject:  {ok:true, payment_id, status:'rejected'}
// codes: not_authorized, not_found, not_pending (+status), note_required

// Record cash / transfer for a member (payments.record). Receipt optional; if given,
// upload it under YOUR uid folder first.
await _sb.rpc('record_payment', params: {'p_member_no': no, 'p_method': 'cash', 'p_receipt_path': null, 'p_note': null});
// {ok:true, payment_id, status:'success'|'pending', member_no, expires_on?}
//   success when the recorder also has payments.confirm (Bendahari, Timbalan, Pengerusi);
//   pending when recorded by the Penolong Bendahari -> Bendahari reviews it.
// codes: not_authorized, bad_method, receipt_required, member_not_found, already_pending

// Void the latest confirmed payment (payments.void). Note REQUIRED. Restores the previous expiry.
await _sb.rpc('void_payment', params: {'p_payment_id': id, 'p_note': 'Salah rekod'});
// {ok:true, payment_id, status:'void', expires_on}
// codes: not_authorized, note_required, not_found, not_confirmed (+status), not_latest
```

**Fee setting** (`fees.settings`):
`from('fee_settings').update({'annual_fee': 50}).eq('id', 1)`.

**Renewal rule (unchanged).**

- Paying while active extends the membership to 31 December of the next year.
- Paying while expired, or as a new member, covers to 31 December of this year.

**New members pay after approval.** Approve with no `expires_on`, so the member starts
"Tidak Aktif". Their first approved payment makes them active.

### 2.3 Where to pay: bank account and DuitNow QR (`payment_info`)

One row, `id = 1`. Signed-in members read it. Anonymous users get nothing. Holders of
`fees.settings` edit it. The details are entered in the app, never in this repo.

```dart
final info = await _sb.from('payment_info')
    .select('bank_name, account_name, account_no, qr_path, instructions, updated_at')
    .eq('id', 1).single();
// Empty strings / null qr_path until the Bendahari fills them in.

// QR image: private bucket 'payment_qr' (images up to 2 MB).
final url = await _sb.storage.from('payment_qr').createSignedUrl(info['qr_path'], 600);

// fees.settings: upload a new QR, then save the row.
final path = 'duitnow_${DateTime.now().millisecondsSinceEpoch}.png';
await _sb.storage.from('payment_qr').uploadBinary(path, bytes,
    fileOptions: const FileOptions(contentType: 'image/png'));
await _sb.from('payment_info').update({'bank_name': ..., 'account_name': ...,
    'account_no': ..., 'qr_path': path, 'instructions': ...}).eq('id', 1);
// updated_by and updated_at are set by the server, and the change is in the audit log.
// Remove the old QR object after saving.
```

### 2.4 Treasurer alerts

- Every new **pending** payment notifies each member who can confirm payments
  (`payments.confirm`), except the person who recorded it. This covers a member's
  transfer with receipt, and cash recorded by a Penolong Bendahari.
- The notification:
  - `title`: "Bayaran yuran menunggu pengesahan";
  - `body`: member number, name, amount and method;
  - `link_type: 'payment'`, `link_id`: the payment id.
- It appears in the normal notifications list.
- In-app only: there are no phone push notifications yet.
- **App:** tapping a `payment` notification opens Kewangan for payment-confirm holders,
  and the member's Yuran screen for everyone else.

---

## 3. Gallery: members only

- **Album photos** move to the private bucket `albums`. Only signed-in members can read
  them; logged-out users get nothing. Columns are renamed:
  - `gallery_photos.url` becomes **`path`**.
  - `gallery_albums.cover_url` becomes **`cover_path`**.

  Both hold a path inside the `albums` bucket, for example `<album_id>/<uuid>.jpg`.

- **Upload** (needs `gallery.upload`):

  ```dart
  await _sb.storage.from('albums').uploadBinary('$albumId/${_uuid()}.$ext', bytes, ...);
  ```

  Then insert `gallery_photos {album_id, path, caption?, sort}`. Max 15 MB; jpeg, png,
  webp or heic.

- **View:** batch-sign the paths, valid for about 1 hour.

  ```dart
  final signed = await _sb.storage.from('albums').createSignedUrls(paths, 3600);
  ```

- **Download:** members can save a photo. Use
  `createSignedUrl(path, 600, transform: null)` and save the bytes, or call
  `_sb.storage.from('albums').download(path)` and write the file to Downloads or the
  photo gallery.

- **Delete** (needs `gallery.delete`): remove the row and `storage.from('albums').remove([path])`.

- **Public images** stay in the public bucket `gallery`, unchanged: tournament posters
  (`tournaments/...`), announcement and AJK images. Uploading there needs
  `tournaments.manage`, `announcements.manage` or `association.manage`.

---

## 4. Rankings: top 10, reset every year

```dart
final rows = await _sb.rpc('top_rankings', params: {'p_season': null}) as List; // null = this year
// [{season, gender:'L'|'W', rank, member_id, member_no, full_name, photo_url, points}]  rank <= 10, ties kept
final seasons = await _sb.rpc('ranking_seasons') as List; // [{season: 2026}, ...] for a year picker
```

- A season is the calendar year a tournament ends in. Only published results count.
- **Points per place** come from the `points_rules` table:
  - `position` 1–64 is the finishing place.
  - `position = 0` is the points for taking part without a placing.
  - Defaults: 100, 80, 60, 50, 30 for 5th–8th, and 10 for taking part.
- **Editing the points table** needs `rankings.adjust`:
  `from('points_rules').upsert({'position': p, 'points': n})`.
- **Ranking adjustments** have a `season`, which defaults to this year.
- **Results:** `results.enter` holders save draft results. Only `results.publish`
  holders can publish or unpublish, or change results once they are published. Anyone
  else gets an error from the database.
- `player_rankings` (view) now also has `season`, `member_no` and `photo_url`. Prefer
  `top_rankings`.

### 4.1 Saving results: `save_results` (use this, not table writes)

This replaces a tournament's whole result list in one transaction. Players are given by
member number and resolved on the server, so AJK can link them without reading the
members table.

```dart
final res = await _sb.rpc('save_results', params: {
  'p_tournament_id': id,
  'p_rows': [
    {'position': 1, 'entry_label': 'Ali / Abu',
     'member_nos': ['BBSA-0001', 'BBSA-0002'],   // case and spaces ignored
     'member_ids': []},                          // optional: links already stored
  ],
  'p_publish': null,   // null = leave as is, true = publish (+ completed), false = unpublish
}) as Map;
// {ok: true, saved: 1, published: false}
// {ok: false, code: 'member_not_found', member_no: 'BBSA-0000'}  nothing written
```

| Code | Meaning |
|---|---|
| `not_authorized` | No `results.enter`. Or the tournament is published, or `p_publish` is set, without `results.publish`. |
| `not_found` | No such tournament. |
| `bad_rows` | `p_rows` is not a list. |
| `bad_position` | The position is not 1 to 64. |
| `label_required` | The entry label is empty. |
| `duplicate_result` | The same position and label appear twice (labels compared without case). |
| `member_not_found` | A member number does not exist. |

- An empty list clears the results.
- Use `search_members` (section 1.4) for the player picker.

### 4.2 Tournament lists: filter by date

No new endpoint. Both the upcoming and the finished list filter on the existing
`starts_on` and `ends_on` columns (`date`, `YYYY-MM-DD`). A tournament matches a range
when its days overlap it:

```dart
var q = _sb.from('tournaments').select().eq('status', completed ? 'completed' : 'upcoming');
if (from != null) q = q.gte('ends_on', _day(from));   // ends on or after the range start
if (to != null)   q = q.lte('starts_on', _day(to));   // starts on or before the range end
final rows = await q.order('starts_on', ascending: !completed);
```

- Either end may be open (`from` only, `to` only, or neither for all).
- Suggested UI: chips **Semua**, **Bulan ini**, **Tahun ini**, and **Pilih tarikh**
  (Flutter's `showDateRangePicker`). Show the active range with a clear button.
- The filter is per tab. Upcoming keeps the nearest first; finished keeps the latest
  first.

---

## 5. Change log (`audit.read`)

```dart
final rows = await _sb.rpc('audit_entries', params: {'p_table': null, 'p_limit': 200}) as List;
// [{id, at, actor_name, actor_member_no, action:'insert'|'update'|'delete', table_name, row_id, before, after}]
// p_table: 'payments' | 'fee_settings' | 'points_rules' | 'ranking_adjustments' | 'acting_assignments'
//          | 'members' | 'applications' | 'tournaments' | null
// raises 42501 without audit.read
```

An empty `actor_name` means the change came from the system, for example an
approval through the members-admin function. Show it as "Sistem".

---

## 6. Breaking changes for older APKs

- **Gallery:** `cover_url` and `url` are renamed, so an older APK's gallery screen
  fails.
- **Admin menus:** committee accounts without a position keep only AJK permissions.
  Assign positions after deploy.

Ship the backend and the new APK together.
