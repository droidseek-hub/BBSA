import 'dart:typed_data';

import 'models.dart';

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
  // account
  Future<MemberAccess> myAccess();
  Future<Member?> restoreSession();
  Future<Member> signIn(String identifier, String password);
  Future<void> signOut();
  Future<Member> currentMember();
  Future<String> submitApplication(ApplicationInput input); // returns reference id
  Future<ApplicationStatusResult> applicationStatus(String reference);
  Future<String> requestPasswordReset(String identifier, String phoneLast4); // masked email
  Future<void> updatePassword(String newPassword);
  Stream<void> get passwordRecovery;
  Future<Member> uploadPhoto(Uint8List bytes, String extension);

  // tournaments
  Future<List<Tournament>> tournaments({required bool completed, DateTime? from, DateTime? to});
  Future<Tournament> tournament(String id);
  Future<List<TournamentResult>> results(String tournamentId);
  Future<RegistrationResult> register(String tournamentId, {String? teamName, List<String> teammates});
  Future<bool> isRegistered(String tournamentId);

  // rankings
  Future<List<RankingEntry>> rankings(String gender);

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
  Future<PaymentStatus> recordPayment(String memberNo, String method, String? path, String? note);
  Future<void> voidPayment(String id, String note);
  Future<void> updateAnnualFee(double amount);

  Future<List<Member>> members();
  Future<void> updateMember(String memberNo, Map<String, dynamic> fields);
  Future<List<Map<String, dynamic>>> positionHolders();
  Future<String?> assignPosition(String memberNo, String? position);
  Future<void> setActing(String memberNo, DateTime? until);
  Future<Map<int, int>> pointsRules();
  Future<void> savePoints(int position, int points);
  Future<void> deletePoints(int position);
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

  // officials
  Future<VerifiedMember?> verifyMember(String memberNo);

  // administration
  Future<List<PendingApplication>> pendingApplications();
  Future<ApplicationApproval> approveApplication(String id, {String? category, DateTime? expiresOn});
  Future<void> rejectApplication(String id, {String? note});
  Future<List<Tournament>> adminTournaments({required bool completed, DateTime? from, DateTime? to});
  /// Inserts when [id] is null. [fields] are tournaments columns. Returns the id.
  Future<String> saveTournament(String? id, Map<String, dynamic> fields);
  Future<void> deleteTournament(String id);
  Future<List<EntryRow>> tournamentEntries(String tournamentId);
  Future<List<PlayerSearchResult>> searchMembers(String query, {int limit = 20});

  Future<List<ResultRow>> adminResults(String tournamentId);
  /// Replaces results. A null publish value leaves publication unchanged.
  Future<void> saveResults(String tournamentId, List<ResultRow> rows, {required bool? publish});
  Future<void> setResultsPublished(String tournamentId, bool publish);
  /// Uploads to the public gallery bucket under [folder]; returns the URL.
  Future<String> uploadImage(Uint8List bytes, String extension, String folder);
  Future<String> saveAlbum(String? id, {required String title, DateTime? date, String? coverUrl});
  Future<void> deleteAlbum(String id);
  Future<List<AdminPhoto>> adminPhotos(String albumId);
  Future<void> addPhotos(String albumId, List<String> urls);
  Future<void> deletePhoto(AdminPhoto photo);

  // system roles and account creation
  /// Members whose role is not 'member' (admins, committee, officials).
  Future<List<StaffMember>> staff();
  Future<StaffMember> setRole(String memberNo, String role);
  Future<StaffMember> createMember(NewMemberInput input);
}
