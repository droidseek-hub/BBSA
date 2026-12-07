import 'dart:convert';
import 'dart:io';

import 'package:bbsa_connect/data/models.dart';
import 'package:bbsa_connect/data/repository.dart';
import 'package:bbsa_connect/data/supabase_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late SupabaseRepository repo;
  late Object response;
  late int statusCode;
  late Uri requestUri;
  late String method;
  late Map<String, dynamic> body;

  setUp(() async {
    statusCode = 200;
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
      final payload = await utf8.decoder.bind(request).join();
      body = payload.isEmpty
          ? {}
          : (jsonDecode(payload) as Map<String, dynamic>?) ?? {};
      request.response
        ..statusCode = statusCode
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(response));
      await request.response.close();
    });
  });

  test(
    'access uses server permissions, position and acting position',
    () async {
      response = {
        'role': 'member',
        'position': 'penolong_bendahari',
        'acting_as': 'bendahari',
        'perms': ['payments.confirm', 'card.scan'],
      };
      final access = await repo.myAccess();
      expect(requestUri.path, '/rest/v1/rpc/my_access');
      expect(access.perms, {'payments.confirm', 'card.scan'});
      expect(access.position, 'penolong_bendahari');
      expect(access.actingAs, 'bendahari');
    },
  );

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

  for (final position in [null, 'ajk']) {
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
        'updated_at': '2026-12-07T12:00:00.123456Z',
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
      expect(info.updatedAt, DateTime.parse('2026-12-07T12:00:00.123456Z'));
      expect(info.updatedBy, 'test-member');

      response = {'id': 1};
      expect(await repo.updatePaymentInfo(info), isTrue);
      expect(method, 'PATCH');
      expect(requestUri.path, '/rest/v1/payment_info');
      expect(requestUri.queryParameters['id'], 'eq.1');
      expect(
        requestUri.queryParameters['updated_at'],
        'eq.2026-12-07T12:00:00.123456Z',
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
            'member_no': 'BBSA-0001',
            'full_name': 'Member',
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
      await repo.recordPayment('BBSA-0001', 'cash', null, null),
      PaymentStatus.pending,
    );
    expect(requestUri.path, '/rest/v1/rpc/record_payment');
    expect(body, {
      'p_member_no': 'BBSA-0001',
      'p_method': 'cash',
      'p_receipt_path': null,
      'p_note': null,
    });
  });

  test('current rankings keep tied ranks and filter by gender', () async {
    response = [
      {
        'season': 2026,
        'gender': 'L',
        'rank': 10,
        'full_name': 'First',
        'points': 50,
      },
      {
        'season': 2026,
        'gender': 'L',
        'rank': 10,
        'full_name': 'Second',
        'points': 50,
      },
      {
        'season': 2026,
        'gender': 'W',
        'rank': 1,
        'full_name': 'Other',
        'points': 100,
      },
    ];
    final list = await repo.rankings('L');
    expect(requestUri.path, '/rest/v1/rpc/top_rankings');
    expect(body, {'p_season': null});
    expect(list.map((entry) => entry.name), ['First', 'Second']);
    expect(list.map((entry) => entry.rank), [10, 10]);
    expect(list.first.season, 2026);
  });

  const input = ApplicationInput(
    fullName: 'Test Applicant',
    icNo: '900101-13-5678',
    phone: '+60 11-2233 4455',
    email: 'Applicant@example.com',
    gender: 'W',
  );

  test('submission uses the RPC and returns the server reference', () async {
    response = {'ok': true, 'reference': 'server-reference'};
    expect(await repo.submitApplication(input), 'server-reference');
    expect(requestUri.path, '/rest/v1/rpc/submit_application');
    expect(body, {
      'p_full_name': input.fullName,
      'p_ic_no': input.icNo,
      'p_phone': input.phone,
      'p_email': input.email,
      'p_gender': input.gender,
    });
  });

  test('submission preserves the error code and field', () async {
    response = {'ok': false, 'code': 'already_member', 'field': 'email'};
    await expectLater(
      repo.submitApplication(input),
      throwsA(
        isA<AppException>()
            .having((error) => error.code, 'code', 'already_member')
            .having((error) => error.detail, 'field', 'email'),
      ),
    );
  });

  test('status parses member number and review timestamp', () async {
    response = [
      {
        'status': 'approved',
        'member_no': 'BBSA-0002',
        'reviewed_at': '2026-12-07T12:00:00Z',
      },
    ];
    final result = await repo.applicationStatus(' reference ');
    expect(body, {'app_id': 'reference'});
    expect(result.status, ApplicationStatus.approved);
    expect(result.memberNo, 'BBSA-0002');
    expect(result.reviewedAt, DateTime.utc(2026, 12, 7, 12));
  });

  test('invalid and missing references use the same message', () async {
    final notFound = throwsA(
      isA<AppException>().having(
        (error) => error.code,
        'code',
        'application_reference_not_found',
      ),
    );
    response = {'code': '22P02', 'message': 'invalid uuid'};
    statusCode = 400;
    await expectLater(repo.applicationStatus('invalid'), notFound);
    response = [];
    statusCode = 200;
    await expectLater(repo.applicationStatus('missing'), notFound);
  });

  test(
    'approval sends optional fields and preserves an email failure',
    () async {
      response = {'ok': true, 'member_no': 'BBSA-0002', 'email_sent': false};
      final result = await repo.approveApplication(
        'reference',
        category: ' Ahli Biasa ',
        expiresOn: DateTime(2027, 12, 31),
      );
      expect(requestUri.path, '/functions/v1/members-admin');
      expect(body, {
        'action': 'approve_application',
        'application_id': 'reference',
        'category': 'Ahli Biasa',
        'expires_on': '2027-12-31',
      });
      expect(result.memberNo, 'BBSA-0002');
      expect(result.emailSent, isFalse);
    },
  );

  test('review conflicts use the application error code', () async {
    statusCode = 409;
    response = {'ok': false, 'code': 'not_pending'};
    await expectLater(
      repo.rejectApplication('reference', note: ' '),
      throwsA(
        isA<AppException>().having(
          (error) => error.code,
          'code',
          'application_not_pending',
        ),
      ),
    );
    expect(body, {
      'action': 'reject_application',
      'application_id': 'reference',
    });
  });

  test(
    'review of a missing application uses the application error code',
    () async {
      statusCode = 404;
      response = {'ok': false, 'code': 'not_found'};
      await expectLater(
        repo.approveApplication('reference'),
        throwsA(
          isA<AppException>().having(
            (error) => error.code,
            'code',
            'application_not_found',
          ),
        ),
      );
    },
  );

  test(
    'result save uses one RPC with typed numbers and existing links',
    () async {
      response = {'ok': true, 'saved': 1, 'published': true};
      await repo.saveResults('event', [
        ResultRow(
          position: 2,
          label: 'Pair',
          memberNos: ['bbsa-0002'],
          unresolvedMemberIds: ['existing'],
        ),
      ], publish: true);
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
      repo.saveResults('event', [], publish: null),
      throwsA(
        isA<AppException>()
            .having((e) => e.code, 'code', 'member_not_found')
            .having((e) => e.detail, 'detail', 'BBSA-0000'),
      ),
    );
    expect(body['p_rows'], isEmpty);
    expect(body['p_publish'], isNull);
  });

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
