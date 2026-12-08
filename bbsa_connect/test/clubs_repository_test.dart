import 'dart:convert';
import 'dart:io';

import 'package:bbsa_connect/data/clubs_api.dart';
import 'package:bbsa_connect/data/supabase_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late SupabaseRepository repo;
  late Object reply;
  late Uri uri;
  late Map<String, dynamic> body;

  setUp(() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'test-key',
    );
    repo = SupabaseRepository(client);
    addTearDown(() async {
      await client.dispose();
      await server.close(force: true);
    });
    server.listen((request) async {
      uri = request.uri;
      final payload = await utf8.decoder.bind(request).join();
      body = payload.isEmpty
          ? {}
          : (jsonDecode(payload) as Map<String, dynamic>?) ?? {};
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(reply));
      await request.response.close();
    });
  });

  test('register_entry sends both forms of ID and parses success and indexed errors', () async {
    const players = [
      EntryPlayer('A', 'mykad', '900101-13-5671'),
      EntryPlayer(
        'B',
        'other',
        'A1234567',
        country: 'Brunei',
        gender: 'W',
        birthYear: 1990,
      ),
    ];
    reply = {'ok': true, 'entry_id': 'entry'};
    final success = await repo.registerEntry(
      'event',
      'Team',
      '0123456789',
      players,
    );
    expect(success.ok, isTrue);
    expect(success.entryId, 'entry');
    expect(uri.path, '/rest/v1/rpc/register_entry');
    expect(body, {
      'p_tournament_id': 'event',
      'p_team_name': 'Team',
      'p_contact_phone': '0123456789',
      'p_players': [
        {'full_name': 'A', 'id_type': 'mykad', 'id_no': '900101-13-5671'},
        {
          'full_name': 'B',
          'id_type': 'other',
          'id_no': 'A1234567',
          'country': 'Brunei',
          'gender': 'W',
          'birth_year': 1990,
        },
      ],
    });
    reply = {'ok': false, 'code': 'duplicate_player', 'index': 1};
    final failure = await repo.registerEntry(
      'event',
      'Team',
      '0123456789',
      players,
    );
    expect(failure.ok, isFalse);
    expect(failure.code, 'duplicate_player');
    expect(failure.index, 1);
  });

  test('takwim parses dates and podium results', () async {
    reply = [
      {
        'tournament_id': 'event',
        'title': 'Open',
        'category': 'beregu',
        'starts_on': '2026-09-10',
        'ends_on': '2026-09-11',
        'venue_short': 'Bintulu',
        'status': 'completed',
        'winners': [
          {'position': 1, 'entry_label': 'Team'},
        ],
      },
    ];
    final calendar = (await repo.takwim(2026)).single;
    expect(uri.path, '/rest/v1/rpc/takwim');
    expect(body, {'p_year': 2026});
    expect(calendar.completed, isTrue);
    expect(calendar.start, DateTime(2026, 9, 10));
    expect(calendar.winners.single.label, 'Team');
  });

  test('my_club parses optional contacts and termination state', () async {
    reply = {
      'club_no': 'BBSA-K001',
      'name': 'Kelab',
      'contact1_name': 'Ali',
      'contact1_phone': '0123456789',
      'expires_on': '2026-12-31',
      'state': 'ditamatkan',
      'terminate_reason': 'Yuran belum bayar',
    };
    final club = (await repo.myClub())!;
    expect(uri.path, '/rest/v1/rpc/my_club');
    expect(club.number, 'BBSA-K001');
    expect(club.contact2, isNull);
    expect(club.state, 'ditamatkan');
    expect(club.reason, 'Yuran belum bayar');
    expect(club.expiresOn, DateTime(2026, 12, 31));
  });

  test(
    'create_club sends the officer form and parses the issued club number',
    () async {
      reply = {'ok': true, 'club_no': 'BBSA-K001', 'name': 'Kelab'};
      final fields = {
        'name': 'Kelab',
        'contact1_name': 'Ali',
        'contact1_phone': '0123456789',
        'email': 'club@example.com',
        'password': 'temporary-password',
      };
      expect(await repo.createClub(fields), 'BBSA-K001');
      expect(uri.path, '/functions/v1/members-admin');
      expect(body, {...fields, 'action': 'create_club'});
    },
  );
}
