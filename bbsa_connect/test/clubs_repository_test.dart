import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bbsa_connect/data/clubs_api.dart';
import 'package:bbsa_connect/data/models.dart';
import 'package:bbsa_connect/data/repository.dart';
import 'package:bbsa_connect/data/supabase_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late SupabaseRepository repo;
  late SupabaseClient client;
  late List<String> requests;
  late Object reply;
  int status = 200;
  bool dropWrite = false;
  late Map<String, Map<String, dynamic>> requestBodies;
  late Map<String, Object> repliesByPath;
  late Uri uri;
  late Map<String, dynamic> body;

  setUp(() async {
    status = 200;
    dropWrite = false;
    repliesByPath = {};
    requests = [];
    requestBodies = {};
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    client = SupabaseClient(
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
      requests.add(uri.path);
      if (uri.path.startsWith('/storage/v1/object/about/')) {
        await request.drain<void>();
        request.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'Key': uri.pathSegments.last}));
        await request.response.close();
        return;
      }
      final payload = await utf8.decoder.bind(request).join();
      body = payload.isEmpty
          ? {}
          : (jsonDecode(payload) as Map<String, dynamic>?) ?? {};
      requestBodies[uri.path] = body;
      if (dropWrite && uri.path == '/rest/v1/club_presidents') {
        (await request.response.detachSocket(writeHeaders: false)).destroy();
        return;
      }
      request.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(repliesByPath[uri.path] ?? reply));
      await request.response.close();
    });
  });

  test('lost portrait write response retains both photos', () async {
    dropWrite = true;
    reply = [];
    await expectLater(repo.saveClubPresident('test', {}, Uint8List(12), 'old.jpg'),
        throwsA(isA<AppException>()));
    expect(requests.last, '/rest/v1/club_presidents');
    expect(requests, hasLength(2));
  });

  test('server refusal to empty published results preserves no_results', () async {
    reply = {'ok': false, 'code': 'no_results'};
    await expectLater(repo.saveResults('event', [], publish: null, expectedRev: 1),
        throwsA(isA<AppException>().having((e) => e.code, 'code', 'no_results')));
  });

  test('president ordering sends one complete ordered array', () async {
    reply = {'ok': true};
    await repo.orderClubPresidents(['b', 'a', 'c']);
    expect(requests, ['/rest/v1/rpc/order_club_presidents']);
    expect(body['p_ids'], ['b', 'a', 'c']);
  });

  test('newest 300 notices embed read status in one request', () async {
    reply = [
      for (var i = 0; i < 2; i++)
        {'id': '$i', 'title': 'Notice', 'created_at': '2026-01-01',
         'notification_reads': [if (i == 1) {'notification_id': '1'}]},
    ];
    expect((await repo.notifications()).map((n) => n.read), [false, true]);
    expect(requests, ['/rest/v1/notifications']);
    expect(uri.queryParameters['select'], contains('notification_reads(notification_id)'));
    expect(uri.queryParameters['order'], startsWith('created_at.desc'));
    expect(uri.queryParameters['limit'], '300');
  });

  test('presidents are requested in sort then name order', () async {
    reply = [];
    await repo.clubPresidents();
    expect(uri.queryParameters['order'], 'sort.asc.nullslast,name.asc.nullslast');
  });

  for (final code in ['invalid_phone', 'bad_name', 'bad_club_name']) {
    test('REST validation preserves $code', () async {
      status = 400;
      reply = {'message': code, 'code': '22023'};
      await expectLater(
        code == 'invalid_phone'
            ? repo.updateClub('test', {'phone': '123'})
            : repo.saveClubPresident(null, {}, null, null),
        throwsA(isA<AppException>().having((e) => e.code, 'code', code)),
      );
    });
  }

  for (final success in [true, false]) {
    test('president photo cleanup after row write, success=$success', () async {
      const table = '/rest/v1/club_presidents';
      const bucket = '/storage/v1/object/about';
      repliesByPath[table] = [if (success) {'id': 'test'}];
      repliesByPath[bucket] = [];
      final save = repo.saveClubPresident('test', {'name': 'Presiden Ujian'},
          Uint8List(12), 'old.jpg');
      if (success) {
        await save;
      } else {
        await expectLater(save, throwsA(isA<AppException>()
            .having((e) => e.code, 'code', 'not_authorized')));
      }
      final uploaded = requestBodies[table]!['photo_path'] as String;
      expect(uploaded, startsWith('president_'));
      expect(requests, ['$bucket/$uploaded', table, bucket]);
      expect(requestBodies[bucket]!['prefixes'], [success ? 'old.jpg' : uploaded]);
    });
  }

  test('gallery resolves thumbnails alongside legacy full photos', () async {
    repliesByPath['/rest/v1/gallery_photos'] = [
      {'path': 'album/full.jpg', 'thumb_path': 'album/full_t.jpg'},
      {'path': 'album/legacy.jpg'},
    ];
    final photos = await repo.photos('album');
    expect(photos.first.thumbUrl, endsWith('/album/full_t.jpg'));
    expect(photos.first.url, endsWith('/album/full.jpg'));
    expect(photos.last.thumbUrl ?? photos.last.url, endsWith('/album/legacy.jpg'));
  });

  test('album deletion removes every storage file including stray files', () async {
    repliesByPath['/storage/v1/object/list/albums'] = [
      {'name': 'full.jpg', 'id': 'full'},
      {'name': 'full_t.jpg', 'id': 'thumb'},
      {'name': 'stray.jpg', 'id': 'stray'},
    ];
    repliesByPath['/storage/v1/object/albums'] = [];
    repliesByPath['/rest/v1/gallery_albums'] = [];
    await repo.deleteAlbum('album');
    expect(requestBodies['/storage/v1/object/albums']?['prefixes'],
        ['album/full.jpg', 'album/full_t.jpg', 'album/stray.jpg']);
  });

  test('photo deletion also removes its thumbnail', () async {
    repliesByPath['/storage/v1/object/albums'] = [];
    repliesByPath['/rest/v1/gallery_albums'] = [];
    repliesByPath['/rest/v1/gallery_photos'] = [];
    await repo.deletePhoto(const AdminPhoto(
      id: 'photo', path: 'album/full.jpg', url: '',
      thumbPath: 'album/full_t.jpg',
    ));
    expect(requestBodies['/storage/v1/object/albums']?['prefixes'],
        ['album/full.jpg', 'album/full_t.jpg']);
  });

  for (final hasSession in [true, false]) {
    test('signIn handles a login with session present: $hasSession', () async {
      final expiry = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
      final payload = base64Url.encode(utf8.encode(jsonEncode({'exp': expiry}))).replaceAll('=', '');
      final session = {
        'access_token': 'eyJhbGciOiJIUzI1NiJ9.$payload.test',
        'refresh_token': 'new-refresh',
        'expires_in': 3600,
        'expires_at': expiry,
        'token_type': 'bearer',
        'user': {'id': 'user', 'aud': 'authenticated', 'created_at': '2026-12-01T00:00:00Z'},
      };
      repliesByPath['/functions/v1/login'] = {
        'ok': true,
        'refresh_token': 'login-refresh',
        if (hasSession) 'session': session,
      };
      repliesByPath['/auth/v1/token'] = session;
      await repo.signIn('BBSA-K001', 'password');
      expect(client.auth.currentSession?.refreshToken, 'new-refresh');
      expect(requests, ['/functions/v1/login', if (!hasSession) '/auth/v1/token']);
      if (!hasSession) expect(body['refresh_token'], 'login-refresh');
    });
  }

  for (final includeOk in [true, false]) {
    test('officer_dashboard parses payload, ok field present: $includeOk', () async {
      reply = {
        if (includeOk) 'ok': true,
        'total_entries': 12,
        'active_tournaments': 2,
        'tournaments': [
          {'id': 'event', 'title': 'Bintulu', 'category': 'beregu',
           'starts_on': '2027-03-01', 'ends_on': '2027-03-02', 'entries': 8},
        ],
        'trend': [{'month': '2026-07', 'entries': 0}],
      };
      final dashboard = await repo.officerDashboard();
      expect(uri.path, '/rest/v1/rpc/officer_dashboard');
      expect(dashboard.totalEntries, 12);
      expect(dashboard.activeTournaments, 2);
      expect(dashboard.tournaments.single.entries, 8);
      expect(dashboard.tournaments.single.endsOn, DateTime(2027, 3, 2));
      expect(dashboard.trend.single, (month: DateTime(2026, 7), entries: 0));
    });
  }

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
    reply = {'ok': true, 'entry_id': 'entry', 'payment': {'pay_code': 'code', 'method': 'qr'}};
    final success = await repo.registerEntry(
      'event',
      'Team',
      '0123456789',
      players,
      payMethod: 'qr',
    );
    expect(success.payment?['pay_code'], 'code');
    expect(success.ok, isTrue);
    expect(success.entryId, 'entry');
    expect(uri.path, '/rest/v1/rpc/register_entry');
    expect(body, {
      'p_tournament_id': 'event',
      'p_team_name': 'Team',
      'p_contact_phone': '0123456789',
      'p_pay_method': 'qr',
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
    expect(body['p_pay_method'], isNull);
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
        'host_name': 'Kelab Bintulu',
        'album_id': 'album',
        'winners': [
          {'position': 1, 'entry_label': 'Team'},
        ],
      },
      {
        'tournament_id': 'cancelled-event',
        'title': 'Dibatalkan',
        'starts_on': '2026-10-01',
        'ends_on': '2026-10-02',
        'venue_short': 'Bintulu',
        'status': 'cancelled',
        'host_name': 'BBSA',
        'note': 'Hujan lebat',
      },
    ];
    final [calendar, cancelled] = await repo.takwim(2026);
    expect(uri.path, '/rest/v1/rpc/takwim');
    expect(body, {'p_year': 2026});
    expect(calendar.completed, isTrue);
    expect(calendar.start, DateTime(2026, 9, 10));
    expect(calendar.winners.single.label, 'Team');
    expect(calendar.hostName, 'Kelab Bintulu');
    expect(calendar.albumId, 'album');
    expect(cancelled.cancelled, isTrue);
    expect(cancelled.note, 'Hujan lebat');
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
      'logo_path': 'club-logos/club/logo.png',
    };
    final club = (await repo.myClub())!;
    expect(uri.path, '/rest/v1/rpc/my_club');
    expect(club.number, 'BBSA-K001');
    expect(club.logoPath, 'club-logos/club/logo.png');
    expect(club.contact2, isNull);
    expect(club.state, 'ditamatkan');
    expect(club.reason, 'Yuran belum bayar');
    expect(club.expiresOn, DateTime(2026, 12, 31));
  });

  final publicClub = {
    'club_id': 'club',
    'club_no': 'BBSA-K001',
    'name': 'Kelab Bintulu',
    'logo_path': 'club-logos/club/logo.png',
  };

  test('public_clubs parses public identity and logo path', () async {
    reply = [publicClub];
    final club = (await repo.publicClubs()).single;
    expect(uri.path, '/rest/v1/rpc/public_clubs');
    expect(club.id, 'club');
    expect(club.number, 'BBSA-K001');
    expect(club.name, 'Kelab Bintulu');
    expect(club.logoPath, 'club-logos/club/logo.png');
    expect(
      repo.galleryUrl(club.logoPath!),
      endsWith('/gallery/club-logos/club/logo.png'),
    );
  });

  test('tournaments parse cancellation and resolve the host', () async {
    repliesByPath['/rest/v1/rpc/public_clubs'] = [publicClub];
    reply = [
      {
        'id': 'event',
        'title': 'Open',
        'starts_on': '2026-09-10',
        'ends_on': '2026-09-11',
        'venue': 'Bintulu',
        'venue_short': 'Bintulu',
        'format': 'beregu',
        'category': 'beregu',
        'team_size': 2,
        'gender': 'any',
        'active_member_only': false,
        'status': 'cancelled',
        'results_published': false,
        'host_club_id': 'club',
        'cancel_reason': 'Hujan lebat',
      },
    ];
    final tournament = (await repo.tournaments(completed: false)).single;
    expect(tournament.hostClubId, 'club');
    expect(tournament.hostName, 'Kelab Bintulu');
    expect(tournament.hostLogoPath, 'club-logos/club/logo.png');
    expect(tournament.cancelled, isTrue);
    expect(tournament.cancelReason, 'Hujan lebat');
    expect(tournament.registrationOpen, isFalse);
  });

  test('cancelling a tournament sends the reason to the RPC', () async {
    reply = {'ok': true, 'status': 'cancelled'};
    await repo.cancelTournament('event', 'Hujan lebat');
    expect(uri.path, '/rest/v1/rpc/cancel_tournament');
    expect(body, {'p_id': 'event', 'p_reason': 'Hujan lebat'});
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
