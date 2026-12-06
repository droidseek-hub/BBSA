# BSSA Development Environment

Set up 2026-12-06 on Windows 11 Pro (AMD64).

## Installed

| Tool | Version | Location | How installed |
|------|---------|----------|---------------|
| Flutter SDK (stable) | 3.50.2 | `C:\src\flutter` | `git clone https://github.com/flutter/flutter.git -b stable --depth 1` |
| Dart | 3.14.2 | bundled with Flutter | — |
| Supabase CLI | 3.5.0 | `C:\src\supabase\supabase.exe` | GitHub release zip, SHA256 verified against `checksums.txt` |
| Claude skill: qr-code-generator | — | `%USERPROFILE%\.claude\skills\qr-code-generator` | from `qr-code-generator.skill` in this folder |
| Python package `qrcode[pil]` | latest | Python 3.9 user site-packages | `python -m pip install --user "qrcode[pil]"` |

Already present: Git, Node.js/npm, Python 3.9.13, Chrome, winget.

Flutter lives outside the user folder because the user path contains a space,
which Flutter does not support.

## PATH (user)

Appended to the user `Path` variable:

- `C:\src\flutter\bin`
- `C:\src\supabase`

Open a new terminal after setup so the new PATH is picked up.

Flutter analytics disabled (`flutter --disable-analytics`).

| Docker Desktop | 4.101.0 (engine 29.10.1) | `C:\Program Files\Docker\Docker` | winget; Docker Subscription Service Agreement accepted by the user |
| Android Studio | 2026.2.2.11 | `C:\Program Files\Android\Android Studio` | winget |
| Android SDK (platform 36, build-tools, platform-tools, cmdline-tools) | 36.1.0 | `%LOCALAPPDATA%\Android\Sdk` | sdkmanager; SDK licenses accepted by the user |

### Android SDK path workaround

The SDK lives under the user folder, whose name contains a space. Flutter
refuses that path, so a junction points to it:

- `C:\src\android-sdk` -> `%LOCALAPPDATA%\Android\Sdk`
- `flutter config --android-sdk C:\src\android-sdk`
- `flutter config --jdk-dir "C:\Program Files\Android\Android Studio\jbr"`

`sdkmanager` itself needs these in the shell before it will run:

```powershell
$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
$env:JAVA_TOOL_OPTIONS = '-Djdk.net.unixdomain.tmpdir=C:\src\tmp -Djava.io.tmpdir=C:\src\tmp'
```

## `flutter doctor` status

- [OK] Flutter, Windows version, Android toolchain, Chrome (web), network
- [MISSING] Visual Studio "Desktop development with C++" — only needed for Windows desktop apps
- iOS: cannot be built on Windows. Build `bbsa_connect/ios` on a Mac with Xcode.

## Supabase notes

- Cloud project: `supabase login`, then `supabase link --project-ref <ref>` inside the project.
- Local stack: start Docker Desktop, then in `bbsa_connect`: `supabase start`,
  `supabase db reset` (schema + seed), `supabase functions serve`.
- Local URLs: API `http://127.0.0.1:54321`, Studio `http://127.0.0.1:54323`, Mailpit (reset emails) `http://127.0.0.1:54324`.
- If `docker` is not found in a terminal, add `C:\Program Files\Docker\Docker\resources\bin` to PATH.

## Live project

- Supabase project **BBSA DATABASE**, ref `xafcytnfmjokoirtidvq`, region ap-southeast-1 (Singapore). `bbsa_connect` is linked to it.
- Deployed 6 Dec 2026: 3 migrations (schema, default fee/points settings, gallery bucket) and the
  functions `login`, `reset-password`, `payments` (deployed with `--no-verify-jwt`).
- Secrets: `PAYMENT_PROVIDER=disabled` (no gateway yet), `PAYMENT_WEBHOOK_SECRET` (random), `RESET_REDIRECT_URL=my.bbsa.bbsaconnect://reset`.
- Update the live database: `supabase db push --remote` (applies new migrations only, never the seed).
- Build the Android app (the URL defaults to the live project; the key is the project's *publishable* key from Project Settings → API Keys):

```powershell
flutter build apk --release --dart-define=SUPABASE_KEY=<publishable key>
```

## Updating

```powershell
flutter upgrade
```

Supabase CLI: download the newer `supabase_<ver>_windows_amd64.zip` from
https://github.com/supabase/cli/releases and replace `C:\src\supabase\supabase.exe`.
