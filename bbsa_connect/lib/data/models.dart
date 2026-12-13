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
  const MemberAccess({this.perms = const {}, this.position, this.kind = 'member', this.role, this.clubNo});

  final Set<String> perms;
  final String? position;
  final String kind;
  final String? role, clubNo;

  factory MemberAccess.fromJson(Map<String, dynamic> row) => MemberAccess(
        perms: Set.unmodifiable((row['perms'] as List).cast<String>()),
        position: row['position'] as String?,
        kind: row['kind'] as String? ?? 'member',
        role: row['role'] as String?,
        clubNo: row['club_no'] as String?,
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
    this.entryFee,
    this.category,
    this.hostClubId,
    this.hostName,
    this.hostLogoPath,
    this.cancelReason,
    this.cancelled = false,
    this.hasDraftResults = false,
    this.resultsRev = 0,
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
  final double? entryFee;
  final String gender; // L / W / any
  final bool activeMemberOnly;
  final DateTime? registrationOpens;
  final DateTime? registrationCloses;
  final bool completed;
  final bool resultsPublished;
  final int entries;
  final String? category, hostClubId, hostName, hostLogoPath, cancelReason;
  final bool cancelled, hasDraftResults;
  final int resultsRev;

  bool get registrationOpen {
    final now = DateTime.now();
    final malaysia = now.toUtc().add(const Duration(hours: 8));
    final today = DateTime.utc(malaysia.year, malaysia.month, malaysia.day);
    final start = DateTime.utc(startsOn.year, startsOn.month, startsOn.day);
    if (completed || cancelled || category == null || today.isAfter(start)) return false;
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
        resultsRev: resultsRev,
        entries: n,
        entryFee: entryFee,
        hostClubId: hostClubId,
        hostName: hostName,
        hostLogoPath: hostLogoPath,
        cancelReason: cancelReason,
        cancelled: cancelled,
        hasDraftResults: hasDraftResults,
        category: category,
      );

  factory Tournament.fromJson(Map<String, dynamic> j, {String? hostName, String? hostLogoPath}) => Tournament(
        hostClubId: j['host_club_id'] as String?,
        hostName: hostName,
        hostLogoPath: hostLogoPath,
        cancelReason: j['cancel_reason'] as String?,
        cancelled: j['status'] == 'cancelled',
        hasDraftResults: ((j['tournament_results'] as List?)?.firstOrNull?['count'] as int? ?? 0) > 0,
        category: j['category'] as String?,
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
        entryFee: switch (j['entry_fee']) {
          final num value => value.toDouble(),
          final String value => double.tryParse(value),
          _ => null,
        },
        gender: j['gender'] as String,
        activeMemberOnly: j['active_member_only'] as bool,
        resultsRev: (j['results_rev'] as int?) ?? 0,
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
        memberNo: j['club_no'] as String?,
        name: j['club_name'] as String?,
        date: DateTime.parse((j['paid_at'] ?? j['created_at']) as String).toLocal(),
        amount: (j['amount'] as num).toDouble(),
        status: j['status'] == 'void' ? PaymentStatus.voided : PaymentStatus.values.byName(j['status'] as String),
      );
}


class Announcement {
  const Announcement({required this.id, required this.title, required this.body, required this.date, this.expiresOn});
  final DateTime? expiresOn;

  bool get expired {
    final malaysia = DateTime.now().toUtc().add(const Duration(hours: 8));
    return expiresOn?.isBefore(DateTime(malaysia.year, malaysia.month, malaysia.day)) ?? false;
  }
  final String id;
  final String title;
  final String body;
  final DateTime date;

  factory Announcement.fromJson(Map<String, dynamic> j) => Announcement(
        id: j['id'] as String,
        title: j['title'] as String,
        body: j['body'] as String? ?? '',
        date: _date(j['published_on'])!,
        expiresOn: _date(j['expires_on']),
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
  const Album({required this.id, required this.title, required this.date, required this.coverUrl, this.coverFullUrl, this.coverPath, this.tournamentId, this.tournamentTitle, required this.count});
  final String? coverPath, tournamentId, tournamentTitle;
  final String id;
  final String title;
  final DateTime? date;
  final String? coverUrl, coverFullUrl;
  final int count;
}

class Photo {
  const Photo({required this.url, required this.path, this.caption, this.thumbUrl});
  final String path;
  final String url;
  final String? caption, thumbUrl;
}

// ------------------------------------------------------------------- admin

/// A gallery photo as the admin screens see it (with id, for delete/cover).
class AdminPhoto {
  final String? thumbPath, thumbUrl;
  const AdminPhoto({required this.id, required this.url, required this.path, this.thumbPath, this.thumbUrl});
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
  const ContactChannel({
    this.id,
    required this.kind,
    required this.label,
    required this.value,
    this.sort = 0,
  });
  final String? id;
  final String kind;
  final String label;
  final String value;
  final int sort;
}

class OfficerDashboard {
  const OfficerDashboard({
    required this.totalEntries,
    required this.activeTournaments,
    required this.tournaments,
    required this.trend,
    this.openComplaints,
  });

  factory OfficerDashboard.fromJson(Map<String, dynamic> row) =>
      OfficerDashboard(
        totalEntries: row['total_entries'] as int,
        openComplaints: row['open_complaints'] as int?,
        activeTournaments: row['active_tournaments'] as int,
        tournaments: (row['tournaments'] as List)
            .cast<Map<String, dynamic>>()
            .map(DashboardTournament.fromJson)
            .toList(growable: false),
        trend: (row['trend'] as List)
            .cast<Map<String, dynamic>>()
            .map(
              (month) => (
                month: DateTime.parse("${month['month']}-01"),
                entries: month['entries'] as int,
              ),
            )
            .toList(growable: false),
      );

  final int? openComplaints;
  final int totalEntries, activeTournaments;
  final List<DashboardTournament> tournaments;
  final List<({DateTime month, int entries})> trend;
}

class DashboardTournament {
  DashboardTournament.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String,
      title = row['title'] as String,
      category = row['category'] as String?,
      startsOn = DateTime.parse(row['starts_on'] as String),
      endsOn = DateTime.parse(row['ends_on'] as String),
      entries = row['entries'] as int;

  final String id, title;
  final String? category;
  final DateTime startsOn, endsOn;
  final int entries;
}
