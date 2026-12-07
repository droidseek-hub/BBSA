# BBSA Connect: purpose and working rules (Claude and Codex read this first)

## What the app is for

BBSA Connect is the official app of the **Bintulu Boules Sport Association (BBSA)**. It is
used to:

1. **Run tournaments.** Members see upcoming tournaments, register, and see finished
   tournaments and their results.
2. **Manage members.** New people apply, the committee approves them, and members get a
   digital card with a QR code.
3. **Manage membership fees.** Members see their fee status and payment history. The
   treasurer records and checks payments.
4. **Show player rankings.** The best players are listed in separate tables for men and
   women, built from confirmed tournament results.
5. **Share news.** The app has announcements and notifications.
6. **Share the gallery.** Photos from each tournament are kept here. **Only members can
   view and download them.**

Users are BBSA members in Bintulu, Sarawak. The UI is in Bahasa Melayu first, with
English as the second language.

## Owner decisions (2026-12-07)

| Topic | Decision |
|---|---|
| Fee | RM50 a year. Membership runs to 31 December, which is the current renewal rule in the DB. |
| Paying | Cash, or bank transfer with a receipt photo. The Bendahari confirms each payment. No online payment gateway. |
| New members | The first fee is paid **after** approval. |
| Gallery | Any approved member can view and download, even with expired fees. Non-members see nothing. |
| Rankings | Men's and women's tables, showing the top 10 only. Points reset every year. No veteran or junior categories. |
| Tournaments | Any format: singles, doubles, triples, or a team size the committee sets. Members only. No entry fees in the app. |
| Meeting minutes and letters | Kept outside the app. |
| Positions | One position per person. No fixed term in the app. |
| `official` role | Keep it, for referees and QR checks at events. |
| Platform | Android only for now. Each release goes to GitHub Releases as `BBSA.apk`. |

## Positions in the association (from BBSA)

| Position | Duty (as given by BBSA) |
|---|---|
| Pengerusi | Leads the association, chairs meetings, oversees administration. |
| Timbalan Pengerusi | Assists the chairman and acts as chairman when needed. |
| Setiausaha | Correspondence, member records, meeting minutes, official documents. |
| Penolong Setiausaha | Assists the secretary and takes over when needed. |
| Bendahari | Finances: receives and records payments, prepares financial statements and reports. |
| Penolong Bendahari | Assists the treasurer with finances and payment records. |
| AJK (Exco) | Helps run programmes, tournaments, activities and association decisions. |
| Pemeriksa Kira-kira | Checks and audits the financial records under the constitution. |

The owner's own summary:

- **Pengerusi:** can do anything.
- **Timbalan:** like the Pengerusi, but with some limits. These are to be decided.
- **Bendahari:** fees and transactions.
- **Setiausaha:** upcoming tournaments, and uploading tournament photos.
- **AJK:** working committee.

## Permissions (approved by the owner 2026-12-07)

Built in migration `20261208000000`. The app contract is `bbsa_connect/supabase/ROLES_FEES_API.md`. Your account (`role = admin`) is the system administrator, separate from the positions. Bank transfers are approved by the Bendahari or someone senior (Timbalan, Pengerusi).

Legend: **Y** = can, **R** = read only, **–** = no, **A** = only while acting for the
holder.

| Capability | Pengerusi | Timbalan | Setiausaha | Pen. Setiausaha | Bendahari | Pen. Bendahari | AJK | Pemeriksa |
|---|---|---|---|---|---|---|---|---|
| Approve / reject applications | Y | Y | Y | Y | – | – | – | – |
| Edit member details | Y | Y | Y | Y | R | R | – | R |
| Assign positions and roles | Y | – | – | – | – | – | – | – |
| Fee amounts and categories | Y | A | – | – | Y | – | – | R |
| Record a payment | Y | Y | – | – | Y | Y | – | R |
| Void or refund a payment | Y | – | – | – | Y | – | – | R |
| Financial reports and export | Y | Y | – | – | Y | Y | – | Y |
| Create and edit tournaments | Y | Y | Y | Y | – | – | Y | – |
| Enter results (draft) | Y | Y | Y | Y | – | – | Y | – |
| Publish results (moves rankings) | Y | Y | Y | – | – | – | – | – |
| Ranking adjustments | Y | – | – | – | – | – | – | – |
| Announcements and notifications | Y | Y | Y | Y | – | – | – | – |
| Gallery upload | Y | Y | Y | Y | – | – | Y | – |
| Gallery delete | Y | Y | Y | – | – | – | – | – |
| AJK page and contacts | Y | Y | Y | Y | – | – | – | – |
| Audit log | Y | R | – | – | R | – | – | R |
| Scan member QR card | Y | Y | Y | Y | Y | Y | Y | – |

## Current system: as built, December 2026

- **Roles.** The database has `member`, `official`, `committee` and `admin`. Almost every
  rule checks `is_committee()`, which allows committee and admin. Positions above are
  not modelled yet.
- **Gallery.** Albums and photos can be read by everyone, logged out included, and the
  `gallery` storage bucket is public. This does not meet the "members only" requirement.
- **Applications.** These follow `bbsa_connect/supabase/REGISTRATION_API.md`.
- From v0.3, positions, permissions, manual fee payments, the members-only gallery, yearly top-10 rankings and the change log follow `bbsa_connect/supabase/ROLES_FEES_API.md`.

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
