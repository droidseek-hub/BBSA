import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App languages. Malay is the reference language of the BBSA mockup.
enum Lang { ms, en }

class AppSettings extends ChangeNotifier {
  AppSettings(this._prefs)
      : _lang = Lang.values.asNameMap()[_prefs.getString(_key)] ?? Lang.ms,
        _chosen = _prefs.containsKey(_key);

  static const _key = 'lang';
  final SharedPreferences _prefs;
  Lang _lang;
  bool _chosen;

  Lang get lang => _lang;

  /// False until the user has picked a language on first launch.
  bool get languageChosen => _chosen;

  Future<void> setLang(Lang lang) async {
    _lang = lang;
    _chosen = true;
    await _prefs.setString(_key, lang.name);
    notifyListeners();
  }
}

extension L10nX on BuildContext {
  Lang get lang => watch<AppSettings>().lang;

  /// Translated string for [key]; `{name}` placeholders are filled from [args].
  String t(String key, [Map<String, Object> args = const {}]) {
    final lang = watch<AppSettings>().lang;
    var s = _strings[key]?[lang.index] ?? key;
    args.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
    return s;
  }

  /// Same as [t] but safe to call from callbacks (does not subscribe).
  String tr(String key, [Map<String, Object> args = const {}]) {
    final lang = read<AppSettings>().lang;
    var s = _strings[key]?[lang.index] ?? key;
    args.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
    return s;
  }
}

/// key: [Bahasa Melayu, English]
const Map<String, List<String>> _strings = {
  // general
  'retry': ['Cuba Lagi', 'Try Again'],
  'cancel': ['Batal', 'Cancel'],
  'close': ['Tutup', 'Close'],
  'done': ['Selesai', 'Done'],
  'see_all': ['Lihat Semua', 'See All'],
  'error_generic': ['Ralat berlaku. Sila cuba lagi.', 'Something went wrong. Please try again.'],
  'payments_disabled': ['Bayaran dalam talian belum tersedia. Sila bayar yuran kepada AJK BBSA.', 'Online payment is not available yet. Please pay the fee to the BBSA committee.'],
  'error_network': ['Tiada sambungan internet. Sila cuba lagi.', 'No internet connection. Please try again.'],
  'empty': ['Tiada rekod.', 'No records.'],
  'required': ['Wajib diisi', 'Required'],

  // language
  'choose_language': ['Pilih Bahasa', 'Choose Language'],
  'choose_language_hint': ['Anda boleh menukar bahasa kemudian melalui menu.', 'You can change the language later from the menu.'],
  'lang_ms': ['Bahasa Melayu', 'Bahasa Melayu'],
  'lang_en': ['English', 'English'],
  'continue': ['Teruskan', 'Continue'],
  'language': ['Bahasa / Language', 'Language / Bahasa'],

  // home
  'slogan': ['“Bersatu Dalam Sukan Boules”', '“United in the Sport of Boules”'],
  'upcoming_header': ['KEJOHANAN AKAN DATANG', 'UPCOMING TOURNAMENT'],
  'tile_keahlian': ['Keahlian', 'Membership'],
  'tile_kejohanan': ['Kejohanan', 'Tournaments'],
  'tile_ranking': ['Ranking\nPemain', 'Player\nRanking'],
  'tile_yuran': ['Yuran\nKeahlian', 'Membership\nFees'],
  'tile_pengumuman': ['Pengumuman', 'Notices'],
  'tile_galeri': ['Galeri', 'Gallery'],
  'tile_ajk': ['AJK BBSA', 'Committee'],
  'tile_hubungi': ['Hubungi\nKami', 'Contact\nUs'],
  'tab_home': ['Home', 'Home'],
  'tab_kejohanan': ['Kejohanan', 'Tournaments'],
  'tab_ranking': ['Ranking', 'Ranking'],
  'tab_profil': ['Profil', 'Profile'],
  'no_upcoming': ['Tiada kejohanan akan datang.', 'No upcoming tournaments.'],

  // login
  'id_hint': ['No. Ahli / No. Telefon', 'Member No. / Phone No.'],
  'password': ['Kata Laluan', 'Password'],
  'login': ['Log Masuk', 'Log In'],
  'forgot': ['Lupa kata laluan?', 'Forgot password?'],
  'or': ['atau', 'or'],
  'register_new': ['Daftar Ahli Baharu', 'Register New Member'],
  'login_failed': ['No. ahli / telefon atau kata laluan tidak sah.', 'Invalid member / phone number or password.'],
  'login_fill': ['Sila isi No. Ahli / No. Telefon dan Kata Laluan.', 'Please enter your Member / Phone No. and Password.'],

  // profile
  'profil_title': ['Profil Ahli', 'Member Profile'],
  'status_aktif': ['Ahli Aktif', 'Active Member'],
  'status_tamat': ['Keahlian Tamat', 'Membership Expired'],
  'status_tidak_aktif': ['Tidak Aktif', 'Inactive'],
  'f_phone': ['No. Telefon', 'Phone No.'],
  'f_email': ['E-mel', 'Email'],
  'f_joined': ['Tarikh Daftar', 'Joined'],
  'f_expires': ['Tarikh Tamat', 'Expiry Date'],
  'f_category': ['Kategori', 'Category'],
  'photo_updated': ['Gambar profil dikemas kini.', 'Profile photo updated.'],
  'tap_card': ['Ketik kod QR untuk Kad Ahli Digital', 'Tap the QR code for your Digital Card'],

  // digital card
  'card_title': ['Kad Ahli Digital', 'Digital Member Card'],
  'card_word1': ['KAD', 'MEMBER'],
  'card_word2': ['AHLI', 'CARD'],
  'badge_aktif': ['AKTIF', 'ACTIVE'],
  'badge_tamat': ['TAMAT', 'EXPIRED'],
  'badge_tidak_aktif': ['TIDAK AKTIF', 'INACTIVE'],
  'valid_until_card': ['Sah sehingga : {date}', 'Valid until : {date}'],

  // tournaments
  'kej_title': ['Kejohanan', 'Tournaments'],
  'akan_datang': ['Akan Datang', 'Upcoming'],
  'telah_selesai': ['Telah Selesai', 'Completed'],
  'daftar_sekarang': ['Daftar Sekarang', 'Register Now'],
  'lihat_keputusan': ['Lihat Keputusan', 'View Results'],
  'results_pending': ['Keputusan belum diterbitkan', 'Results not yet published'],
  'event_detail': ['Butiran Kejohanan', 'Tournament Details'],
  'f_date': ['Tarikh', 'Date'],
  'f_venue': ['Tempat', 'Venue'],
  'f_format': ['Format', 'Format'],
  'format_individu': ['Individu', 'Individual'],
  'format_beregu': ['Beregu ({n} pemain)', 'Team ({n} players)'],
  'f_capacity': ['Kuota', 'Capacity'],
  'capacity_value': ['{n} penyertaan', '{n} entries'],
  'unlimited': ['Tiada had', 'Unlimited'],
  'f_eligibility': ['Kelayakan', 'Eligibility'],
  'elig_active': ['Ahli aktif sahaja', 'Active members only'],
  'elig_all': ['Semua ahli', 'All members'],
  'elig_men': ['Lelaki', 'Men'],
  'elig_women': ['Wanita', 'Women'],
  'reg_open': ['Pendaftaran dibuka', 'Registration open'],
  'reg_closed': ['Pendaftaran ditutup', 'Registration closed'],
  'register_title': ['Pendaftaran Kejohanan', 'Tournament Registration'],
  'team_name': ['Nama Pasukan', 'Team Name'],
  'player_you': ['Pemain 1 (anda)', 'Player 1 (you)'],
  'teammate': ['No. Ahli Pemain {n}', 'Player {n} Member No.'],
  'confirm_register': ['Sahkan Pendaftaran', 'Confirm Registration'],
  'reg_success': ['Pendaftaran Berjaya', 'Registration Successful'],
  'reg_success_body': ['Penyertaan anda bagi {event} telah diterima.', 'Your entry for {event} has been received.'],
  'reg_failed': ['Pendaftaran Tidak Berjaya', 'Registration Unsuccessful'],
  'reg_closed_msg': ['Pendaftaran untuk kejohanan ini telah ditutup.', 'Registration for this tournament is closed.'],
  'reg_full': ['Kuota penyertaan telah penuh.', 'This tournament is full.'],
  'reg_inactive': ['Keahlian {no} tidak aktif. Sila perbaharui yuran.', 'Membership {no} is not active. Please renew the fee.'],
  'reg_gender': ['{no} tidak layak untuk kategori ini.', '{no} is not eligible for this category.'],
  'reg_already': ['{no} sudah berdaftar dalam kejohanan ini.', '{no} is already registered for this tournament.'],
  'reg_team_size': ['Format ini memerlukan {n} pemain.', 'This format needs {n} players.'],
  'reg_teammate_nf': ['No. ahli {no} tidak ditemui.', 'Member number {no} was not found.'],
  'reg_duplicate': ['{no} dimasukkan lebih daripada sekali.', '{no} was entered more than once.'],
  'results': ['Keputusan', 'Results'],
  'no_events': ['Tiada kejohanan.', 'No tournaments.'],

  // ranking
  'ranking_title': ['Ranking Pemain', 'Player Ranking'],
  'lelaki': ['Lelaki', 'Men'],
  'wanita': ['Wanita', 'Women'],
  'nama_pemain': ['Nama Pemain', 'Player Name'],
  'mata': ['Mata', 'Points'],

  // fees
  'yuran_title': ['Yuran Keahlian', 'Membership Fees'],
  'status_yuran': ['Status Yuran', 'Fee Status'],
  'aktif': ['Aktif', 'Active'],
  'tamat': ['Tamat', 'Expired'],
  'tidak_aktif': ['Tidak Aktif', 'Inactive'],
  'sah_sehingga': ['Sah sehingga', 'Valid until'],
  'pembayaran': ['Pembayaran', 'Payment'],
  'rekod': ['Rekod Pembayaran', 'Payment History'],
  'pay_title': ['Pembayaran Yuran', 'Fee Payment'],
  'annual_fee': ['Yuran tahunan', 'Annual fee'],
  'new_validity': ['Sah sehingga selepas bayaran', 'Valid until after payment'],
  'pay_now': ['Bayar Sekarang', 'Pay Now'],
  'sandbox_title': ['Gerbang Pembayaran (Ujian)', 'Payment Gateway (Test)'],
  'sandbox_note': ['Mod ujian. Pilih keputusan pembayaran untuk diuji.', 'Test mode. Choose a payment outcome to test.'],
  'sim_success': ['Berjaya', 'Success'],
  'sim_pending': ['Belum disahkan', 'Pending'],
  'sim_failed': ['Gagal', 'Failed'],
  'pay_success': ['Pembayaran Berjaya', 'Payment Successful'],
  'pay_success_body': ['Keahlian anda sah sehingga {date}.', 'Your membership is valid until {date}.'],
  'pay_pending': ['Pembayaran Dalam Proses', 'Payment Pending'],
  'pay_pending_body': ['Kami sedang menunggu pengesahan daripada bank.', 'We are waiting for confirmation from the bank.'],
  'pay_failed': ['Pembayaran Gagal', 'Payment Failed'],
  'pay_failed_body': ['Tiada caj dikenakan. Sila cuba lagi.', 'You were not charged. Please try again.'],
  'check_status': ['Semak Status', 'Check Status'],

  // announcements / notifications
  'pengumuman_title': ['Pengumuman', 'Announcements'],
  'notif_title': ['Notifikasi', 'Notifications'],
  'no_notif': ['Tiada notifikasi.', 'No notifications.'],

  // gallery / committee / contact
  'galeri_title': ['Galeri', 'Gallery'],
  'photos_count': ['{n} gambar', '{n} photos'],
  'ajk_title': ['AJK BBSA', 'BBSA Committee'],
  'hubungi_title': ['Hubungi Kami', 'Contact Us'],
  'contact_phone': ['Telefon', 'Phone'],
  'contact_whatsapp': ['WhatsApp', 'WhatsApp'],
  'contact_email': ['E-mel', 'Email'],
  'contact_facebook': ['Facebook', 'Facebook'],
  'contact_address': ['Alamat', 'Address'],
  'contact_website': ['Laman Web', 'Website'],

  // registration (new member)
  'apply_tab': ['Mohon', 'Apply'],
  'apply_details': ['Maklumat Pemohon', 'Applicant Details'],
  'apply_intro': ['Isi maklumat anda untuk semakan AJK.', 'Enter your details for committee review.'],
  'check_app_intro': ['Masukkan no. rujukan yang anda terima selepas menghantar permohonan.',
      'Enter the reference number you received after submitting your application.'],
  'apply_title': ['Daftar Ahli Baharu', 'New Member Registration'],
  'f_full_name': ['Nama Penuh', 'Full Name'],
  'f_ic': ['No. Kad Pengenalan', 'IC Number'],
  'f_gender': ['Jantina', 'Gender'],
  'apply_submit': ['Hantar Permohonan', 'Submit Application'],
  'apply_sent': ['Permohonan Dihantar', 'Application Submitted'],
  'apply_ref': ['No. Rujukan', 'Reference No.'],
  'copy_apply_ref': ['Salin No. Rujukan', 'Copy Reference Number'],
  'apply_ref_copied': ['No. rujukan disalin.', 'Reference number copied.'],
  'apply_ref_hint': ['Simpan no. rujukan ini untuk menyemak status.', 'Keep this reference number to check your status.'],
  'app_pending': ['Menunggu kelulusan AJK', 'Awaiting committee approval'],
  'app_approved': ['Diluluskan. Semak e-mel anda untuk pautan menetapkan kata laluan.', 'Approved. Check your email for the link to set your password.'],
  'app_rejected': ['Tidak diluluskan', 'Not approved'],
  'check_app': ['Semak Status Permohonan', 'Check Application Status'],
  'invalid_email': ['E-mel tidak sah', 'Invalid email'],
  'invalid_phone': ['No. telefon tidak sah', 'Invalid phone number'],
  'invalid_ic': ['No. kad pengenalan tidak sah (12 digit)', 'Invalid IC number (12 digits)'],
  'invalid_name': ['Nama mesti mengandungi 3 hingga 100 aksara.', 'Name must be 3 to 100 characters long.'],
  'invalid_gender': ['Sila pilih jantina.', 'Please choose a gender.'],
  'already_member': ['Anda sudah berdaftar sebagai ahli. Sila log masuk atau guna Lupa Kata Laluan.', 'You are already a member. Please log in or use Forgot Password.'],
  'already_pending': ['Permohonan anda sedang disemak. Semak status dengan no. rujukan anda.', 'Your application is already being reviewed. Check its status with your reference number.'],
  'application_reference_not_found': ['No. rujukan tidak ditemui.', 'Reference number not found.'],
  'application_member_no': ['No. ahli {no}', 'Member number {no}'],
  'application_reviewed_at': ['Disemak pada {date}', 'Reviewed on {date}'],
  'admin_applications': ['Permohonan Ahli', 'Membership Applications'],
  'admin_applications_sub': ['Semak permohonan yang belum diputuskan', 'Review pending applications'],
  'no_pending_applications': ['Tiada permohonan menunggu semakan.', 'No applications are pending review.'],
  'application_category_optional': ['Kategori (pilihan)', 'Category (optional)'],
  'application_expiry_optional': ['Tarikh tamat keahlian (pilihan)', 'Membership expiry date (optional)'],
  'application_note_optional': ['Nota kepada pemohon (pilihan)', 'Note to applicant (optional)'],
  'application_approve': ['Luluskan', 'Approve'],
  'application_reject': ['Tolak', 'Reject'],
  'application_saving': ['Menyimpan…', 'Saving…'],
  'application_approved_notice': ['Permohonan diluluskan. No. ahli {no}.', 'Application approved. Member number {no}.'],
  'application_rejected_notice': ['Permohonan ditolak.', 'Application rejected.'],
  'application_email_warning': ['No. ahli {no} telah dicipta, tetapi e-mel gagal dihantar. Minta ahli guna Lupa Kata Laluan dengan no. ahli dan 4 digit terakhir no. telefon.', 'Member {no} was created, but the email could not be sent. Ask the member to use Forgot Password with their member number and the last 4 digits of their phone number.'],
  'application_not_found': ['Permohonan tidak ditemui.', 'Application not found.'],
  'application_not_pending': ['Permohonan ini sudah disemak.', 'This application was already reviewed.'],

  // password reset
  'reset_title': ['Lupa Kata Laluan', 'Forgot Password'],
  'reset_intro': ['Sahkan identiti anda. Pautan untuk menetapkan semula kata laluan akan dihantar ke e-mel berdaftar.',
      'Verify your identity. A password reset link will be sent to your registered email.'],
  'phone_last4': ['4 digit akhir no. telefon', 'Last 4 digits of phone number'],
  'send_link': ['Hantar Pautan', 'Send Reset Link'],
  'link_sent': ['Pautan telah dihantar ke {email}.', 'A reset link has been sent to {email}.'],
  'not_verified': ['Maklumat tidak sepadan dengan rekod ahli.', 'The details do not match our member records.'],
  'new_password_title': ['Kata Laluan Baharu', 'New Password'],
  'new_password': ['Kata Laluan Baharu', 'New Password'],
  'confirm_password': ['Sahkan Kata Laluan', 'Confirm Password'],
  'save_password': ['Simpan Kata Laluan', 'Save Password'],
  'password_updated': ['Kata laluan dikemas kini.', 'Password updated.'],
  'password_mismatch': ['Kata laluan tidak sepadan', 'Passwords do not match'],
  'password_short': ['Minimum 8 aksara', 'At least 8 characters'],

  // drawer / scan
  'menu_card': ['Kad Ahli Digital', 'Digital Member Card'],
  'menu_scan': ['Imbas Kad Ahli', 'Scan Member Card'],
  'logout': ['Log Keluar', 'Log Out'],
  'scan_title': ['Pengesahan Ahli', 'Member Verification'],
  'scan_hint': ['Halakan kamera ke kod QR kad ahli.', 'Point the camera at the member card QR code.'],
  'scan_manual': ['Atau masukkan No. Ahli', 'Or enter the Member No.'],
  'verify': ['Sahkan', 'Verify'],
  'member_not_found': ['Ahli tidak ditemui.', 'Member not found.'],
  'not_authorized': ['Hanya pegawai BBSA boleh mengesahkan kad.', 'Only BBSA officials can verify cards.'],
  'scan_again': ['Imbas Lagi', 'Scan Again'],

  // admin
  'menu_admin': ['Pentadbir', 'Admin'],
  'admin_title': ['Panel Pentadbir', 'Admin Panel'],
  'admin_only': ['Anda tiada kebenaran untuk tindakan ini.', 'You do not have permission for this action.'],
  'admin_tournaments': ['Urus Kejohanan', 'Manage Tournaments'],
  'admin_tournaments_sub': ['Tambah, kemas kini, penyertaan & keputusan', 'Add, edit, entries & results'],
  'admin_gallery': ['Urus Galeri', 'Manage Gallery'],
  'admin_gallery_sub': ['Album dan gambar', 'Albums and photos'],
  'admin_people': ['Pentadbir & Ahli', 'Admins & Members'],
  'admin_people_sub': ['Peranan pentadbir dan akaun ahli baharu', 'Admin roles and new member accounts'],
  'save': ['Simpan', 'Save'],
  'saved': ['Disimpan.', 'Saved.'],
  'delete': ['Padam', 'Delete'],
  'deleted': ['Dipadam.', 'Deleted.'],
  'not_set': ['Belum ditetapkan', 'Not set'],
  'add_tournament': ['Tambah Kejohanan', 'Add Tournament'],
  'edit_tournament': ['Kemas Kini Kejohanan', 'Edit Tournament'],
  'delete_tournament': ['Padam Kejohanan', 'Delete Tournament'],
  'delete_tournament_body': ['Kejohanan ini, semua penyertaan dan keputusannya akan dipadam. Tindakan ini tidak boleh dibatalkan.',
      'This tournament, its entries and results will be deleted. This cannot be undone.'],
  'add_poster': ['Tambah poster kejohanan', 'Add tournament poster'],
  'f_title': ['Nama Kejohanan', 'Tournament Name'],
  'f_venue_short': ['Tempat (ringkas)', 'Venue (short)'],
  'f_venue_short_hint': ['Untuk kad senarai, cth. Shah Alam', 'For list cards, e.g. Shah Alam'],
  'f_starts': ['Tarikh Mula', 'Start Date'],
  'f_ends': ['Tarikh Akhir', 'End Date'],
  'f_description': ['Keterangan', 'Description'],
  'format_team': ['Beregu', 'Team'],
  'f_team_size': ['Bilangan pemain sepasukan', 'Players per team'],
  'capacity_hint': ['Kosongkan jika tiada had', 'Leave blank for unlimited'],
  'f_active_only': ['Ahli aktif sahaja', 'Active members only'],
  'f_reg_closes': ['Pendaftaran ditutup (pilihan)', 'Registration closes (optional)'],
  'f_status': ['Status', 'Status'],
  'dates_required': ['Sila pilih tarikh mula dan tarikh akhir.', 'Please choose the start and end dates.'],
  'dates_order': ['Tarikh akhir mesti selepas tarikh mula.', 'The end date must be after the start date.'],
  'team_size_range': ['Bilangan pemain sepasukan mestilah 1 hingga 6.', 'Players per team must be 1 to 6.'],
  'capacity_invalid': ['Kuota mestilah nombor lebih daripada 0.', 'Capacity must be a number above 0.'],
  'entries_title': ['Senarai Penyertaan', 'Entries'],
  'entries_count': ['{n} penyertaan', '{n} entries'],
  'no_entries': ['Belum ada penyertaan.', 'No entries yet.'],
  'results_title': ['Keputusan Kejohanan', 'Tournament Results'],
  'results_sub': ['Isi tempat, pemenang dan terbitkan', 'Enter places, winners and publish'],
  'results_published': ['Keputusan diterbitkan', 'Results published'],
  'results_draft': ['Keputusan belum diterbitkan', 'Results not published'],
  'results_help': ['Isi setiap tempat. Masukkan No. Ahli pemain (dipisahkan koma) supaya mata ranking dikira apabila keputusan diterbitkan.',
      'Fill in each place. Enter the players\' member numbers (comma separated) so ranking points are counted when results are published.'],
  'f_position': ['Tempat', 'Place'],
  'f_result_label': ['Pemenang / pasukan', 'Winner / team'],
  'f_result_members': ['No. Ahli pemain', 'Players\' member no.'],
  'add_place': ['Tambah Tempat', 'Add Place'],
  'position_invalid': ['Tempat mestilah nombor 1 ke atas.', 'Place must be a number from 1.'],
  'publish_results': ['Terbitkan keputusan', 'Publish results'],
  'publish_results_sub': ['Ahli boleh melihat keputusan dan ranking dikemas kini.', 'Members can see the results and rankings are updated.'],
  'results_saved_published': ['Keputusan disimpan dan diterbitkan.', 'Results saved and published.'],
  'add_album': ['Tambah Album', 'Add Album'],
  'edit_album': ['Kemas Kini Album', 'Edit Album'],
  'delete_album': ['Padam Album', 'Delete Album'],
  'delete_album_body': ['Album ini dan semua gambarnya akan dipadam. Tindakan ini tidak boleh dibatalkan.',
      'This album and all its photos will be deleted. This cannot be undone.'],
  'f_album_title': ['Nama Album', 'Album Name'],
  'f_album_date': ['Tarikh (pilihan)', 'Date (optional)'],
  'no_albums': ['Belum ada album.', 'No albums yet.'],
  'no_photos': ['Belum ada gambar. Tekan Tambah Gambar.', 'No photos yet. Tap Add Photos.'],
  'add_photos': ['Tambah Gambar', 'Add Photos'],
  'photos_added': ['{n} gambar ditambah.', '{n} photos added.'],
  'uploading': ['Memuat naik {p}…', 'Uploading {p}…'],
  'set_cover': ['Jadikan kulit album', 'Set as album cover'],
  'cover_set': ['Kulit album dikemas kini.', 'Album cover updated.'],
  'cover': ['Kulit', 'Cover'],
  'delete_photo': ['Padam gambar', 'Delete photo'],
  'add_staff': ['Tambah Pentadbir', 'Add Admin'],
  'change_role': ['Tukar Peranan', 'Change Role'],
  'f_member_no': ['No. Ahli', 'Member No.'],
  'f_role': ['Peranan', 'Role'],
  'role_member': ['Ahli', 'Member'],
  'role_official': ['Pegawai', 'Official'],
  'role_committee': ['AJK', 'Committee'],
  'role_admin': ['Pentadbir', 'Admin'],
  'role_member_desc': ['Akses ahli biasa', 'Regular member access'],
  'role_official_desc': ['Boleh mengimbas kad ahli', 'Can scan member cards'],
  'role_committee_desc': ['Urus kejohanan, galeri dan ahli', 'Manages tournaments, gallery and members'],
  'role_admin_desc': ['Semua akses, termasuk menetapkan pentadbir', 'Full access, including assigning admins'],
  'role_set': ['{name} kini {role}.', '{name} is now {role}.'],
  'roles_admin_only': ['Hanya Pentadbir boleh menukar peranan. AJK boleh mendaftar ahli biasa.',
      'Only Admins can change roles. Committee can register ordinary members.'],
  'last_admin': ['Mesti ada sekurang-kurangnya seorang Pentadbir.', 'There must be at least one Admin.'],
  'bad_role': ['Peranan tidak sah.', 'Invalid role.'],
  'new_member': ['Daftar Ahli Baharu', 'Register New Member'],
  'create_member': ['Cipta Akaun Ahli', 'Create Member Account'],
  'f_temp_password': ['Kata laluan sementara', 'Temporary password'],
  'temp_password_help': ['Beri kata laluan ini kepada ahli. Mereka boleh menukarnya melalui Lupa Kata Laluan.',
      'Give this password to the member. They can change it with Forgot Password.'],
  'member_created': ['Akaun Dicipta', 'Account Created'],
  'member_created_body': ['No. Ahli: {no}\nNama: {name}\nLog masuk: {no} atau {phone}\nKata laluan: {pw}',
      'Member No.: {no}\nName: {name}\nLog in with: {no} or {phone}\nPassword: {pw}'],
  'phone_taken': ['No. telefon ini sudah didaftarkan.', 'This phone number is already registered.'],
  'email_taken': ['E-mel ini sudah didaftarkan.', 'This email is already registered.'],
  'weak_password': ['Kata laluan terlalu lemah (minimum 8 aksara).', 'Password is too weak (at least 8 characters).'],
  'invalid_input': ['Maklumat tidak lengkap atau tidak sah.', 'Some details are missing or invalid.'],
  'create_failed': ['Akaun tidak dapat dicipta. Sila cuba lagi.', 'The account could not be created. Please try again.'],
};
