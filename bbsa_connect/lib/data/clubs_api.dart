import 'models.dart';

const categorySizes = {
  'beregu': 2,
  'triple': 3,
  'triple_mix': 3,
  'veteran': 2,
  'triple_veteran': 3,
  'veteran_mix': 3,
  'wanita': 2,
};

class Club {
  Club.fromJson(Map<String, dynamic> row)
    : number = row['club_no'] as String,
      name = row['name'] as String,
      contact1 = row['contact1_name'] as String,
      phone1 = row['contact1_phone'] as String?,
      contact2 = row['contact2_name'] as String?,
      phone2 = row['contact2_phone'] as String?,
      state = row['state'] as String,
      expiresOn = DateTime.tryParse(row['expires_on'] as String? ?? ''),
      reason = row['terminate_reason'] as String?;

  final String number, name, contact1, state;
  final String? phone1, contact2, phone2, reason;
  final DateTime? expiresOn;
}

class EntryPlayer {
  const EntryPlayer(
    this.name,
    this.idType,
    this.id, {
    this.country,
    this.gender,
    this.birthYear,
    this.checkOnSite = false,
  });

  factory EntryPlayer.fromJson(Map<String, dynamic> row) => EntryPlayer(
    row['full_name'] as String,
    row['id_type'] as String,
    row['id_no'] as String?,
    country: row['country'] as String?,
    gender: row['gender'] as String?,
    birthYear: row['birth_year'] as int?,
    checkOnSite: row['check_on_site'] == true,
  );

  final String name, idType;
  final String? id, country, gender;
  final int? birthYear;
  final bool checkOnSite;

  Map<String, dynamic> toJson() => {
    'full_name': name,
    'id_type': idType,
    'id_no': id,
    if (idType == 'other') ...{
      'country': country,
      'gender': gender,
      'birth_year': birthYear,
    },
  };
}

class EntryResponse {
  const EntryResponse({
    this.entryId,
    this.code,
    this.index,
    this.rule,
    this.teamSize,
  });

  factory EntryResponse.fromJson(Map<String, dynamic> row) => EntryResponse(
    entryId: row['entry_id'] as String?,
    code: row['code'] as String?,
    index: row['index'] as int?,
    rule: row['rule'] as String?,
    teamSize: row['team_size'] as int?,
  );

  final String? entryId, code, rule;
  final int? index, teamSize;
  bool get ok => entryId != null;
}

class PublicEntry {
  PublicEntry.fromJson(Map<String, dynamic> row)
    : name = row['team_name'] as String,
      players = (row['players'] as List).cast<String>();

  final String name;
  final List<String> players;
}

class CalendarTournament {
  CalendarTournament.fromJson(Map<String, dynamic> row)
    : id = row['tournament_id'] as String,
      title = row['title'] as String,
      category = row['category'] as String?,
      start = DateTime.parse(row['starts_on'] as String),
      end = DateTime.parse(row['ends_on'] as String),
      venue = row['venue_short'] as String,
      completed = row['status'] == 'completed',
      winners = [
        for (final winner in row['winners'] as List? ?? [])
          TournamentResult(
            winner['position'] as int,
            winner['entry_label'] as String,
          ),
      ];

  final String id, title, venue;
  final String? category;
  final DateTime start, end;
  final bool completed;
  final List<TournamentResult> winners;
}

class EntryRow {
  EntryRow.fromJson(Map<String, dynamic> row)
    : id = row['entry_id'] as String,
      teamName = row['team_name'] as String,
      phone = row['contact_phone'] as String?,
      status = row['status'] as String,
      players = [
        for (final player in row['players'] as List)
          EntryPlayer.fromJson(player as Map<String, dynamic>),
      ];
  final String id, teamName, status;
  final String? phone;
  final List<EntryPlayer> players;
}
