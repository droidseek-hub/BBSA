# BBSA Connect: mockup fidelity and acceptance report

> **Update 6 Dec 2026:** demo mode and all sample data (including member
> BBSA-0001 Ahmad Yani bin Malek) were removed at BBSA's request. The app now
> always uses the live backend and starts empty. The comparisons below were made
> before that, with the mockup's sample data.

Date: 6 Dec 2026. Reference: `design/mockup.jpg`. App: `bbsa_connect` (Flutter 3.50.2).

## Status: close match, NOT a signed-off 100% match

The layouts match the mockup to within a few pixels on every depicted screen.
The app cannot claim a 100% match yet because the original brand assets and
fonts were not supplied (see "Missing source assets").

## How the comparison was made

- Baseline viewport: 390 x 945 logical px. This is the phone-screen aspect
  ratio of the mockup crops.
- Build: `flutter build web --release --dart-define=SIM_INSETS=true`. This
  flag simulates a 47 px status bar and a 34 px home indicator so the content
  sits where it does inside the mockup's phone frame.
- Data: the built-in demo data, which copies the mockup's content.
- Tool: `bbsa_connect/tool/compare.py <screenshot> <screen> <out.png>` makes a
  three-panel sheet: mockup crop | app | 50% overlay.
- Sheets: `design/compare/{login,home,profil,kad,kejohanan,ranking,yuran,pengumuman}.png`

## Per-screen result

| Screen | Result | Remaining differences |
| --- | --- | --- |
| Log In | Match within ~3 px | Logo and wordmark are crops of the mockup (low resolution). |
| Home | Match within ~4 px | Hero art is a mockup crop: soft, with a darker band in the top ~30 px. Tile icons are Material icons and differ slightly in shape from the mockup glyphs. |
| Profil Ahli | Match within ~3 px | QR is a real scannable code, so its pattern differs from the mockup's decorative QR. The camera badge icon differs slightly. |
| Kad Ahli Digital | Match within ~3 px | The card header artwork is a mockup crop with a re-drawn "KAD AHLI" text layer. The small subtitle under KAD AHLI is cleaner than in the mockup. |
| Kejohanan | Match within ~5 px | Line breaks follow real text measurement. The mockup breaks lines inconsistently: card 1 fits "Kejohanan Persahabatan" (~230 px), but card 2 wraps "DUN" early. The app matches cards 1 and 3; card 2 puts "DUN" on line 2. |
| Ranking Pemain | Match within ~3 px | Medal circles are flat colour plus a glow. The mockup medals have an embossed texture. |
| Yuran Keahlian | Match within ~4 px | None notable. |
| Pengumuman | Match | The mockup shows it only as a section of the Yuran screen. As a standalone screen the app adds a back arrow above the title. Card sizes and spacing match. |

Fonts: the mockup's typeface looks like Roboto. The app uses Roboto through
`google_fonts`, which downloads the font at runtime. If BBSA has a
different brand font, it must be supplied and bundled.

## Missing source assets (needed before a 100% sign-off)

Every image in the app is currently cropped out of the mockup JPEG
(`bbsa_connect/tool/extract_assets.py`). Please supply originals:

1. BBSA logo: vector (SVG or PDF) or PNG of at least 1024 px with a transparent background.
2. Home hero artwork: the boules photo with the red glow, at least 1290 px wide.
3. Digital card header artwork: the red brush strokes, without the text.
4. Featured tournament artwork and the three tournament photos.
5. The brand font files, if not Roboto.
6. Real member photos. The demo photo is the mockup's model.

## Placeholder content to replace

- AJK BBSA (committee) list and Hubungi Kami contacts are SAMPLE data in
  `supabase/seed.sql` and the demo repository.
- Payment gateway: only a sandbox is built in. It lets testers pick
  success, pending or failed. BBSA must choose a gateway (e.g. ToyyibPay,
  Billplz) and set `PAYMENT_PROVIDER`, `PAYMENT_WEBHOOK_SECRET` and the
  gateway keys in `supabase/functions/payments`. Webhooks are refused while no
  secret is set.
- Annual fee is RM50 (`fee_settings`). Renewal rule implemented: a membership
  runs to 31 Dec. Paying while active extends it to 31 Dec of the next year.
  Paying while expired covers the current year. BBSA should confirm this rule.
- Ranking points rules (`points_rules`) are placeholders. BBSA should confirm
  its scoring.

## Acceptance checks

| # | Check | Result |
| --- | --- | --- |
| 1 | Overlay comparison of each depicted screen | Done; see the table above and `design/compare/`. |
| 2 | Navigation and primary flows | All 8 Home tiles, 4 bottom tabs, back arrows, bell, drawer, "Lihat Semua" and the featured card were tried in the browser. Backend flows: `tool/e2e_supabase.ps1` passes 32 of 32 checks. They cover login by member no and phone; wrong-password and unknown-member errors; RLS; registration with duplicate, team-size and closed-event refusals; published results; rankings; payment failed, pending, retry and success; idempotent confirm; the renewal rule; webhook secret; QR verification for officials only; and the password reset identity check. |
| 3 | Status consistent after renewal | Verified in the UI against the local backend. After a successful payment, Fees, Profil and Kad all show the new expiry (31 Dec 2028). |
| 4 | Alternate viewports | 390x945 (baseline), 375x812 and 430x932 checked. Home scrolls, so all tiles stay reachable on short screens. |
| 5 | Missing assets and fonts recorded | Yes, above. |

## Platforms

- Android: release APK builds on this PC (`flutter build apk --release`).
- iOS: the `ios/` project is included, but it can only be built and signed
  on a Mac with Xcode and an Apple Developer account.
- Web: builds and runs (used for the comparisons).
