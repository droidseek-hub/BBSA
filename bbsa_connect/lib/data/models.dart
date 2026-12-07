/// Membership status, always derived from the expiry date so profile, card
/// and fees can never disagree.
enum MemberStatus { aktif, tamat, tidakAktif }

MemberStatus statusFor(DateTime? expiresOn, {DateTime? today}) {
  if (expiresOn == null) return MemberStatus.tidakAktif;
  final now = today ?? DateTime.now();
  final d = DateTime(now.year, now.month, now.day);
  return expiresOn.isBefore(d) ? MemberStatus.tamat : MemberStatus.aktif;
}

/// Renewal rule (mirrors public.renewal_until in the database): membership
/// runs to 31 Dec; paying while active adds the next year, paying while
/// expired covers the current year.
DateTime renewalUntil(DateTime? currentExpiry, {DateTime? today}) {
  final now = today ?? DateTime.now();
  final active = currentExpiry != null && statusFor(currentExpiry, today: now) == MemberStatus.aktif;
  return DateTime(active ? currentExpiry.year + 1 : now.year, 12, 31);
}

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String);

class PaymentInfo {
  const PaymentInfo({
    this.bankName = '',
    this.accountName = '',
    this.accountNo = '',
    this.qrPath,
    this.instructions = '',
    this.updatedAt,
    this.updatedBy,
  });

  factory PaymentInfo.fromJson(Map<String, dynamic> row) => PaymentInfo(
    bankName: row['bank_name'] as String,
    accountName: row['account_name'] as String,
    accountNo: row['account_no'] as String,
    qrPath: row['qr_path'] as String?,
    instructions: row['instructions'] as String,
    updatedAt: DateTime.tryParse(row['updated_at'] as String? ?? ''),
    updatedBy: row['updated_by'] as String?,
  );

  final String bankName;
  final String accountName;
  final String accountNo;
  final String? qrPath;
  final String instructions;
  final DateTime? updatedAt;
  final String? updatedBy;

  bool get hasAccount => accountNo.trim().isNotEmpty;
}

class MemberAccess {
  const MemberAccess({this.perms = const {}, this.position, this.actingAs});

  final Set<String> perms;
  final String? position;
  final String? actingAs;

  factory MemberAccess.fromJson(Map<String, dynamic> row) => MemberAccess(
        perms: Set.unmodifiable((row['perms'] as List).cast<String>()),
        position: row['position'] as String?,
        actingAs: row['acting_as'] as String?,
      );
}

class Member {
  const Member({
    required this.id,
    required this.memberNo,
    required this.fullName,
    required this.phone,
    required this.email,
    required this.gender,
    required this.category,
    required this.photoUrl,
    required this.role,
    this.shortName,
    required this.joinedOn,
    required this.expiresOn,
  });

  final String id;
  final String memberNo;
  final String fullName;
  final String phone;
  final String? email;
  final String gender; // L / W
  final String category;
  final String? photoUrl;
  final String role; // member, official, committee, admin
  final String? shortName;
  final DateTime joinedOn;
  final DateTime? expiresOn;

  MemberStatus get status => statusFor(expiresOn);


  /// 0123456789 -> 012-345 6789
  String get phoneDisplay {
    final p = phone;
    if (p.length == 10) return '${p.substring(0, 3)}-${p.substring(3, 6)} ${p.substring(6)}';
    if (p.length == 11) return '${p.substring(0, 3)}-${p.substring(3, 7)} ${p.substring(7)}';
    return p;
  }

  Member copyWith({String? photoUrl, DateTime? expiresOn}) => Member(
        id: id,
        memberNo: memberNo,
        fullName: fullName,
        phone: phone,
        email: email,
        gender: gender,
        category: category,
        photoUrl: photoUrl ?? this.photoUrl,
        role: role,
        shortName: shortName,
        joinedOn: joinedOn,
        expiresOn: expiresOn ?? this.expiresOn,
      );

  factory Member.fromJson(Map<String, dynamic> j) => Member(
        id: j['id'] as String,
        memberNo: j['member_no'] as String,
        fullName: j['full_name'] as String,
        phone: j['phone'] as String,
        email: j['email'] as String?,
        gender: j['gender'] as String,
        category: j['category'] as String,
        photoUrl: j['photo_url'] as String?,
        role: j['role'] as String,
        shortName: j['short_name'] as String?,
        joinedOn: _date(j['joined_on'])!,
        expiresOn: _date(j['expires_on']),
      );
}

class Tournament {
  const Tournament({
    required this.id,
    required this.title,
    required this.startsOn,
    required this.endsOn,
    required this.venue,
    required this.venueShort,
    required this.imageUrl,
    required this.description,
    required this.format,
    required this.teamSize,
    required this.capacity,
    required this.gender,
    required this.activeMemberOnly,
    required this.registrationOpens,
    required this.registrationCloses,
    required this.completed,
    required this.resultsPublished,
    this.entries = 0,
  });

  final String id;
  final String title;
  final DateTime startsOn;
  final DateTime endsOn;
  final String venue;
  final String venueShort;
  final String? imageUrl;
  final String description;
  final String format; // individu / beregu
  final int teamSize;
  final int? capacity;
  final String gender; // L / W / any
  final bool activeMemberOnly;
  final DateTime? registrationOpens;
  final DateTime? registrationCloses;
  final bool completed;
  final bool resultsPublished;
  final int entries;

  bool get registrationOpen {
    final now = DateTime.now();
    if (completed) return false;
    if (registrationOpens != null && now.isBefore(registrationOpens!)) return false;
    if (registrationCloses != null && now.isAfter(registrationCloses!)) return false;
    return true;
  }

  Tournament withEntries(int n) => Tournament(
        id: id,
        title: title,
        startsOn: startsOn,
        endsOn: endsOn,
        venue: venue,
        venueShort: venueShort,
        imageUrl: imageUrl,
        description: description,
        format: format,
        teamSize: teamSize,
        capacity: capacity,
        gender: gender,
        activeMemberOnly: activeMemberOnly,
        registrationOpens: registrationOpens,
        registrationCloses: registrationCloses,
        completed: completed,
        resultsPublished: resultsPublished,
        entries: n,
      );

  factory Tournament.fromJson(Map<String, dynamic> j) => Tournament(
        id: j['id'] as String,
        title: j['title'] as String,
        startsOn: _date(j['starts_on'])!,
        endsOn: _date(j['ends_on'])!,
        venue: j['venue'] as String,
        venueShort: j['venue_short'] as String,
        imageUrl: j['image_url'] as String?,
        description: j['description'] as String? ?? '',
        format: j['format'] as String,
        teamSize: j['team_size'] as int,
        capacity: j['capacity'] as int?,
        gender: j['gender'] as String,
        activeMemberOnly: j['active_member_only'] as bool,
        registrationOpens: _date(j['registration_opens']),
        registrationCloses: _date(j['registration_closes']),
        completed: j['status'] == 'completed',
        resultsPublished: j['results_published'] as bool,
      );
}

class TournamentResult {
  const TournamentResult(this.position, this.label);
  final int position;
  final String label;
}

class RankingEntry {
  const RankingEntry({required this.rank, required this.name, required this.points, this.season});
  final int? season;
  final int rank;
  final String name;
  final int points;
}

enum PaymentStatus { success, pending, failed, rejected, voided }

class Payment {
  const Payment({required this.id, required this.date, required this.amount, required this.status, this.method, this.reviewNote, this.receiptPath, this.memberNote, this.memberNo, this.name});
  final String? method, reviewNote, receiptPath, memberNote, memberNo, name;
  final String id;
  final DateTime date;
  final double amount;
  final PaymentStatus status;

  factory Payment.fromJson(Map<String, dynamic> j) => Payment(
        id: (j['id'] ?? j['payment_id']) as String,
        method: j['method'] as String?,
        reviewNote: j['review_note'] as String?,
        receiptPath: j['receipt_path'] as String?,
        memberNote: j['member_note'] as String?,
        memberNo: j['member_no'] as String?,
        name: j['full_name'] as String?,
        date: DateTime.parse((j['paid_at'] ?? j['created_at']) as String).toLocal(),
        amount: (j['amount'] as num).toDouble(),
        status: j['status'] == 'void' ? PaymentStatus.voided : PaymentStatus.values.byName(j['status'] as String),
      );
}


class Announcement {
  const Announcement({required this.id, required this.title, required this.body, required this.date});
  final String id;
  final String title;
  final String body;
  final DateTime date;

  factory Announcement.fromJson(Map<String, dynamic> j) => Announcement(
        id: j['id'] as String,
        title: j['title'] as String,
        body: j['body'] as String? ?? '',
        date: _date(j['published_on'])!,
      );
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.linkType,
    required this.linkId,
    required this.createdAt,
    required this.read,
  });
  final String id;
  final String title;
  final String body;
  final String? linkType;
  final String? linkId;
  final DateTime createdAt;
  final bool read;
}

class Album {
  const Album({required this.id, required this.title, required this.date, required this.coverUrl, this.coverPath, required this.count});
  final String? coverPath;
  final String id;
  final String title;
  final DateTime? date;
  final String? coverUrl;
  final int count;
}

class Photo {
  const Photo({required this.url, required this.path, this.caption});
  final String path;
  final String url;
  final String? caption;
}

// ------------------------------------------------------------------- admin

/// A gallery photo as the admin screens see it (with id, for delete/cover).
class AdminPhoto {
  const AdminPhoto({required this.id, required this.url, required this.path});
  final String path;
  final String id;
  final String url;
}

/// One finishing place in a tournament's results. [memberNos] are the
/// players who earn ranking points for it (empty = no points).
class PlayerSearchResult {
  const PlayerSearchResult({required this.memberNo, required this.fullName});

  final String memberNo;
  final String fullName;

  factory PlayerSearchResult.fromJson(Map<String, dynamic> row) =>
      PlayerSearchResult(
        memberNo: row['member_no'] as String,
        fullName: row['full_name'] as String,
      );
}

class ResultRow {
  ResultRow({required this.position, required this.label, List<String>? memberNos, this.unresolvedMemberIds = const [], this.memberIdsByNo = const {}})
      : memberNos = memberNos ?? [];
  int position;
  String label;
  List<String> memberNos;
  final List<String> unresolvedMemberIds;
  final Map<String, String> memberIdsByNo;

  Set<String> get linkedMemberIds => {
    ...unresolvedMemberIds,
    for (final no in memberNos)
      ?memberIdsByNo[no.trim().toUpperCase()],
  };
}

/// One entry in a tournament, for the committee's entry list.
class EntryRow {
  const EntryRow({required this.teamName, required this.players, required this.status});
  final String? teamName;
  final List<String> players; // "BBSA-0001 Name"
  final String status;
}

class StaffMember {
  const StaffMember({required this.memberNo, required this.fullName, required this.role, this.position});
  final String memberNo;
  final String fullName;
  final String role; // member, official, committee, admin
  final String? position;
}

class NewMemberInput {
  const NewMemberInput({
    required this.fullName,
    required this.phone,
    required this.email,
    required this.gender,
    required this.category,
    this.role = 'member',
    this.position,
    required this.expiresOn,
    required this.password,
  });
  final String fullName;
  final String phone;
  final String email;
  final String gender;
  final String category;
  final String role;
  final String? position;
  final DateTime? expiresOn;
  final String password;
}

class CommitteeMember {
  const CommitteeMember({required this.name, required this.role, this.photoUrl});
  final String name;
  final String role;
  final String? photoUrl;
}

class ContactChannel {
  const ContactChannel({required this.kind, required this.label, required this.value});
  final String kind;
  final String label;
  final String value;
}

class RegistrationResult {
  const RegistrationResult({required this.ok, this.code, this.memberNo, this.teamSize});
  final bool ok;
  final String? code;
  final String? memberNo;
  final int? teamSize;
}

class ApplicationInput {
  const ApplicationInput({
    required this.fullName,
    required this.icNo,
    required this.phone,
    required this.email,
    required this.gender,
  });
  final String fullName;
  final String icNo;
  final String phone;
  final String email;
  final String gender;
}

enum ApplicationStatus { pending, approved, rejected }

class ApplicationStatusResult {
  const ApplicationStatusResult({
    required this.status,
    this.memberNo,
    this.reviewedAt,
    this.reviewNote,
  });

  final ApplicationStatus status;
  final String? memberNo;
  final DateTime? reviewedAt;
  final String? reviewNote;
}

class PendingApplication {
  PendingApplication.fromJson(Map<String, dynamic> row)
      : id = row['id'] as String,
        fullName = row['full_name'] as String,
        icNo = row['ic_no'] as String,
        phone = row['phone'] as String,
        email = row['email'] as String,
        gender = row['gender'] as String,
        category = row['category'] as String,
        submittedAt = DateTime.parse(row['submitted_at'] as String);

  final String id, fullName, icNo, phone, email, gender, category;
  final DateTime submittedAt;
}

class ApplicationApproval {
  const ApplicationApproval({required this.memberNo, required this.emailSent});

  final String memberNo;
  final bool emailSent;
}

class VerifiedMember {
  const VerifiedMember({
    required this.memberNo,
    required this.fullName,
    required this.category,
    required this.photoUrl,
    required this.expiresOn,
  });
  final String memberNo;
  final String fullName;
  final String category;
  final String? photoUrl;
  final DateTime? expiresOn;
  MemberStatus get status => statusFor(expiresOn);
}
