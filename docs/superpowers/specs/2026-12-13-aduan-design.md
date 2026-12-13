# Aduan (complaints): design, 2026-12-13

## Intent

BBSA wants one place to receive and handle complaints (aduan) about courts, equipment,
registration, players and tournaments. Today complaints arrive by word of mouth or
WhatsApp and nobody can see what happened to them. The officers must be able to:

1. see every aduan received;
2. know the sender's name and club;
3. check the evidence or attachments;
4. reply;
5. update the status.

The status has four stages: **Baru diterima**, **Dalam siasatan**, **Menunggu tindakan**,
**Selesai**.

The owner's mockup (2026-12-13, "Pengurusan Aduan") shows the officer screen: status tabs
with counts, a card per aduan with the sender, title, description, attachment, a reply box
and a status picker.

## Decisions made with the owner

| Topic | Decision |
|---|---|
| Who can send | **Clubs and the public.** |
| Where it lives | The Home tile **Yuran Keahlian** is replaced by **Aduan**. Fees stay reachable from the drawer, Profil and the officer dashboard. |
| How the public follows up | By **ticket number**. The sender gets a ticket number and can check its status and the replies in the app with it. Officers can also phone the sender. |

## Goals

- Anyone can send an aduan with a title, a description and up to 3 attachments.
- Officers see all aduan, filter by status, search, read attachments, reply and set the
  status.
- The sender sees the status and the officers' replies: a club under its login, the public
  by ticket number.
- Officers are told when a new aduan arrives; a club is told when its aduan gets a reply or
  a status change.

## Non-goals

- No chat: the sender cannot reply back in the app. A sender with more to say sends a new
  aduan or phones BBSA.
- No assigning an aduan to one officer: all 4 officers have full access (customer rule).
- No push alerts: notices use the existing in-app bell.
- No CAPTCHA (customer rule).

## Anti-goals (failure even if it works)

- One sender can read another sender's aduan, name or phone number.
- A guessable ticket number exposes aduan to strangers.
- The public can flood the officers with spam the officers cannot clear.
- Aduan pile up forever with personal data in them.

## Constraints

- Supabase backend, the same patterns as contributions (`CLUBS_API.md` §12): anon RPCs, a
  private storage bucket, uploads gated by a secret code in the path.
- Bahasa Melayu first, English second.
- Officers = holders of a new permission `complaints.manage`, granted to the 4 positions
  and the system admin.
- Backend ships with a contract section in `CLUBS_API.md` (§13); Codex builds the app
  against it.

## Approaches for the public follow-up (decided)

| Approach | Trade-off |
|---|---|
| A. A secret code kept on the phone | Private, but works only on the same phone. |
| B. Reference number plus phone number | Works on any phone, but sequential numbers plus a known phone number let strangers read an aduan. |
| C. No tracking; the officer phones back | Simplest, but the sender sees nothing in the app. |
| **D. Ticket number (chosen by the owner)** | Works on any phone. Safe only if the ticket number cannot be guessed (below). |

## Design

### The ticket number *(Claude's call)*

- Format `AD-2026-7K3QX9MP`: the year, then 8 random characters from an alphabet without
  look-alikes (`23456789ABCDEFGHJKMNPQRSTUVWXYZ`, 31 characters, about 850 billion
  combinations per year). The review found 6 characters could be guessed in about a day of
  automated tries, so it is 8.
- Random, not sequential, so knowing one ticket tells nothing about another.
- Lookups are case-insensitive and ignore spaces and dashes the user types.
- The app shows the ticket after sending, with a copy button, and keeps a list of tickets
  sent from that phone ("Aduan saya") so the sender does not have to write it down.

### Data

`complaints`

- `id uuid`, `ticket text unique`, `created_at`, `updated_at`.
- `club_id uuid null`: the club that sent it (club login), or the club a public sender
  picked (optional).
- `from_club boolean`: true when sent from a club login.
- `sender_name text` (required, 2–80 chars), `sender_phone text` (required for the public,
  optional for a club; Malaysian or international digits, 8–15).
- `title text` (3–120), `body text` (10–2000).
- `status text`: `baru` | `siasatan` | `menunggu` | `selesai`, default `baru`.
- `upload_code text`: a 32-hex secret returned once to the sender, used only to attach
  files right after sending.
- `closed_at timestamptz`: set when the status becomes `selesai`, cleared if reopened.

`complaint_files`: `complaint_id`, `path`, `name`, `size`, `created_at`. At most 3 per
aduan.

`complaint_replies`: `id`, `complaint_id`, `body text` (1–2000), `author_member_id`,
`created_at`. Officers only write; replies cannot be edited, an officer can delete their
own reply.

Storage: private bucket **`complaint_files`**, path `<complaint_id>/<upload_code>-<file>`.
JPEG, PNG, WebP or PDF, at most 3 MB each (the app compresses photos). The retention job
also sweeps files left behind by a deleted aduan.

### Who sees what (enforced in the database)

| Who | Sees |
|---|---|
| Officers (`complaints.manage`) | Every aduan, every field, attachments, replies. |
| The club that sent it | Its own aduan (status, title, body, replies, its attachments). Not aduan where a public sender only *named* the club. |
| Anyone with the ticket | Ticket, title, status, dates and the replies. **Not** the name, phone, body or attachments, so a leaked ticket shows little personal data. |
| Everyone else | Nothing. |

### Calls

Public and clubs:

- `submit_complaint(p_sender_name, p_sender_phone, p_title, p_body, p_club_id)`
  → `{ok, complaint_id, ticket, upload_code}`. A club login fills `club_id` and
  `from_club` itself and ignores `p_club_id`.
- Upload files to `complaint_files`, then `attach_complaint_file(p_complaint_id,
  p_upload_code, p_path)`. Allowed while the aduan is `baru` and has fewer than 3 files.
- `complaint_status(p_ticket)` → the public view above, or `not_found`.
- `my_club_complaints()` → a club's own aduan with replies.

Officers:

- Read `complaints`, `complaint_files`, `complaint_replies` directly (RLS).
- `reply_complaint(p_complaint_id, p_body)`.
- `set_complaint_status(p_complaint_id, p_status)`. Any stage can move to any other.
- Signed URLs for attachments.

### Spam limits *(Claude's call)*

- At most 3 aduan a day per phone number, and 5 a day per club login.
- At most 30 public aduan a day in total; past that, `submit_complaint` returns
  `busy` and the app asks the sender to phone BBSA. This caps the damage of a flood.
- Officers can delete an aduan (spam), which also deletes its files and replies.
- Known trade-off: one person changing phone numbers can use up the 30 public aduan of a
  day; clubs and phone calls still work. Accepted, since there is no CAPTCHA.

### Notifications (existing in-app bell)

- New aduan → every officer: "Aduan baharu", body "<ticket> · <title>",
  `link_type 'complaint'`. Throttled to one notice per 10 minutes when many arrive.
- Reply or status change on a club's aduan → that club: "Aduan <ticket> dikemas kini".
- Public senders get no notice; they check by ticket.

### Retention

- The `retention` job deletes an aduan, its replies and its files **1 year after it is
  closed** (`closed_at`).
- Aduan never closed are kept; the officer dashboard shows how many are open.

### Audit

Status changes, replies and deletions go to the audit log. The phone number,
`upload_code`, title and all text are left out, so nothing personal outlives retention.

### App (Codex)

- **Home:** the Yuran Keahlian tile becomes **Aduan** (`Icons.report_problem` style,
  BM "Aduan", EN "Complaints"). It opens:
  - for officers: **Pengurusan Aduan**, the mockup screen (status tabs with counts,
    search by ticket, name, club or title, cards that expand to the full aduan, reply box,
    status picker with save);
  - for clubs and the public: **Aduan**, with "Hantar aduan baharu", "Semak tiket" and
    "Aduan saya" (a club's own list from the server; the public's tickets kept on the
    phone).
- **Send form:** name, phone, club (optional for the public, fixed for a club), title,
  description, up to 3 photos or PDFs. Show the ticket after sending.
- **Officer dashboard:** a count of open aduan, opening Pengurusan Aduan.
- The bell opens the aduan from a `complaint` notice.
- Version bump and BM/EN strings in `l10n.dart`.

## Left to the builder

- The exact error codes and their BM/EN messages (documented in the contract).
- Image compression before upload: reuse the receipt upload code.
- Layout details within the v0.3.2 look; buttons, text and fields aligned.
