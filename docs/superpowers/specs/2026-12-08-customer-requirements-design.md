# BBSA Connect v0.4: customer requirements (clubs, public access, categories)

Date: 2026-12-08. Status: draft for the owner's approval.

## Intent

The customer (BBSA) gave new requirements on 2026-12-08. They replace the owner decisions
of 2026-12-07, which came from a misunderstanding of the brief.

- BBSA's members are **affiliated clubs** (Kelab gabungan) in Bintulu, not individual
  people.
- The public uses the app **without logging in** to:
  - see tournaments;
  - register for tournaments;
  - see Takwim;
  - view and download gallery photos.
- Only the 4 main officers edit anything.

The customer's word wins wherever it clashes with what v0.3 built.

## Goals

1. **Clubs.** A club, usually 2 people, joins BBSA in person at the office.
   - If the officers approve the club, they create **one login for the club**.
   - The club pays **RM60 a year**.
   - An officer can **terminate** a club that does not pay.
2. **Public, no login.**
   - View upcoming tournaments, and register a team for one.
   - View Takwim.
   - View albums per finished tournament, and download photos one at a time or in bulk.
3. **Tournament categories.** Each tournament has exactly one category.

   | Category | Players | Rule |
   |---|---|---|
   | Beregu | 2 | none |
   | Triple | 3 | none |
   | Triple mix | 3 | 2 men + 1 woman, or 2 women + 1 man |
   | Veteran | 2 | both 45+ |
   | Triple veteran | 3 | all 45+ |
   | Veteran mix | 3 | exactly 1 player 45+; the other 2 under 45 |
   | Wanita | 2 | both women |

   **Age rule (owner's choice):** a player is 45+ if they turn 45 at any point in the
   tournament's year. That is, `tournament year - birth year >= 45`.
4. **Takwim.**
   - Finished tournaments and their winners.
   - The booked dates of upcoming tournaments.
5. **Gallery expiry.** Albums and their photos are deleted automatically 1 year after the
   event date, to save storage.
6. **Officers.** Only 4 positions exist, and each has full access:
   - Pengerusi (President);
   - Timbalan Pengerusi;
   - Setiausaha;
   - Bendahari.

   These 4 can create accounts for incoming officers and assign them a position (handover).
   The system `admin` account stays.

## Non-goals

These are removed or not built:

- The in-app membership application form. Applications are walk-in only, on paper.
- Individual person memberships. Personal QR cards for people are replaced by the club
  card.
- **Rankings.** The owner chose to remove them. Takwim shows the winners instead.
- These positions are removed: Penolong Setiausaha, Penolong Bendahari, AJK and Pemeriksa
  Kira-kira.
- The per-position permission matrix: all 4 positions have the same full access.
- An online payment gateway. It stays manual: QR or transfer, then a receipt, then the
  Bendahari confirms.
- iOS and the Play Store.

## Anti-goals

The build fails if any of these happen, even if it works otherwise:

- IC numbers of public registrants become visible to the public, or to club logins.
- Anyone without an officer login can change tournaments, results, the gallery, fees or
  clubs.
- The v0.3.4 interface style changes. Keep the v0.3.2 look; new screens copy it.
- The owner's bank details or QR are put in the repo.

## Approaches

| | Approach | Trade-off |
|---|---|---|
| **A (chosen by the owner)** | A new `clubs` table holds the fee status and the expiry. Each club has one login. Officers stay as person accounts. Public tournament entries go in their own tables, with no account. | Clean separation of clubs, officers and public players. More migration work. |
| B (rejected) | Reuse `members` rows as clubs. | Less work, but people and clubs are mixed in one table, which makes every rule and screen messier. |

## Design (what was decided)

### Accounts

- **Officer:** a `members` row with `user_id` and a `position`.
  - The position is one of the 4, with one person per position.
  - Officers have every permission. `admin` also has every permission.
- **Club:** a `clubs` row with its own `user_id`.
  - A club login can see its own club, its card, its fee status and payment history, and
    can upload a payment receipt.
  - It can register for tournaments like the public can.
- **Public:** no account.

### Clubs table

Columns:

- `club_no`, for example `BBSA-K001`;
- `name`;
- the area, Bintulu only;
- 2 contact persons, each with a name and a phone;
- `user_id`;
- `joined_on`, `expires_on`;
- `status`, one of `active` or `terminated`;
- `terminated_at`, `terminated_by`, `terminate_reason`.

Status shown in the app:

| Shown | When |
|---|---|
| Aktif | `expires_on >= today` and not terminated |
| Tamat | expired, unpaid |
| Ditamatkan | terminated by an officer |

Renewal works as today: membership runs to 31 December.

- Paying while active extends to 31 December of the next year.
- Paying while expired covers the current year.

**Fee:** set `fee_settings.annual_fee` to 60.00. `payments` gets a `club_id` in place of
`member_id`. The Bendahari confirms payments, as in v0.3.2, and the trigger that notifies
the treasurer is kept.

### Joining

1. The club walks in and the officers approve it on paper.
2. An officer opens **Daftar Kelab** in the app and enters the club details.
3. The app creates the club and its login, using the members-admin function, extended or as
   a sibling.
4. The officer gives the club its login in person.
5. The club logs in and pays RM60.

### Termination

- An officer terminates a club with a reason. The club's login then sees "Ditamatkan" and
  cannot pay.
- An officer can reinstate the club.

### Tournaments

- Each tournament gets a `category` from the 7 above. This replaces `format`, `team_size`
  and `gender` as the rule source; the team size follows from the category.
- The "members only" rule is removed.

**Public registration** uses an anonymous RPC `register_entry`:

- Input:
  - a team name;
  - a contact phone;
  - for each player, the full name and an ID.
- **Foreign players can register.** BBSA holds international tournaments, with players
  and clubs from Brunei, Thailand and Indonesia. Each player gives one of these:
  - **MyKad:** a 12-digit IC number. The RPC works out:
    - **Birth year:** the first two digits YY. If YY is greater than the current
      two-digit year, the year is 19YY; otherwise it is 20YY.
    - **Gender:** the last digit; odd is a man, even is a woman.
  - **Other ID:** a passport or foreign ID number, the country, the gender (chosen) and
    the birth year (typed). The app cannot check these, so officers check the ID at the
    venue. The officer view marks these players "semak di tapak" (check on site).
- The RPC stores `id_type` (`mykad` or `other`), `id_no`, `country`, `birth_year` and
  `gender` for each player.
- It checks:
  - the category rule, using the age rule above;
  - that the team size is right;
  - that registration is open;
  - capacity;
  - that the same IC is not entered twice in the same tournament.
- It stores the entry in `tournament_entries` (the team, the contact phone, an optional
  `club_id` when a club login registers, and the status) and the players in
  `entry_players` (name, IC, birth year, gender).
- It returns the entry id and the result, with BM error codes.

**Who sees what:**

- The public sees only team names and player names.
- Officers see everything, can cancel entries, and can export the list.

The old `registrations` and `registration_members` tables are no longer used.

### Results and Takwim

- `tournament_results` stays. The officer enters places with entry labels, chosen from the
  entries.
- `member_ids` is no longer used for points.
- Publishing marks the tournament completed.
- **Takwim** is public, read-only:
  - completed tournaments with the top 3 places;
  - upcoming tournaments by date.

### Gallery

- Albums and photos can be read by the public.
- The `albums` bucket becomes publicly readable, so photos download without a login.
- Albums get an optional `tournament_id`, so the gallery can be grouped by finished
  tournament.
- **Expiry:** a scheduled job runs daily.
  - It deletes albums whose `event_date` is more than 1 year old.
  - It deletes their storage objects through the Storage API, using an Edge Function
    called by `pg_cron`/`pg_net` or by Supabase scheduled functions.
  - **ID retention (the owner's choice):** it clears `id_no` for players of tournaments
    that ended more than **30 days** ago. It keeps the name, country, birth year and
    gender, so Takwim and records still work.

### Rankings

The app removes the ranking screen. The ranking views and tables stay in the database,
unused. Dropping them is a later cleanup, once the owner confirms.

### Permissions

- `has_perm()` returns true for any of the 4 positions and for `admin`; everyone else gets
  false.
- Officers can assign any of the 4 positions.
- One person holds each position.
- The roles `member`, `official` and `committee` are no longer used for new accounts.

## Builder's calls

These are my decisions. The owner can override any of them.

- **Gender for MyKad holders.** It is taken from the IC's last digit, not chosen.
- **Anti-spam.** Public registration has:
  - a required contact phone;
  - a unique ID per tournament;
  - capacity limits;
  - officer cancellation.

  There is no CAPTCHA. The owner confirmed none is needed.
- **Club card.** The card shows the club name, `club_no`, both contact persons, the
  status and the expiry date, with a QR code. Officers scan the QR to check a club's
  status.
- **Announcements.** No change, and the in-app notifications stay. Clubs are notified
  when a payment is confirmed or rejected.
- **Club login.** Club logins use the existing login flow. The officer sets a temporary
  password, and the club changes it after its first login.
- **Club number.** It follows the format `BBSA-K###`.
- **Release.** This breaks v0.3.x apps, so it ships as **v0.4.0** together with the
  backend. Every live step needs the owner's approval.

## Open at deploy time (the owner's call)

- **Existing live person-member rows and v0.3 test data.** Keep them unused, or delete
  them? Decide at the time of `db push`.
- **Which existing accounts become the 4 officers.**

## Ownership

- **Claude:**
  - migrations;
  - RPCs;
  - the Edge Function and schedule;
  - the `CLUBS_API.md` contract;
  - e2e tests;
  - `AGENTS.md` updates.
- **Codex:** the Flutter app, built on the v0.3.4 interface.
