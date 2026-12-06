# BBSA

BBSA Connect is the member app for the Bintulu Boules Sport Association. Check your
membership status, show your digital member card and keep up with pétanque events
in Bintulu.

- **App:** Flutter (Android and iOS), Bahasa Melayu and English.
- **Backend:** Supabase (Postgres, Auth, Storage, Edge Functions).

## Repository layout

| Path | What it is |
|------|------------|
| `bbsa_connect/` | The Flutter app |
| `bbsa_connect/lib/` | App code: `screens/`, `data/` (Supabase repository, models), `core/` (theme, translations in `l10n.dart`, formatting) |
| `bbsa_connect/supabase/migrations/` | Database schema, security rules (RLS) and storage setup, applied in order |
| `bbsa_connect/supabase/functions/` | Edge Functions: `login`, `reset-password`, `payments`, `members-admin` |
| `bbsa_connect/supabase/tests/test_data.sql` | Throwaway test accounts for the **local** database only |
| `bbsa_connect/tool/` | `e2e_supabase.ps1` (backend checks), `make_icons.py` (app icons) |
| `design/` | Original mockup, screenshot comparisons, store icons |
| `instuction.md` | Original app brief |
| `ENVIRONMENT.md` | How the original Windows machine was set up |

## Set up a development machine

1. Install [Flutter](https://docs.flutter.dev/get-started/install) (stable),
   [Docker Desktop](https://www.docker.com/products/docker-desktop/),
   the [Supabase CLI](https://supabase.com/docs/guides/local-development/cli/getting-started)
   and Android Studio (for Android builds). iOS builds need a Mac with Xcode.
2. Clone and fetch packages:
   ```sh
   git clone https://github.com/droidseek-hub/BBSA.git
   cd BBSA/bbsa_connect
   flutter pub get
   ```

On Windows, keep the Flutter SDK and Android SDK in paths **without spaces**
(for example `C:\src\flutter`). See `ENVIRONMENT.md`.

## Run against a local backend (safe for testing)

```sh
cd bbsa_connect
supabase start              # local Postgres, Auth, Storage (needs Docker)
supabase functions serve    # in a second terminal
flutter run -d chrome \
  --dart-define=SUPABASE_URL=http://127.0.0.1:54321 \
  --dart-define=SUPABASE_KEY=<publishable key printed by supabase start>
```

Backend checks (Windows PowerShell). **This wipes the local database** and loads
the test accounts from `supabase/tests/test_data.sql` (password `ujian1234`):

```powershell
powershell -File tool\e2e_supabase.ps1
```

## Run or build against the live project

The live Supabase project is **BBSA DATABASE** (`xafcytnfmjokoirtidvq`). The app's
default URL already points at it; pass the project's publishable key
(Supabase Dashboard → Project Settings → API Keys, the `sb_publishable_...` key):

```sh
flutter run --dart-define=SUPABASE_KEY=sb_publishable_...
flutter build apk --release --dart-define=SUPABASE_KEY=sb_publishable_...
```

The built APK is in `build/app/outputs/flutter-apk/app-release.apk`. Share builds
as GitHub Releases rather than committing them. Play Store and App Store uploads
need a release signing key, which must never be committed.

## Changing the backend

1. Add a new file in `bbsa_connect/supabase/migrations/` (never edit one that is
   already live), test it locally with `supabase db reset` and the e2e script.
2. Deploy, from `bbsa_connect/` after `supabase login` and `supabase link`:
   ```sh
   supabase db push --remote
   supabase functions deploy <name> --no-verify-jwt
   ```
   Functions check the caller themselves, so they are deployed with `--no-verify-jwt`.

**Never commit secret keys** (`sb_secret_...`, service role keys) or `.env` files.
Only the publishable key belongs in the app.

## Roles

| Role | Can do |
|------|--------|
| `member` | Use the app |
| `official` | Also scan and verify member cards |
| `committee` (AJK) | Also manage tournaments, results, gallery; register ordinary members |
| `admin` | Everything, including giving or removing roles |

Admins manage roles in the app: side menu → **Pentadbir** → **Pentadbir & Ahli**.
The database enforces the same rules, and the last admin cannot be removed.

## Contributing

1. Create a branch: `git checkout -b feature/short-name`.
2. Make the change; run `flutter analyze` (must report no issues) and, for
   backend changes, the e2e script.
3. Push the branch and open a pull request into `main`.
