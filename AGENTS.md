# BBSA Connect: purpose and working rules (Claude and Codex read this first)

## What the app is for

BBSA Connect is the official app of the **Bintulu Boules Sport Association (BBSA)**. It is
used to:

1. **Run tournaments.** Anyone sees upcoming tournaments and registers a team without
   logging in. The app has 7 categories. **Takwim** shows booked dates and the winners of
   finished tournaments.
2. **Manage member clubs.** Affiliated clubs in Bintulu apply in person. The officers
   create one login per approved club. A club gets a digital card with a QR code.
3. **Manage club fees.** The fee is RM60 a year per club. Clubs see their status and
   payment history. Officers confirm payments, and terminate clubs that do not pay.
4. **Share news.** The app has announcements and notifications.
5. **Share the gallery.** Photos from each tournament are kept here. **Anyone** can view
   and download them. Albums are deleted automatically after 1 year.

Users are the public, BBSA's member clubs and its 4 officers, in Bintulu, Sarawak. The UI is in Bahasa Melayu first, with
English as the second language.

## Customer decisions (2026-12-08): these replace the owner decisions of 2026-12-07

BBSA (the customer) corrected the brief on 2026-12-08. Where the two clash, follow this
section. Design: `docs/superpowers/specs/2026-12-08-customer-requirements-design.md`.
App contract from v0.4: `bbsa_connect/supabase/CLUBS_API.md`.

| Topic | Decision |
|---|---|
| Members | BBSA's members are **affiliated clubs** (Kelab gabungan), in Bintulu only. A club is usually 2 people and has **one login**. |
| Joining | A club applies **in person** at the BBSA office, on paper. The officers screen it face to face. If approved, an officer creates the club's login in the app. There is no in-app application form. |
| Fee | **RM60 a year per club**, valid to 31 December. Paid by cash, bank transfer or DuitNow QR, with a receipt. An officer confirms each payment. No gateway. |
| Termination | An officer can terminate a club that does not pay, with a reason, and can reinstate it. |
| Public (no login) | Can see upcoming tournaments, **register a team**, see Takwim, and view and download the gallery one photo at a time or in bulk. |
| Tournament categories | Beregu (2), Triple (3), Triple mix (3: 2 men + 1 woman, or 2 women + 1 man), Veteran (2, both 45+), Triple veteran (3, all 45+), Veteran mix (3: exactly one 45+, the other two under 45), Wanita (2 women). |
| Age 45+ | A player counts as 45+ if they turn 45 **in the tournament's year**. |
| Player ID | Players register with a MyKad, which gives the age and gender, or with a passport or other ID: international tournaments have players from Brunei, Thailand and Indonesia. Officers check non-MyKad IDs at the venue. ID numbers are **deleted 30 days after the tournament**. The public sees names only. There is no CAPTCHA. |
| Takwim | Finished tournaments with their winners, plus the booked dates of upcoming tournaments. |
| Gallery | Public. Albums are deleted automatically **1 year after the event**, to save storage. |
| Rankings | **Removed.** |
| Officers | Only **Pengerusi, Timbalan Pengerusi, Setiausaha and Bendahari** log in to manage the app. Each has **full access**. They can create accounts for incoming officers and hand positions over. Penolong, AJK and Pemeriksa positions are removed. |
| Meeting minutes and letters | Kept outside the app. |
| Platform | Android only. Each release goes to GitHub Releases as `BBSA.apk`. |
| Interface | Keep the v0.3.2 look (v0.3.4). Buttons, text and fields must be aligned. |

## Positions (v0.4)

| Position | Access |
|---|---|
| Pengerusi | Full access |
| Timbalan Pengerusi | Full access |
| Setiausaha | Full access |
| Bendahari | Full access |

- Each position has one holder.
- The system `admin` account also has full access.
- The `official` role keeps only the QR check.
- Built in migration `20261209000000`.

## Current system: as built, December 2026 (v0.4 backend)

- **Clubs:** the `clubs` table, one login per club, RM60 fees in `payments.club_id`.
- **Public tournament entries:** `tournament_entries` and `entry_players`, registered
  with `register_entry` and listed with `public_entries`; plus `takwim`.
- **Gallery:** public. The `retention` function deletes albums after 1 year and player
  IDs after 30 days.
- **Club-hosted tournaments (v0.5):** a club asks approval by official letter
  (perlembagaan). An officer then enters the tournament with `host_club_id`. The host
  club sees entries and saves draft results. Tournaments can be cancelled. Clubs set
  their own logo (`set_my_club_logo`, `public_clubs()`). See `CLUBS_API.md` §9.
- **Older contracts:** `REGISTRATION_API.md` (closed) and `ROLES_FEES_API.md` (v0.3)
  are history. `CLUBS_API.md` is the current contract.

## Who does what

- **Claude** owns the backend: `bbsa_connect/supabase/` (migrations, functions, RLS)
  and API contracts. **Codex** owns the Flutter app under `bbsa_connect/lib`, `test` and
  platform folders.
- **Contracts.** Each backend change ships with a contract doc next to it, in the style
  of `REGISTRATION_API.md`. The other agent builds against that doc.
- **Live deploys** need the owner's explicit approval each time: database pushes,
  function deploys and releases. Never print secret or service-role keys.
- **Releases.** A backend change that breaks old app versions ships together with a new
  APK.
- **Git author:** `droidseek-hub <droidseek-hub@users.noreply.github.com>`. Never use the
  owner's real email.
