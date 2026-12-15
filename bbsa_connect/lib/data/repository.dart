import 'dart:typed_data';

import 'models.dart';
import 'complaints.dart';
import 'clubs_api.dart';

/// Error codes surfaced to the UI as translated messages.
class AppException implements Exception {
  const AppException(this.code, [this.detail]);
  final String code; // e.g. login_failed, not_verified, error_network
  final String? detail; // e.g. a field name or a member number
  @override
  String toString() => 'AppException($code)';
}

/// Everything the app reads or writes. [SupabaseRepository] talks to the BBSA backend.
abstract class Repository {
  Future<ComplaintSubmission> submitComplaint({
    required String name,
    required String? phone,
    required String title,
    required String body,
    String? clubId,
  });
  Future<void> attachComplaintFile(String id, String uploadCode, String path);
  Future<String> uploadComplaintFile(
    String id,
    String uploadCode,
    String name,
    Uint8List bytes,
  );
  Future<Complaint> complaintStatus(String ticket);
  Future<List<Complaint>> myClubComplaints();
  Future<OfficerComplaints> officerComplaints();
  Future<void> replyComplaint(String id, String body);
  Future<void> deleteComplaintReply(String id);
  Future<void> setComplaintStatus(String id, ComplaintStatus status);
  Future<void> deleteComplaint(String id);
  Future<String> complaintFileUrl(String path);

  Future<Map<String, dynamic>> entryPayment(String call, String id, String code, [Map<String, dynamic> fields = const {}]);
  Future<List<Map<String, dynamic>>> entryPayments(String tournamentId);
  Future<void> markEntryPaid(String id, bool paid, String? method);
  Future<String> paymentFileUrl(String bucket, String path);
  Future<void> uploadEntryReceipt(String path, Uint8List bytes, String type);
  Future<Map<String, dynamic>> aboutPage();
  Future<List<Map<String, dynamic>>> clubPresidents();
  Future<void> saveClubPresident(String? id, Map<String, dynamic> fields, Uint8List? photo, String? oldPhoto);
  Future<void> deleteClubPresident(String id, String? oldPhoto);
  Future<void> moveClubPresident(String id, int sort);
  Future<void> saveAbout(Map<String, dynamic> fields, Uint8List? photo, String? oldPhoto);

  Future<Club?> myClub();
  Future<List<PublicClub>> publicClubs();
  String galleryUrl(String path);
  Future<void> changeClubLogo(Club club, Uint8List? png, {required bool own});
  Future<List<Tournament>> hostedTournaments();
  Future<void> cancelTournament(String id, String reason);
  Future<String?> tournamentAlbum(String id, int year);
  Future<void> saveAnnouncement(String? id, Map<String, dynamic> fields);
  Future<void> deleteAnnouncement(String id);

  Future<List<Club>> listClubs(String query);

  Future<Club?> verifyClub(String number);

  Future<String> createClub(Map<String, String> fields);

  Future<void> updateClub(String number, Map<String, String?> fields);
  Future<void> deleteClub(String number);

  Future<void> terminateClub(String number, String reason);

  Future<void> reinstateClub(String number);

  Future<EntryResponse> registerEntry(String id, String name, String phone, List<EntryPlayer> players, {String? payMethod});

  Future<List<PublicEntry>> publicEntries(String id);

  Future<List<CalendarTournament>> takwim(int? year);

  Future<void> cancelEntry(String id);

  // account
  Future<MemberAccess?> myAccess();
  Future<bool> restoreSession();
  Future<void> signIn(String identifier, String password);
  Future<void> signOut();
  Future<String> requestPasswordReset(String identifier, String phoneLast4); // masked email
  Future<void> updatePassword(String newPassword);
  Stream<void> get passwordRecovery;
  Stream<void> get signedOut;

  Future<OfficerDashboard> officerDashboard();

  // tournaments
  Future<List<Tournament>> tournaments({required bool completed, DateTime? from, DateTime? to});
  Future<Tournament> tournament(String id);
  Future<List<TournamentResult>> results(String tournamentId);

  // fees
  Future<double> annualFee();
  Future<PaymentInfo> paymentInfo();
  Future<bool> updatePaymentInfo(PaymentInfo info, {Uint8List? qrPng});
  Future<String> paymentQrUrl(String path);
  Future<Uint8List> downloadPaymentQr(String path);
  Future<String?> paymentInfoEditorName(String memberId);
  Future<List<Payment>> payments();
  Future<String> uploadReceipt(Uint8List bytes, String extension);
  Future<void> submitFeePayment(String path, String? note);
  Future<List<Payment>> paymentQueue(String? status);
  Future<String> receiptUrl(String path);
  Future<void> reviewPayment(String id, bool approve, String? note);
  Future<PaymentStatus> recordPayment(String clubNo, String method, String? path, String? note);
  Future<void> voidPayment(String id, String note);
  Future<void> updateAnnualFee(double amount);

  Future<List<Map<String, dynamic>>> positionHolders();
  Future<String?> assignPosition(String memberNo, String? position);
  Future<List<Map<String, dynamic>>> auditEntries(String? table);

  // association info
  Future<List<Announcement>> announcements();
  Future<Announcement> announcement(String id);
  Future<List<AppNotification>> notifications();
  Future<void> markRead(String notificationId);
  Future<List<Album>> albums();
  Future<List<Photo>> photos(String albumId);
  Future<Uint8List> downloadPhoto(String path);
  Future<String> uploadAlbumPhoto(String albumId, Uint8List bytes, String extension);
  Future<List<CommitteeMember>> committee();
  Future<List<ContactChannel>> contacts();
  Future<void> saveContact(ContactChannel channel);
  Future<void> deleteContact(String id);
  Future<void> reorderContacts(List<ContactChannel> channels);

  // administration
  Future<List<Tournament>> adminTournaments({required bool completed, DateTime? from, DateTime? to});
  /// Inserts when [id] is null. [fields] are tournaments columns. Returns the id.
  Future<String> saveTournament(String? id, Map<String, dynamic> fields);
  Future<void> deleteTournament(String id);
  Future<List<EntryRow>> tournamentEntries(String tournamentId);
  Future<List<PlayerSearchResult>> searchMembers(String query, {int limit = 20});

  Future<List<ResultRow>> adminResults(String tournamentId);
  /// Replaces results. A null publish value leaves publication unchanged.
  Future<int> saveResults(String tournamentId, List<ResultRow> rows, {required bool? publish, required int expectedRev});
  /// Uploads to the public gallery bucket under [folder]; returns the URL.
  Future<String> uploadImage(Uint8List bytes, String extension, String folder);
  Future<String> saveAlbum(String? id, {required String title, DateTime? date, String? coverUrl, String? tournamentId});
  Future<void> deleteAlbum(String id);
  Future<List<AdminPhoto>> adminPhotos(String albumId);
  Future<void> addPhotos(String albumId, List<String> urls);
  Future<void> deletePhoto(AdminPhoto photo);

  // Officer account creation
  Future<StaffMember> createMember(NewMemberInput input);
}
