import 'dart:convert';
import 'dart:io';

import 'package:bbsa_connect/core/format.dart';
import 'package:bbsa_connect/core/l10n.dart';
import 'package:bbsa_connect/data/models.dart';
import 'package:bbsa_connect/screens/administration.dart' show auditTime;
import 'package:bbsa_connect/data/repository.dart';
import 'package:bbsa_connect/data/supabase_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late SupabaseRepository repo;
  late Object? response;
  late List<String> requests;
  late Map<String, (int, Object)> responses;
  late int statusCode;
  late Uri requestUri;
  late String method;
  late Map<String, dynamic> body;

  setUp(() async {
    statusCode = 200;
    requests = [];
    responses = {};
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
      requestUri = request.uri;
      method = request.method;
      final key = '$method ${requestUri.path}';
      requests.add(key);
      final (requestStatus, requestBody) =
          responses[key] ?? (statusCode, response);
      final payload = await utf8.decoder.bind(request).join();
      body = payload.isEmpty
          ? {}
          : (jsonDecode(payload) as Map<String, dynamic>?) ?? {};
      request.response
        ..statusCode = requestStatus
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(requestBody));
      await request.response.close();
    });
  });

  const stamp = '2026-12-31T16:30:00Z';
  final midnight = DateTime.utc(2027, 1, 1, 0, 30);

  test('Malaysia calendar rolls over at 16:00 UTC', () {
    final instant = DateTime.parse(stamp);
    final today = malaysiaTime(instant);
    expect(today, midnight);
    expect(malaysiaTime(instant.toLocal()), midnight);
    expect(fmtMalaysiaDateTime(Lang.ms, instant), '1 Jan 2027, 00:30');
    expect(statusFor(DateTime(2026, 12, 31), today: today), MemberStatus.tamat);
    expect(statusFor(DateTime(2027), today: today), MemberStatus.aktif);
    expect(renewalUntil(null, today: today), DateTime(2027, 12, 31));
    expect(renewalUntil(DateTime(2027), today: today), DateTime(2028, 12, 31));
  });

  test('payments and audit entries show Malaysia time', () {
    for (final field in ['paid_at', 'created_at']) {
      final payment = Payment.fromJson({
        'id': 'payment',
        'status': 'success',
        'amount': 60,
        field: stamp,
      });
      expect(payment.date, midnight);
    }
    expect(auditTime({'at': stamp}), midnight);
  });

  test('notifications show Malaysia time', () async {
    response = [
      {
        'id': 'notification',
        'title': 'Test',
        'created_at': stamp,
        'notification_reads': [],
      },
    ];
    expect((await repo.notifications()).single.createdAt, midnight);
  });

  test('access uses the server kind, permissions and position', () async {
    response = {
      'role': 'member',
      'position': 'bendahari',
      'kind': 'officer',
      'perms': ['payments.confirm', 'card.scan'],
    };
    final access = (await repo.myAccess())!;
    expect(requestUri.path, '/rest/v1/rpc/my_access');
    expect(access.perms, {'payments.confirm', 'card.scan'});
    expect(access.position, 'bendahari');
    expect(access.kind, 'officer');
  });

  test('Access handles null and expired JWTs', () async {
    response = null;
    expect(await repo.myAccess(), isNull);
    statusCode = 401;
    response = {'code': 'PGRST301', 'message': 'JWT expired'};
    await expectLater(
      repo.myAccess(),
      throwsA(
        isA<AppException>().having(
          (error) => error.code,
          'code',
          'access_expired',
        ),
      ),
    );
  });

  test('Reset-password passes through the hourly rate-limit code', () async {
    statusCode = 429;
    response = {'ok': false, 'code': 'too_many'};
    await expectLater(
      repo.requestPasswordReset('BBSA-K001', '1234'),
      throwsA(
        isA<AppException>().having((error) => error.code, 'code', 'too_many'),
      ),
    );
  });

  test(
    'Officer edits club contacts and gets a specific payment deletion error',
    () async {
      final fields = {
        'name': 'New Club Name',
        'contact1_name': 'Ali',
        'contact1_phone': '0123456789',
        'contact2_name': null,
        'contact2_phone': null,
      };
      response = [{'club_no': 'BBSA-K001'}];
      await repo.updateClub('BBSA-K001', fields);
      expect(method, 'PATCH');
      expect(requestUri.path, '/rest/v1/clubs');
      expect(requestUri.queryParameters['club_no'], 'eq.BBSA-K001');
      expect(body, fields);

      statusCode = 409;
      response = {
        'code': '23503',
        'message': 'update or delete violates a foreign key constraint',
        'details': 'Constraint: payments_club_id_fkey',
      };
      await expectLater(
        repo.deleteClub('BBSA-K001'),
        throwsA(
          isA<AppException>().having(
            (error) => error.code,
            'code',
            'club_has_payments',
          ),
        ),
      );
      expect(method, 'DELETE');

      response = {
        'code': '23503',
        'message': 'violates foreign key constraint "tournaments_host_club_id_fkey"',
        'details': 'Key (id) is still referenced from table "tournaments".',
      };
      await expectLater(
        repo.deleteClub('BBSA-K001'),
        throwsA(
          isA<AppException>().having(
            (error) => error.code,
            'code',
            'club_hosts_tournaments',
          ),
        ),
      );
    },
  );

  for (final album in [true, false]) {
    test(
      'Gallery storage failure preserves database rows, album=$album',
      () async {
        const storage = 'DELETE /storage/v1/object/albums';
        responses.addAll({
          'POST /storage/v1/object/list/albums': (
            200,
            [
              {'id': 'photo', 'name': 'photo.jpg'},
            ],
          ),
          storage: (403, {'message': 'Denied'}),
        });
        response = [];
        const photo = AdminPhoto(id: 'photo', url: '', path: 'album/photo.jpg');
        Future<void> remove() =>
            album ? repo.deleteAlbum('album') : repo.deletePhoto(photo);
        await expectLater(remove(), throwsA(isA<AppException>()));
        expect(requests, [
          if (album) 'POST /storage/v1/object/list/albums',
          storage,
        ]);

        requests.clear();
        responses[storage] = (200, []);
        await remove();
        final row = 'DELETE /rest/v1/gallery_${album ? 'albums' : 'photos'}';
        expect(requests.indexOf(storage), lessThan(requests.indexOf(row)));
      },
    );
  }

  NewMemberInput newMember(String? position) => NewMemberInput(
    fullName: 'Test Member',
    phone: '0123456789',
    email: 'test@example.com',
    gender: 'L',
    category: 'Ahli Biasa',
    position: position,
    expiresOn: DateTime(2026, 12, 31),
    password: 'temporary-password',
  );

  for (final position in ['pengerusi', 'bendahari']) {
    test('create sends position $position with the member role', () async {
      response = {
        'ok': true,
        'member_no': 'BBSA-0005',
        'full_name': 'Test Member',
        'role': 'member',
        'position': position,
      };
      final created = await repo.createMember(newMember(position));
      expect(requestUri.path, '/functions/v1/members-admin');
      expect(body, {
        'action': 'create',
        'full_name': 'Test Member',
        'phone': '0123456789',
        'email': 'test@example.com',
        'gender': 'L',
        'category': 'Ahli Biasa',
        'role': 'member',
        'position': position,
        'expires_on': '2026-12-31',
        'password': 'temporary-password',
      });
      expect(created.position, position);
    });
  }

  test('create preserves the holder from a 409 position conflict', () async {
    statusCode = 409;
    response = {'ok': false, 'code': 'position_taken', 'holder': 'BBSA-0005'};
    await expectLater(
      repo.createMember(newMember('pengerusi')),
      throwsA(
        isA<AppException>()
            .having((error) => error.code, 'code', 'position_taken')
            .having((error) => error.detail, 'holder', 'BBSA-0005'),
      ),
    );
  });

  test('create surfaces bad_position from a 400 response', () async {
    statusCode = 400;
    response = {'ok': false, 'code': 'bad_position'};
    await expectLater(
      repo.createMember(newMember('invalid')),
      throwsA(
        isA<AppException>().having(
          (error) => error.code,
          'code',
          'bad_position',
        ),
      ),
    );
  });

  test(
    'payment details read the singleton and update editable fields',
    () async {
      response = {
        'bank_name': 'Test Bank',
        'account_name': 'Test Association',
        'account_no': '000-000',
        'qr_path': 'test-qr.png',
        'instructions': 'Test instructions',
        'updated_at': '2026-12-31T16:30:00.123456Z',
        'updated_by': 'test-member',
      };
      final info = await repo.paymentInfo();
      expect(method, 'GET');
      expect(requestUri.path, '/rest/v1/payment_info');
      expect(requestUri.queryParameters['id'], 'eq.1');
      expect(info.bankName, 'Test Bank');
      expect(info.accountName, 'Test Association');
      expect(info.accountNo, '000-000');
      expect(info.qrPath, 'test-qr.png');
      expect(info.instructions, 'Test instructions');
      expect(info.updatedAt, DateTime.parse('2026-12-31T16:30:00.123456Z'));
      expect(info.updatedBy, 'test-member');

      response = {'id': 1};
      expect(await repo.updatePaymentInfo(info), isTrue);
      expect(method, 'PATCH');
      expect(requestUri.path, '/rest/v1/payment_info');
      expect(requestUri.queryParameters['id'], 'eq.1');
      expect(
        requestUri.queryParameters['updated_at'],
        'eq.2026-12-31T16:30:00.123456Z',
      );
      expect(body, {
        'bank_name': 'Test Bank',
        'account_name': 'Test Association',
        'account_no': '000-000',
        'instructions': 'Test instructions',
      });
    },
  );

  test('fee submission sends the receipt path and optional note', () async {
    response = {'ok': true, 'status': 'pending'};
    await repo.submitFeePayment('uid/receipt.pdf', null);
    expect(requestUri.path, '/rest/v1/rpc/submit_fee_payment');
    expect(body, {'p_receipt_path': 'uid/receipt.pdf', 'p_note': null});
  });

  test('fee submission surfaces receipt and pending errors', () async {
    for (final entry in {
      'receipt_required': 'receipt_required',
      'already_pending': 'already_pending',
      'not_club': 'not_club',
      'club_terminated': 'club_terminated',
    }.entries) {
      response = {'ok': false, 'code': entry.key};
      await expectLater(
        repo.submitFeePayment('uid/receipt.pdf', null),
        throwsA(
          isA<AppException>().having(
            (error) => error.code,
            'code',
            entry.value,
          ),
        ),
      );
    }
  });

  test(
    'treasury history parses every status and sends a null filter',
    () async {
      response = [
        for (final status in [
          'pending',
          'success',
          'failed',
          'void',
          'rejected',
        ])
          {
            'payment_id': 'payment-$status',
            'amount': 50,
            'status': status,
            'method': 'transfer',
            'created_at': '2026-12-07T12:00:00Z',
            'receipt_path': 'uid/receipt.pdf',
            'review_note': 'Checked',
            'club_no': 'BBSA-K001',
            'club_name': 'Kelab',
          },
      ];
      final list = await repo.paymentQueue(null);
      expect(requestUri.path, '/rest/v1/rpc/payment_queue');
      expect(body, {'p_status': null});
      expect(list.map((payment) => payment.status), [
        PaymentStatus.pending,
        PaymentStatus.success,
        PaymentStatus.failed,
        PaymentStatus.voided,
        PaymentStatus.rejected,
      ]);
      expect(list.first.reviewNote, 'Checked');
      expect(list.first.memberNo, 'BBSA-K001');
      expect(list.first.name, 'Kelab');
      expect(list.first.receiptPath, 'uid/receipt.pdf');
    },
  );

  test('treasury surfaces permission and latest-payment errors', () async {
    statusCode = 403;
    response = {'code': '42501', 'message': 'permission denied'};
    await expectLater(
      repo.paymentQueue('pending'),
      throwsA(
        isA<AppException>().having(
          (error) => error.code,
          'code',
          'not_authorized',
        ),
      ),
    );
    statusCode = 200;
    requests = [];
    responses = {};
    response = {'ok': false, 'code': 'not_latest'};
    await expectLater(
      repo.voidPayment('payment', 'Correction'),
      throwsA(
        isA<AppException>().having((error) => error.code, 'code', 'not_latest'),
      ),
    );
    expect(body, {'p_payment_id': 'payment', 'p_note': 'Correction'});
  });

  test('recording a cash payment returns its confirmation status', () async {
    response = {'ok': true, 'status': 'pending'};
    expect(
      await repo.recordPayment('BBSA-K001', 'cash', null, null),
      PaymentStatus.pending,
    );
    expect(requestUri.path, '/rest/v1/rpc/record_payment');
    expect(body, {
      'p_club_no': 'BBSA-K001',
      'p_method': 'cash',
      'p_receipt_path': null,
      'p_note': null,
    });
  });

  test(
    'result save uses one RPC with typed numbers and existing links',
    () async {
      response = {'ok': true, 'saved': 1, 'published': true, 'rev': 8};
      final rev = await repo.saveResults(
        'event',
        [
          ResultRow(
            position: 2,
            label: 'Pair',
            memberNos: ['bbsa-0002'],
            unresolvedMemberIds: ['existing'],
          ),
        ],
        publish: true,
        expectedRev: 7,
      );
      expect(rev, 8);
      expect(requestUri.path, '/rest/v1/rpc/save_results');
      expect(body, {
        'p_tournament_id': 'event',
        'p_rows': [
          {
            'position': 2,
            'entry_label': 'Pair',
            'member_nos': ['bbsa-0002'],
            'member_ids': ['existing'],
          },
        ],
        'p_publish': true,
        'p_expected_rev': 7,
      });
    },
  );

  test('result save passes server validation errors through', () async {
    response = {
      'ok': false,
      'code': 'member_not_found',
      'member_no': 'BBSA-0000',
    };
    await expectLater(
      repo.saveResults('event', [], publish: null, expectedRev: 0),
      throwsA(
        isA<AppException>()
            .having((e) => e.code, 'code', 'member_not_found')
            .having((e) => e.detail, 'detail', 'BBSA-0000'),
      ),
    );
    expect(body['p_rows'], isEmpty);
    expect(body['p_publish'], isNull);
  });

  test(
    'announcement saves an optional expiry and maps a check violation',
    () async {
      final fields = {
        'title': 'Makluman',
        'body': 'Pengumuman BBSA',
        'published_on': '2026-12-08',
        'expires_on': '2026-12-31',
      };
      response = {'id': 'news'};
      await repo.saveAnnouncement('news', fields);
      expect(method, 'PATCH');
      expect(requestUri.path, '/rest/v1/announcements');
      expect(requestUri.queryParameters['id'], 'eq.news');
      expect(body, fields);

      statusCode = 400;
      response = {'code': '23514', 'message': 'check constraint violation'};
      await expectLater(
        repo.saveAnnouncement(null, {...fields, 'expires_on': '2026-12-07'}),
        throwsA(
          isA<AppException>().having(
            (error) => error.code,
            'code',
            'announcement_expiry_order',
          ),
        ),
      );
    },
  );

  test('player search uses its RPC and maps insufficient privilege', () async {
    response = [
      {'member_no': 'BBSA-0001', 'full_name': 'Ali'},
    ];
    final players = await repo.searchMembers(' Ali ', limit: 5);
    expect(requestUri.path, '/rest/v1/rpc/search_members');
    expect(body, {'p_query': 'Ali', 'p_limit': 5});
    expect(players.single.memberNo, 'BBSA-0001');
    expect(players.single.fullName, 'Ali');
    expect(await repo.searchMembers(' A '), isEmpty);

    statusCode = 403;
    response = {'code': '42501', 'message': 'permission denied'};
    await expectLater(
      repo.searchMembers('Ali'),
      throwsA(
        isA<AppException>().having((e) => e.code, 'code', 'not_authorized'),
      ),
    );
  });

  test(
    'member and admin tournament requests use overlap and preserve ordering',
    () async {
      response = [];
      final from = DateTime(2026, 12, 1);
      final to = DateTime(2026, 12, 31);
      await repo.tournaments(completed: false, from: from, to: to);
      expect(
        requestUri.queryParameters,
        containsPair('ends_on', 'gte.2026-12-01'),
      );
      expect(
        requestUri.queryParameters,
        containsPair('starts_on', 'lte.2026-12-31'),
      );
      expect(requestUri.queryParameters['order'], startsWith('sort.asc'));
      expect(requestUri.queryParameters['order'], contains('starts_on.asc'));

      await repo.adminTournaments(completed: true, to: to);
      expect(
        requestUri.queryParameters,
        containsPair('status', 'eq.completed'),
      );
      expect(
        requestUri.queryParameters,
        containsPair('starts_on', 'lte.2026-12-31'),
      );
      expect(requestUri.queryParameters, isNot(contains('ends_on')));
      expect(requestUri.queryParameters['order'], startsWith('starts_on.desc'));
    },
  );
}
