# BBSA Connect — App Build Instructions

## Visual requirement

Match the uploaded BBSA Connect mockup 100% for every screen and component it depicts. Use the reference as the visual acceptance baseline. Build each phone screen independently and compare screenshots at the same viewport, scale, and data state. The device frames and collage arrangement belong to the reference presentation. The app should render the content inside each device.

Preserve the red, black, and white palette, typography, text casing, imagery, icons, spacing, corner radii, shadows, separators, proportions, and alignment. Preserve the Malay UI labels and the English labels already present in the reference. These instructions are in English. Use the supplied BBSA logo, fonts, and artwork whenever available. Record any missing source assets or unresolved visual differences before signing off.

## Screens and navigation

| Screen | Required reference details and navigation |
| --- | --- |
| Home | Keep the hamburger and notification bell, BBSA hero artwork and slogan, featured **Kejohanan Akan Datang** card, **Lihat Semua**, and the eight shortcut tiles in the reference order. The bottom tabs are **Home**, **Kejohanan**, **Ranking**, and **Profil**. |
| Log In | Keep the BBSA branding, **No. Ahli / No. Telefon** and **Kata Laluan** fields, visibility icon, red **Log Masuk** button, **Lupa kata laluan?** link, **atau** divider, and white **Daftar Ahli Baharu** button. |
| Profil Ahli | Keep the back arrow, centered title, white member panel, photo and camera icon, name, member number, active indicator, contact and membership rows, and QR code. Open it via **Keahlian** or **Profil**. |
| Kad Ahli Digital | Keep the branded red and black top artwork, white body, photo, name, member number, category, red **AKTIF** badge, QR code, and validity date. Make the card reachable from the membership area using a reference-compatible navigation route. |
| Kejohanan | Keep **Akan Datang** and **Telah Selesai** tabs. Match the thumbnails, event title and metadata, right arrows, and red **Daftar Sekarang** buttons. The featured Home card opens its event and **Lihat Semua** opens the list. |
| Ranking Pemain | Keep **Lelaki** and **Wanita** tabs, rank, player and points columns, row separators, and medal styling for the top three. The bottom **Ranking** tab and Home shortcut open this screen. |
| Yuran Keahlian | Keep the white status panel, green check, active status and validity date, red **Pembayaran** button, and dark **Rekod Pembayaran** list with dates, amounts, and status icons. |
| Pengumuman | Keep the compact dark list, **Lihat Semua**, red megaphone icons, dates, and chevrons. Tapping an item opens its details. |

Home shortcut order from left to right, top to bottom is **Keahlian**, **Kejohanan**, **Ranking Pemain**, **Yuran Keahlian**, **Pengumuman**, **Galeri**, **AJK BBSA**, and **Hubungi Kami**.

## Functional flows

The following behavior fleshes out the mockup. Use the same visual system for screens and states the reference leaves unspecified.

- **Account access.** Sign in using a member number or phone number plus password. Open Home on success and show feedback with a retry on failure. **Daftar Ahli Baharu** opens the application form and shows the submission status. Apply committee approval if required by BBSA. **Lupa kata laluan?** opens the identity verification and password reset flow.
- **Membership.** Show the authenticated member’s profile and digital card. Use the same membership record for status and validity across profile, card, and fees. If QR verification is enabled, an authorized official scans the card to retrieve the current membership status.
- **Tournaments.** Open event details, check whether registration is open and verify eligibility and capacity under the event rules. Accept individual or team entries according to the event format. Show the registration result. Under **Telah Selesai**, show published results when available.
- **Rankings.** Show the selected division and rank players by BBSA’s scoring rules. Update competition-derived points after the authorized committee publishes confirmed results.
- **Membership fees.** Show membership validity and payment history. Start payment from **Pembayaran**. Show successful, pending, or failed outcomes. Record confirmed transactions once and apply BBSA’s renewal rules. Offer retry for failed payments.
- **Association information.** The bell opens notifications and each notification opens its related content. **Galeri** opens albums and photos. **AJK BBSA** lists committee members and roles. **Hubungi Kami** displays the official contact channels.

## Acceptance checks

1. Capture each depicted screen or component at a comparable reference viewport and state. Overlay it on the corresponding crop of the mockup. Compare alignment, dimensions, content, colors, fonts, images, icons, and selected states.
2. Confirm all visible actions and navigation routes work, including back navigation and bottom tabs. Verify all primary flows with valid inputs and their relevant error, empty, or pending states.
3. Verify that profile, digital card, and fees show consistent membership status after a confirmed renewal.
4. Test alternate mobile viewport sizes and device safe areas while preserving the reference appearance at the baseline viewport.
5. Treat 100% visual fidelity as the acceptance target. Resolve discrepancies and confirm missing brand assets or fonts before claiming a match.

