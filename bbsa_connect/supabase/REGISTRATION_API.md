# BBSA registration API (backend contract)

Contract for the Flutter app (branch `codex/registration-ui`). The backend lives on
branch `claude/registration-backend`:

- `supabase/migrations/20261207000001_member_applications.sql`
- `supabase/functions/members-admin/index.ts`
- checks in `tool/e2e_supabase.ps1`

There are two kinds of registration:

1. **Membership application** ("Daftar Ahli Baharu"): a new person applies, the
   committee approves or rejects, and approval creates the member account.
   **New on this branch.**
2. **Tournament registration** ("Daftar Sekarang"): an existing member enters an
   event. **Unchanged.** Documented at the end for completeness.

## How errors reach the app

| Kind of call | Success | Business error | How Dart sees it |
|---|---|---|---|
| RPC (`_sb.rpc(...)`) returning `jsonb` | HTTP 200, `{"ok": true, ...}` | HTTP 200, `{"ok": false, "code": "...", ...}` | A normal `Map`: check `ok` and switch on `code` |
| Edge function (`_sb.functions.invoke(...)`) | HTTP 200, `{"ok": true, ...}` | HTTP 4xx/5xx, `{"ok": false, "code": "..."}` | Throws `FunctionException`; `e.details` is the JSON body (the repository's `_guard` already maps `details['code']` to `AppException(code)`) |

Codes are stable strings, so use them as translation keys. Message text in the tables
below is a suggestion (BM / EN).

---

## 1. Membership application

### Flow

```
Applicant (no login)                Committee / Admin (logged in)
--------------------                -----------------------------
submit_application  ──► applications.status = pending
application_status(ref)  ◄─ shows "pending"
                                    list pending applications
                                    members-admin approve_application
                                      ├─ creates sign-in account (no password)
                                      ├─ creates member row BBSA-xxxx
                                      └─ emails "Reset your password" link
application_status(ref)  ◄─ "approved" + member_no
Applicant opens the email link on the phone ──► app's existing
"Kata Laluan Baharu" screen (my.bbsa.bbsaconnect://reset) ──► sets password
Logs in with member_no or phone.
                                    or: members-admin reject_application (note)
application_status(ref)  ◄─ "rejected" + review_note  (may apply again)
```

### 1.1 Submit an application: RPC `submit_application`

No login needed (anon key). **Breaking change:** direct `insert` into
`applications` is now refused (`42501`). The current
`SupabaseRepository.submitApplication` must switch to this RPC.

```dart
final r = await _sb.rpc('submit_application', params: {
  'p_full_name': input.fullName,
  'p_ic_no': input.icNo,
  'p_phone': input.phone,
  'p_email': input.email,
  'p_gender': input.gender, // 'L' or 'W'
}) as Map<String, dynamic>;
if (r['ok'] != true) throw AppException(r['code'] as String, r['field'] as String?);
return r['reference'] as String; // show and let the user copy it
```

**Inputs.** The server normalises them, so the app may send them as typed:

| Param | Rule | Stored as |
|---|---|---|
| `p_full_name` | 3–100 chars after trimming | Trimmed, inner spaces collapsed |
| `p_ic_no` | Exactly 12 digits after removing non-digits (`900101-13-5678` OK) | Digits only |
| `p_phone` | Malaysian number: `0` + 8–10 digits. `+60` / `60` prefix accepted | Digits, leading `0` (`+60 11-2233 4455` becomes `01122334455`) |
| `p_email` | Basic `a@b.c` shape, ≤ 254 chars | Lower-case |
| `p_gender` | `L` (Lelaki) or `W` (Wanita), case-insensitive | `L` / `W` |

Category is not an input: it defaults to `Ahli Biasa`, and the committee can set it when
approving.

**Success:**

```json
{ "ok": true, "reference": "6f1c…-uuid", "status": "pending", "submitted_at": "2026-12-07T14:30:00+00:00" }
```

**Errors** (HTTP 200, `ok: false`). The first failing check wins. `field` names the
input to highlight:

| `code` | `field` | Meaning | Suggested message (BM / EN) |
|---|---|---|---|
| `invalid_name` | `full_name` | Name too short or long | Nama tidak sah / Invalid name |
| `invalid_ic` | `ic_no` | Not 12 digits | *(existing key)* No. kad pengenalan tidak sah (12 digit) |
| `invalid_phone` | `phone` | Not a Malaysian number | *(existing key)* No. telefon tidak sah |
| `invalid_email` | `email` | Bad email | *(existing key)* E-mel tidak sah |
| `invalid_gender` | `gender` | Not L/W | Sila pilih jantina / Please choose a gender |
| `already_member` | `phone`, `email` or `ic_no` | Already a member (or IC already approved) | Anda sudah berdaftar sebagai ahli. Sila log masuk atau guna Lupa Kata Laluan. / You are already a member. Please log in or use Forgot Password. |
| `already_pending` | — | An application with this IC, phone or email is waiting for review | Permohonan anda sedang disemak. Semak status dengan no. rujukan anda. / Your application is already being reviewed. Check its status with your reference number. |

Keep the client-side validators for instant feedback; the server is the authority.

### 1.2 Check status: RPC `application_status`

No login needed. Anyone holding the reference (an unguessable UUID) can read its status.

```dart
final rows = await _sb.rpc('application_status', params: {'app_id': reference.trim()}) as List;
if (rows.isEmpty) throw const AppException('empty'); // unknown reference
final row = rows.first as Map<String, dynamic>;
```

**Response:** a list with 0 or 1 row:

| Field | Type | Notes |
|---|---|---|
| `status` | `pending` \| `approved` \| `rejected` | |
| `review_note` | string? | Committee's reason, mainly for `rejected` |
| `submitted_at` | timestamptz | |
| `reviewed_at` | timestamptz? | Set when approved or rejected |
| `member_no` | string? | e.g. `BBSA-0002`, only when `approved` **(new)** |

- An empty list means the reference wasn't found. Show "No. rujukan tidak ditemui".
- A reference that isn't a UUID makes the RPC fail with Postgres `22P02` (invalid uuid).
  Validate the format in the app, or treat that error as "not found".
- When the status is `approved`, show the member number and tell the user to check
  their email for the "Reset your password" link to set a password. Update the existing
  `app_approved` text, which currently says "login details will be sent".

### 1.3 Committee: list applications

A plain table read. Row-level security limits it to `committee` / `admin` users
(others get an empty list).

```dart
final rows = await _sb
    .from('applications')
    .select('id, full_name, ic_no, phone, email, gender, category, status, review_note, submitted_at, reviewed_at, member_id')
    .eq('status', 'pending')                    // or 'approved' / 'rejected'
    .order('submitted_at', ascending: true);    // NB: default is descending
```

`ic_no` is personal data. Show it only on the committee screens.

### 1.4 Committee: approve: edge function `members-admin`

Requires a logged-in `committee` or `admin`.

```dart
final res = await _sb.functions.invoke('members-admin', body: {
  'action': 'approve_application',
  'application_id': id,
  'category': 'Ahli Biasa',      // optional, else the application's category
  'expires_on': '2027-12-31',    // optional yyyy-mm-dd; omit = no expiry yet (status "Tidak Aktif" until fee paid)
});
```

**Success (200):**

```json
{ "ok": true, "application_id": "…", "member_no": "BBSA-0002", "full_name": "Pemohon Baru",
  "role": "member", "email_sent": true }
```

- **Account:** approval creates the account **without a password**.
- **Email:** the applicant gets Supabase's "Reset your password" email. The link opens
  `my.bbsa.bbsaconnect://reset`, which is the app's existing recovery screen.
- **`email_sent: false`:** the account exists but the email failed, for example
  because of the email rate limit. Ask the member to use **Lupa kata laluan?** with
  their member no. and the last 4 digits of their phone.

**Errors** (`FunctionException`; the status and `details.code` are below):

| HTTP | `code` | Meaning | Suggested message |
|---|---|---|---|
| 401 | `not_authorized` | Not logged in | *(existing)* |
| 403 | `not_authorized` | Not committee or admin | *(existing `admin_only`)* |
| 400 | `invalid_input` | `application_id` isn't a UUID, or `expires_on` isn't `yyyy-mm-dd` | *(existing)* |
| 404 | `not_found` | No such application | Permohonan tidak ditemui / Application not found |
| 409 | `not_pending` | Already approved or rejected; `details.status` says which | Permohonan ini sudah disemak / This application was already reviewed |
| 409 | `phone_taken` | A member already has this phone | *(existing)* |
| 409 | `email_taken` | A sign-in account already uses this email | *(existing)* |
| 500 | `create_failed` | Unexpected failure; nothing was created | *(existing)* |

On `phone_taken` / `email_taken` / `create_failed`, the application goes back to
`pending`, so it can be approved again once the conflict is sorted out.

### 1.5 Committee: reject: edge function `members-admin`

```dart
await _sb.functions.invoke('members-admin', body: {
  'action': 'reject_application',
  'application_id': id,
  'note': 'Sila lengkapkan maklumat.', // optional, max 500 chars, shown to the applicant
});
```

**Success (200):**

```json
{ "ok": true, "application_id": "…", "status": "rejected", "review_note": "Sila lengkapkan maklumat." }
```

Errors are the same as approve: `not_authorized`, `invalid_input`, `not_found`,
`not_pending`. A rejected applicant may submit a new application.

### 1.6 Existing `create` action (unchanged)

`members-admin` `{action: "create", ...}` (direct account creation with a temporary
password) works as before, and the response shape is unchanged.

---

## 2. Tournament registration (unchanged)

RPC `register_for_tournament`. The member must be logged in.

```dart
final r = await _sb.rpc('register_for_tournament', params: {
  'p_tournament_id': tournamentId,
  'p_team_name': teamName,          // optional, team events
  'p_teammates': ['BBSA-0002'],     // other players' member numbers (not yourself)
}) as Map<String, dynamic>;
```

**Success:** `{ "ok": true, "registration_id": "…", "entries": 5, "capacity": 32 }`
(`capacity` null = unlimited).

**Errors** (HTTP 200, `ok: false`). Existing l10n keys are in brackets:

| `code` | Extra | Meaning |
|---|---|---|
| `not_member` | | Signed-in user has no member row |
| `not_found` | | No such tournament |
| `closed` | | Not upcoming, or outside the registration window [`reg_closed_msg`] |
| `teammate_not_found` | `member_no` | [`reg_teammate_nf`] |
| `duplicate_player` | `member_no` | Same player twice [`reg_duplicate`] |
| `team_size` | `team_size` | Wrong number of players [`reg_team_size`] |
| `inactive` | `member_no` | Membership not active, for active-only events [`reg_inactive`] |
| `gender` | `member_no` | Not eligible for this category [`reg_gender`] |
| `already_registered` | `member_no` | [`reg_already`] |
| `full` | | Capacity reached [`reg_full`] |

To check whether you're already registered, read `registration_members` filtered by
`tournament_id` and your `member_id`. Row-level security shows only your own entries.

---

## Deploy order (live project)

1. Push the migrations, then deploy `members-admin`.
2. **Ship the app update at the same time.** Once the migration is live, app versions
   that still insert into `applications` directly get an error on "Hantar Permohonan".
3. Migration `20261207000000_members_update_columns.sql` is a security fix that
   doesn't depend on the app. Deploy it as soon as possible.

## Local testing

```powershell
cd bbsa_connect
supabase start
supabase functions serve        # separate terminal
powershell -File tool\e2e_supabase.ps1   # wipes the local DB; 74 checks
```

- **Emails:** sent locally land in Mailpit at http://127.0.0.1:54324.
- **Test committee login:** `BBSA-9050` / `ujian1234`.
