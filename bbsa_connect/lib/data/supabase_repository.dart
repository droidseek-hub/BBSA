import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart' show NetworkAssetBundle;

import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';
import 'complaints.dart';
import 'photo_encoding.dart';
import 'clubs_api.dart';
import 'repository.dart';

/// BBSA backend on Supabase. Rules (eligibility, capacity, renewal, payment
/// confirmation) are enforced in the database and edge functions.
class SupabaseRepository implements Repository {
  SupabaseRepository(this._sb) {
    _sb.auth.onAuthStateChange.listen((s) {
      if (s.event == AuthChangeEvent.passwordRecovery) _recovery.add(null);
      if (s.event == AuthChangeEvent.signedOut) _signedOut.add(null);
    }, onError: (Object _) {});
  }


  static const _complaintBucket = 'complaint_files';

  Future<Map<String, dynamic>> _complaintRpc(
    String name, [
    Map<String, dynamic> params = const {},
  ]) async {
    try {
      return await _mutation(name, params);
    } on AppException catch (e) {
      final code = switch (e.code) {
        'not_found' when name == 'complaint_status' =>
          'complaint_ticket_not_found',
        'bad_body' when name == 'reply_complaint' => 'complaint_bad_reply',
        'bad_name' ||
        'bad_phone' ||
        'bad_title' ||
        'bad_body' ||
        'bad_club' ||
        'too_many' ||
        'busy' ||
        'not_found' ||
        'closed' ||
        'too_many_files' ||
        'no_file' ||
        'not_club' ||
        'not_authorized' ||
        'bad_status' => 'complaint_${e.code}',
        _ => e.code,
      };
      throw AppException(code);
    }
  }

  @override
  Future<ComplaintSubmission> submitComplaint({
    required String name, required String? phone, required String title,
    required String body, String? clubId,
  }) async {
    final row = await _complaintRpc('submit_complaint', {
      'p_sender_name': name, 'p_sender_phone': phone, 'p_title': title,
      'p_body': body, 'p_club_id': clubId,
    });
    return (id: row['complaint_id'] as String, ticket: row['ticket'] as String,
        uploadCode: row['upload_code'] as String);
  }

  @override
  Future<void> attachComplaintFile(String id, String uploadCode, String path) async {
    await _complaintRpc('attach_complaint_file', {
      'p_complaint_id': id, 'p_upload_code': uploadCode, 'p_path': path,
    });
  }

  @override
  Future<String> uploadComplaintFile(String id, String uploadCode, String name, Uint8List bytes) => _guard(() async {
    if (bytes.length > complaintFileLimit) throw const AppException('complaint_file_size');
    final path = '$id/$uploadCode-$name';
    await _sb.storage.from(_complaintBucket).uploadBinary(
      path, bytes, fileOptions: FileOptions(contentType: _mime(name.split('.').last), upsert: false),
    );
    return path;
  });

  @override
  Future<Complaint> complaintStatus(String ticket) async => Complaint.fromJson(
    (await _complaintRpc('complaint_status', {'p_ticket': ticket}))['complaint'] as Map<String, dynamic>,
  );

  @override
  Future<List<Complaint>> myClubComplaints() async =>
    ((await _complaintRpc('my_club_complaints'))['complaints'] as List)
        .cast<Map<String, dynamic>>().map(Complaint.fromJson).toList();

  @override
  Future<OfficerComplaints> officerComplaints() => _guard(() async {
    final memberId = await _sb.rpc('my_member_id') as String?;
    final complaints = <Complaint>[];
    const pageSize = 250;
    for (var offset = 0; ; offset += pageSize) {
      final rows = await _sb.from('complaints')
          .select('*,club:clubs(name),complaint_files(id,path,name,size),complaint_replies(id,body,author_member_id,created_at)')
          .order('created_at', ascending: false).order('id').range(offset, offset + pageSize - 1);
      complaints.addAll(rows.map(Complaint.fromJson));
      if (rows.length < pageSize) break;
    }
    return (complaints: complaints, memberId: memberId);
  });

  @override
  Future<void> replyComplaint(String id, String body) async {
    await _complaintRpc('reply_complaint', {'p_complaint_id': id, 'p_body': body});
  }

  @override
  Future<void> deleteComplaintReply(String id) => _guard(() async {
    await _sb.from('complaint_replies').delete().eq('id', id);
  });

  @override
  Future<void> setComplaintStatus(String id, ComplaintStatus status) async {
    await _complaintRpc('set_complaint_status', {'p_complaint_id': id, 'p_status': status.name});
  }

  @override
  Future<void> deleteComplaint(String id) => _guard(() async {
    final bucket = _sb.storage.from(_complaintBucket);
    final files = await bucket.list(path: id);
    if (files.isNotEmpty) await bucket.remove([for (final file in files) '$id/${file.name}']);
    await _sb.from('complaints').delete().eq('id', id);
  });

  @override
  Future<String> complaintFileUrl(String path) =>
      _guard(() => _sb.storage.from(_complaintBucket).createSignedUrl(path, 300));

  @override
  Future<void> updateClub(String number, Map<String, String?> fields) => _guard(() async {
    try {
      final rows = await _sb.from('clubs').update(fields)
          .eq('club_no', number).select('club_no');
      if (rows.isEmpty) throw const AppException('not_authorized');
    } on PostgrestException catch (error) {
      if (error.code == '22023' && error.message == 'invalid_phone') {
        throw const AppException('invalid_phone');
      }
      if (error.code == '23505') throw const AppException('phone_taken');
      rethrow;
    }
  });

  @override
  Future<void> deleteClub(String number) => _guard(() async {
    try {
      final rows = await _sb.from('clubs').delete()
          .eq('club_no', number).select('club_no');
      if (rows.isEmpty) throw const AppException('not_authorized');
    } on PostgrestException catch (error) {
      if (error.code == '23503') {
        final description = '${error.message} ${error.details}';
        if (description.contains('payments_club_id_fkey')) {
          throw const AppException('club_has_payments');
        }
        if (description.contains('tournaments_host_club_id_fkey')) {
          throw const AppException('club_hosts_tournaments');
        }
      }
      rethrow;
    }
  });

  @override
  Future<Club?> myClub() => _guard(() async {
    final row = await _sb.rpc('my_club') as Map<String, dynamic>?;
    return row == null ? null : Club.fromJson(row);
  });

  @override
  Future<List<Club>> listClubs(String query) => _guard(() async {
    final rows = await _sb.rpc('list_clubs', params: {'p_query': query.trim()}) as List;
    if (rows.isEmpty) return [];
    final logos = await _sb.from('clubs').select('club_no, logo_path')
        .inFilter('club_no', [for (final row in rows) row['club_no'] as String]);
    final byNumber = {for (final row in logos) row['club_no']: row['logo_path']};
    return [
      for (final row in rows)
        Club.fromJson({...row as Map<String, dynamic>, 'logo_path': byNumber[row['club_no']]}),
    ];
  });

  @override
  Future<Club?> verifyClub(String number) => _guard(() async {
    final rows = await _sb.rpc('verify_club', params: {'p_club_no': number}) as List;
    return rows.isEmpty ? null : Club.fromJson(rows.first as Map<String, dynamic>);
  });

  @override
  Future<String> createClub(Map<String, String> fields) => _guard(() async {
    final response = await _sb.functions.invoke('members-admin', body: {...fields, 'action': 'create_club'});
    final row = response.data as Map<String, dynamic>;
    if (row['ok'] != true) throw AppException(row['code'] as String? ?? 'error_generic');
    invalidatePublicClubs();
    return row['club_no'] as String;
  });

  @override
  Future<void> terminateClub(String number, String reason) async {
    await _mutation('terminate_club', {'p_club_no': number, 'p_reason': reason});
    invalidatePublicClubs();
  }

  @override
  Future<void> reinstateClub(String number) async {
    await _mutation('reinstate_club', {'p_club_no': number});
    invalidatePublicClubs();
  }

  @override
  Future<EntryResponse> registerEntry(String id, String name, String phone, List<EntryPlayer> players, {String? payMethod}) => _guard(() async {
    final row = await _sb.rpc('register_entry', params: {
      'p_tournament_id': id, 'p_team_name': name, 'p_contact_phone': phone,
      'p_pay_method': payMethod,
      'p_players': players.map((player) => player.toJson()).toList(),
    });
    return EntryResponse.fromJson(row as Map<String, dynamic>);
  });

  @override
  Future<Map<String, dynamic>> entryPayment(String call, String id, String code,
      [Map<String, dynamic> fields = const {}]) => _guard(() async {
    final row = await _sb.rpc(call, params: {
      'p_entry_id': id, 'p_pay_code': code, ...fields,
    }) as Map<String, dynamic>;
    if (row['ok'] != true) throw AppException(row['code'] as String);
    return row['payment'] as Map<String, dynamic>? ?? {};
  });

  @override
  Future<List<Map<String, dynamic>>> entryPayments(String tournamentId) =>
      _guard(() async => await _sb.from('entry_payments')
          .select('entry_id, method, amount, receipt_at, receipt_path, paid_at')
          .eq('tournament_id', tournamentId));

  @override
  Future<void> markEntryPaid(String id, bool paid, String? method) =>
      _mutation('mark_entry_paid', {
        'p_entry_id': id, 'p_paid': paid, 'p_method': method,
      });

  @override
  Future<String> paymentFileUrl(String bucket, String path) =>
      _guard(() => _sb.storage.from(bucket).createSignedUrl(path, 600));

  @override
  Future<void> uploadEntryReceipt(String path, Uint8List bytes, String type) =>
      _guard(() async {
        await _sb.storage.from('entry_receipts').uploadBinary(path, bytes,
            fileOptions: FileOptions(contentType: type, cacheControl: '31536000', upsert: false));
      });

  @override
  Future<Map<String, dynamic>> aboutPage() => _guard(() async {
    final row = await _sb.from('about_page').select().eq('id', 1).maybeSingle() ?? <String, dynamic>{};
    if (row['photo_path'] case final String path when path.isNotEmpty) {
      row['photo_url'] = _sb.storage.from('about').getPublicUrl(path);
    }
    return row;
  });

  @override
  Future<List<Map<String, dynamic>>> clubPresidents() => _guard(() async {
    final rows = await _sb.from('club_presidents').select('id,name,club_name,photo_path,sort')
        .order('sort', ascending: true).order('name', ascending: true);
    for (final row in rows) {
      if (row['photo_path'] case final String path when path.isNotEmpty) {
        row['photo_url'] = _sb.storage.from('about').getPublicUrl(path);
      }
    }
    return rows;
  });

  @override
  Future<void> moveClubPresident(String id, int sort) => _guard(() async {
    final rows = await _sb.from('club_presidents').update({'sort': sort}).eq('id', id).select('id');
    if (rows.isEmpty) throw const AppException('not_authorized');
  });

  @override
  Future<void> deleteClubPresident(String id, String? oldPhoto) => _guard(() async {
    final rows = await _sb.from('club_presidents').delete().eq('id', id).select('id');
    if (rows.isEmpty) throw const AppException('not_authorized');
    if (oldPhoto != null) await _removeAboutPhoto(oldPhoto);
  });

  Future<void> _removeAboutPhoto(String path) async {
    try {
      await _sb.storage.from('about').remove([path]);
    } catch (_) {
      // Cleanup must not change the outcome of the row write.
    }
  }

  @override
  Future<void> saveClubPresident(String? id, Map<String, dynamic> fields, Uint8List? photo, String? oldPhoto) =>
      _savePortrait('president', photo, oldPhoto, (path) async {
        final table = _sb.from('club_presidents');
        final data = {...fields, 'photo_path': ?path};
        final write = id == null ? table.insert(data) : table.update(data).eq('id', id);
        final rows = await write.select('id');
        if (rows.isEmpty) throw const AppException('not_authorized');
      });

  @override
  Future<void> saveAbout(Map<String, dynamic> fields, Uint8List? photo, String? oldPhoto) =>
      _savePortrait('leader', photo, oldPhoto, (path) async {
        final row = await _sb.from('about_page')
            .update({...fields, 'photo_path': ?path})
            .eq('id', 1).select('id').maybeSingle();
        if (row == null) throw const AppException('not_authorized');
      });

  Future<void> _savePortrait(String prefix, Uint8List? photo, String? oldPhoto,
      Future<void> Function(String?) save) =>
      _guard(() async {
        final bucket = _sb.storage.from('about');
        final path = photo == null ? null : '${prefix}_${DateTime.now().microsecondsSinceEpoch}.jpg';
        if (path != null) {
          await bucket.uploadBinary(path, photo!,
              fileOptions: const FileOptions(contentType: 'image/jpeg', cacheControl: '31536000'));
        }
        try {
          await save(path);
        } catch (error) {
          if (path != null) await _removeAboutPhoto(path);
          if (error is PostgrestException && error.code == '22023' &&
              const {'bad_name', 'bad_club_name'}.contains(error.message)) {
            throw AppException(error.message);
          }
          if (error is PostgrestException && error.code == '22001') throw const AppException('about_too_long');
          rethrow;
        }
        if (path != null && oldPhoto != null && oldPhoto != path) {
          await _removeAboutPhoto(oldPhoto);
        }
      });

  @override
  Future<List<PublicEntry>> publicEntries(String id) => _guard(() async {
    final rows = await _sb.rpc('public_entries', params: {'p_tournament_id': id}) as List;
    return [for (final row in rows) PublicEntry.fromJson(row as Map<String, dynamic>)];
  });

  @override
  Future<List<CalendarTournament>> takwim(int? year) => _guard(() async {
    final rows = await _sb.rpc('takwim', params: {'p_year': year}) as List;
    return [for (final row in rows) CalendarTournament.fromJson(row as Map<String, dynamic>)];
  });

  @override
  Future<void> cancelEntry(String id) async {
    await _mutation('cancel_entry', {'p_entry_id': id});
  }

  Future<List<PublicClub>>? _publicClubs;

  void invalidatePublicClubs() => _publicClubs = null;

  @override
  Future<List<PublicClub>> publicClubs() {
    if (_publicClubs case final cached?) return cached;
    late final Future<List<PublicClub>> request;
    request = _guard(() async {
      final rows = await _sb.rpc('public_clubs') as List;
      return List<PublicClub>.unmodifiable(
        rows.cast<Map<String, dynamic>>().map(PublicClub.fromJson),
      );
    }).catchError((Object error, StackTrace stack) {
      if (identical(_publicClubs, request)) invalidatePublicClubs();
      Error.throwWithStackTrace(error, stack);
    });
    return _publicClubs = request;
  }

  @override
  Future<OfficerDashboard> officerDashboard() => _guard(() async {
    final row = await _sb.rpc('officer_dashboard') as Map<String, dynamic>;
    if (row['ok'] == false) {
      throw AppException(row['code'] as String? ?? 'error_generic');
    }
    return OfficerDashboard.fromJson(row);
  });

  @override
  String galleryUrl(String path) => _sb.storage.from(_bucket).getPublicUrl(path);

  @override
  Future<void> cancelTournament(String id, String reason) async {
    await _mutation('cancel_tournament', {'p_id': id, 'p_reason': reason});
  }

  @override
  Future<String?> tournamentAlbum(String id, int year) async =>
      (await takwim(year)).where((row) => row.id == id).firstOrNull?.albumId;

  @override
  Future<List<Tournament>> hostedTournaments() => _guard(() async {
    final user = _sb.auth.currentUser;
    if (user == null) throw const AppException('not_authorized');
    final club = await _sb.from('clubs').select('id').eq('user_id', user.id).maybeSingle();
    if (club == null) return [];
    final rows = await _sb.from('tournaments').select()
        .eq('host_club_id', club['id'] as String).order('starts_on', ascending: false);
    return rows.map(Tournament.fromJson).toList();
  });

  @override
  Future<void> changeClubLogo(Club club, Uint8List? png, {required bool own}) =>
      _guard(() async {
    if (own && club.state == 'ditamatkan') throw const AppException('club_not_active');
    final query = _sb.from('clubs').select('id, logo_path').eq('club_no', club.number);
    final user = _sb.auth.currentUser;
    if (own && user == null) throw const AppException('logo_not_club');
    final row = await (own ? query.eq('user_id', user!.id) : query).maybeSingle();
    if (row == null) throw AppException(own ? 'logo_not_club' : 'club_not_found');
    final id = row['id'] as String;
    final old = row['logo_path'] as String?;
    final storage = _sb.storage.from(_bucket);
    String? next;
    if (png != null) {
      final timestamp = DateTime.now().microsecondsSinceEpoch;
      next = 'club-logos/$id/$timestamp.png';
      try {
        await storage.uploadBinary(next, png, fileOptions: const FileOptions(contentType: 'image/png', cacheControl: '31536000'));
      } on StorageException catch (error) {
        if (error.statusCode == '400' || error.statusCode == '413' || error.statusCode == '415') {
          throw const AppException('bad_image');
        }
        rethrow;
      }
    }

    Future<void> remove(String? path) async {
      if (path == null) return;
      try {
        await storage.remove([path]);
      } catch (_) {
        // The storage cleanup does not affect the saved logo.
      }
    }

    String? previous = old;
    try {
      if (own) {
        final result = await _sb.rpc('set_my_club_logo', params: {'p_path': next}) as Map;
        if (result['ok'] != true) {
          final code = result['code'] as String?;
          throw AppException(code == 'not_club' ? 'logo_not_club' : code ?? 'error_generic');
        }
        previous = result['old_path'] as String?;
      } else {
        final update = _sb.from('clubs').update({'logo_path': next}).eq('id', id);
        final changed = await (old == null ? update.isFilter('logo_path', null) : update.eq('logo_path', old))
            .select('id').maybeSingle();
        if (changed == null) throw const AppException('logo_changed');
      }
    } on AppException {
      await remove(next);
      rethrow;
    } on PostgrestException catch (error) {
      if (error.code == '23514') {
        await remove(next);
        throw const AppException('bad_image');
      }
      rethrow;
    }
    invalidatePublicClubs();
    if (previous != next) await remove(previous);
  });

  Future<List<Tournament>> _parseTournaments(List<Map<String, dynamic>> rows) async {
    final clubs = rows.any((row) => row['host_club_id'] != null)
        ? {for (final club in await publicClubs()) club.id: club}
        : const <String, PublicClub>{};
    // Takwim retains host names after a club leaves the public directory.
    final missingHostYears = {
      for (final row in rows)
        if (row['host_club_id'] != null && !clubs.containsKey(row['host_club_id']))
          DateTime.parse(row['starts_on'] as String).year,
    };
    final calendar = await Future.wait(missingHostYears.map(takwim));
    final names = {for (final row in calendar.expand((year) => year)) row.id: row.hostName};
    return [
      for (final row in rows)
        Tournament.fromJson(row,
          hostName: clubs[row['host_club_id']]?.name ?? names[row['id']],
          hostLogoPath: clubs[row['host_club_id']]?.logoPath),
    ];
  }

  static const _bucket = 'gallery';
  final SupabaseClient _sb;
  final _recovery = StreamController<void>.broadcast();

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on AppException {
      rethrow;
    } on AuthException catch (_) {
      throw const AppException('login_failed');
    } on FunctionException catch (e) {
      final details = e.details;
      if (details is Map && details['code'] is String) {
        final code = details['code'] as String;
        final holder = details['holder'];
        throw AppException(code, code == 'position_taken' && holder is String ? holder : null);
      }
      throw const AppException('error_generic');
    } on PostgrestException catch (e) {
      if (e.code == '42501' || e.message.contains('not_authorized')) {
        throw const AppException('not_authorized');
      }
      if (e.message.contains('last_admin')) throw const AppException('last_admin');
      throw const AppException('error_generic');
    } catch (e) {
      final s = e.toString();
      if (s.contains('SocketException') || s.contains('Failed host lookup') || s.contains('ClientException')) {
        throw const AppException('error_network');
      }
      throw const AppException('error_generic');
    }
  }

  // ---------------------------------------------------------------- account
  @override
  Future<bool> restoreSession() async => _sb.auth.currentSession != null;

  @override
  Future<void> signIn(String identifier, String password) async {
    try {
      await _guard(() async {
        final res = await _sb.functions.invoke('login', body: {'identifier': identifier, 'password': password});
        final data = res.data as Map<String, dynamic>;
        if (data['ok'] != true) throw const AppException('login_failed');
        final session = data['session'];
        if (session != null) {
          await _sb.auth.recoverSession(jsonEncode(session));
        } else {
          await _sb.auth.setSession(data['refresh_token'] as String);
        }
        invalidatePublicClubs();
      });
    } on AppException catch (e) {
      // The login function answers 401 {code: invalid} / 400 {code: missing}.
      if (e.code == 'invalid' || e.code == 'missing') throw const AppException('login_failed');
      rethrow;
    }
  }

  @override
  Future<void> signOut() async {
    await _sb.auth.signOut();
    invalidatePublicClubs();
  }

  @override
  Future<String> requestPasswordReset(String identifier, String phoneLast4) => _guard(() async {
        final res = await _sb.functions
            .invoke('reset-password', body: {'identifier': identifier, 'phone_last4': phoneLast4});
        final data = res.data as Map<String, dynamic>;
        if (data['ok'] != true) throw AppException((data['code'] as String?) ?? 'not_verified');
        return data['email'] as String;
      });

  @override
  Future<void> updatePassword(String newPassword) =>
      _guard(() => _sb.auth.updateUser(UserAttributes(password: newPassword)));

  @override
  Stream<void> get passwordRecovery => _recovery.stream;

  final _signedOut = StreamController<void>.broadcast();

  @override
  Stream<void> get signedOut => _signedOut.stream;

  // ------------------------------------------------------------ tournaments
  @override
  Future<List<Tournament>> tournaments({required bool completed, DateTime? from, DateTime? to}) => _guard(() async {
        final base = _sb.from('tournaments').select();
        var query = completed
            ? base.eq('status', 'completed')
            : base.inFilter('status', ['upcoming', 'cancelled']);
        if (from != null) query = query.gte('ends_on', _day(from));
        if (to != null) query = query.lte('starts_on', _day(to));
        final rows = await query.order('sort', ascending: true).order('starts_on', ascending: !completed);
        return _parseTournaments(rows);
      });

  @override
  Future<Tournament> tournament(String id) =>
      _guard(() async {
        final row = await _sb.from('tournaments').select().eq('id', id).single();
        return (await _parseTournaments([row])).single;
      });

  @override
  Future<List<TournamentResult>> results(String tournamentId) => _guard(() async {
        final rows = await _sb
            .from('tournament_results')
            .select('position, entry_label')
            .eq('tournament_id', tournamentId)
            .order('position', ascending: true);
        return [for (final r in rows) TournamentResult(r['position'] as int, r['entry_label'] as String)];
      });

  // -------------------------------------------------------------------- fees
  @override
  Future<double> annualFee() => _guard(() async {
        final r = await _sb.from('fee_settings').select('annual_fee').single();
        return (r['annual_fee'] as num).toDouble();
      });

  @override
  Future<PaymentInfo> paymentInfo() => _guard(() async {
    final row = await _sb.from('payment_info')
        .select('bank_name, account_name, account_no, qr_path, instructions, updated_at, updated_by')
        .eq('id', 1).single();
    return PaymentInfo.fromJson(row);
  });

  @override
  Future<String?> paymentInfoEditorName(String memberId) => _guard(() async {
    final row = await _sb.from('members').select('full_name')
        .eq('id', memberId).maybeSingle();
    return row?['full_name'] as String?;
  });

  @override
  Future<String> paymentQrUrl(String path) => _guard(
    () => _sb.storage.from('payment_qr').createSignedUrl(path, 600),
  );

  @override
  Future<Uint8List> downloadPaymentQr(String path) => _guard(
    () => _sb.storage.from('payment_qr').download(path),
  );

  /// Returns whether any superseded QR was removed successfully.
  @override
  Future<bool> updatePaymentInfo(PaymentInfo info, {Uint8List? qrPng}) => _guard(() async {
    final bucket = _sb.storage.from('payment_qr');
    final oldPath = info.qrPath;
    String? newPath;
    if (qrPng != null) {
      if (qrPng.length > 2 * 1024 * 1024) {
        throw const AppException('payment_qr_too_large');
      }
      newPath = 'duitnow_${_uuid()}.png';
      await bucket.uploadBinary(newPath, qrPng,
        fileOptions: const FileOptions(contentType: 'image/png', cacheControl: '31536000'));
    }

    var update = _sb.from('payment_info').update({
      'bank_name': info.bankName,
      'account_name': info.accountName,
      'account_no': info.accountNo,
      'instructions': info.instructions,
      'qr_path': ?newPath,
    }).eq('id', 1);
    if (info.updatedAt case final updatedAt?) {
      update = update.eq('updated_at', updatedAt.toUtc().toIso8601String());
    }
    final saved = await update.select('id').maybeSingle();
    if (saved == null) {
      if (newPath != null) await bucket.remove([newPath]);
      throw const AppException('payment_info_changed');
    }
    if (newPath != null && oldPath != null) {
      try {
        await bucket.remove([oldPath]);
      } on StorageException {
        return false;
      }
    }
    return true;
  });

  @override
  Future<List<Payment>> payments() => _guard(() async {
        final rows = await _sb
            .from('payments')
            .select('id, amount, status, created_at, paid_at, method, review_note')
            .order('created_at', ascending: false);
        return rows.map(Payment.fromJson).toList();
      });


  Future<Map<String, dynamic>> _mutation(String name, Map<String, dynamic> params) => _guard(() async {
    final result = await _sb.rpc(name, params: params) as Map<String, dynamic>;
    if (result['ok'] != true) {
      throw AppException(result['code'] as String? ?? 'error_generic', result['field'] as String?);
    }
    return result;
  });

  @override
  Future<MemberAccess?> myAccess() => _guard(() async {
    try {
      final row = await _sb.rpc('my_access', params: {}) as Map<String, dynamic>?;
      return row == null ? null : MemberAccess.fromJson(row);
    } on AuthException catch (error) {
      if (_expiredAccess(error.statusCode, error.message)) {
        throw const AppException('access_expired');
      }
      rethrow;
    } on PostgrestException catch (error) {
      if (_expiredAccess(error.code, error.message)) {
        throw const AppException('access_expired');
      }
      rethrow;
    }
  });

  bool _expiredAccess(String? code, String message) =>
      code == '401' || code == 'PGRST301' || code == 'PGRST303' ||
      (code == '403' && message.toLowerCase().contains('jwt'));

  @override
  Future<String> uploadReceipt(Uint8List bytes, String extension) => _guard(() async {
    if (bytes.length > 5 * 1024 * 1024) throw const AppException('receipt_too_large');
    final path = '${_sb.auth.currentUser!.id}/${_uuid()}.$extension';
    await _sb.storage.from('receipts').uploadBinary(path, bytes, fileOptions: FileOptions(contentType: _mime(extension), cacheControl: '31536000'));
    return path;
  });

  @override
  Future<void> submitFeePayment(String path, String? note) async {
    await _mutation('submit_fee_payment', {'p_receipt_path': path, 'p_note': note});
  }

  @override
  Future<List<Payment>> paymentQueue(String? status) => _guard(() async {
    final rows = await _sb.rpc('payment_queue', params: {'p_status': status}) as List;
    return rows.cast<Map<String, dynamic>>().map(Payment.fromJson).toList();
  });

  @override
  Future<String> receiptUrl(String path) => _guard(() => _sb.storage.from('receipts').createSignedUrl(path, 300));

  @override
  Future<void> reviewPayment(String id, bool approve, String? note) async {
    await _mutation('review_payment', {'p_payment_id': id, 'p_approve': approve, 'p_note': note});
  }

  @override
  Future<PaymentStatus> recordPayment(String clubNo, String method, String? path, String? note) async {
    final result = await _mutation('record_payment', {
      'p_club_no': clubNo, 'p_method': method, 'p_receipt_path': path, 'p_note': note,
    });
    return PaymentStatus.values.byName(result['status'] as String);
  }

  @override
  Future<void> voidPayment(String id, String note) async {
    await _mutation('void_payment', {'p_payment_id': id, 'p_note': note});
  }

  @override
  Future<void> updateAnnualFee(double amount) => _guard(() async {
    await _sb.from('fee_settings').update({'annual_fee': amount}).eq('id', 1);
  });

  @override
  Future<List<Map<String, dynamic>>> positionHolders() =>
      _guard(() => _sb.from('association_committee').select().order('sort'));

  @override
  Future<String?> assignPosition(String memberNo, String? position) async {
    final result = await _mutation('assign_position', {'p_member_no': memberNo, 'p_position': position});
    return result['replaced_member_no'] as String?;
  }

  @override
  Future<List<Map<String, dynamic>>> auditEntries(String? table) => _guard(() async {
    final rows = await _sb.rpc('audit_entries', params: {'p_table': table, 'p_limit': 200}) as List;
    return rows.cast<Map<String, dynamic>>();
  });

  String _mime(String extension) => switch (extension) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' || 'webp' || 'heic' => 'image/$extension',
    'pdf' => 'application/pdf',
    _ => throw const AppException('invalid_file_type'),
  };

  // ------------------------------------------------------ association info
  @override
  Future<void> saveAnnouncement(String? id, Map<String, dynamic> fields) => _guard(() async {
    try {
      if (id == null) {
        await _sb.from('announcements').insert(fields);
      } else {
        await _sb.from('announcements').update(fields).eq('id', id).select('id').single();
      }
    } on PostgrestException catch (error) {
      if (error.code == '23514') throw const AppException('announcement_expiry_order');
      rethrow;
    }
  });

  @override
  Future<void> deleteAnnouncement(String id) => _guard(() async {
    await _sb.from('announcements').delete().eq('id', id).select('id').single();
  });

  @override
  Future<List<Announcement>> announcements() => _guard(() async {
        final rows = await _sb.from('announcements').select().order('published_on', ascending: false);
        return rows.map(Announcement.fromJson).toList();
      });

  @override
  Future<Announcement> announcement(String id) =>
      _guard(() async => Announcement.fromJson(await _sb.from('announcements').select().eq('id', id).single()));

  @override
  Future<List<AppNotification>> notifications() => _guard(() async {
        final rows = await _sb.from('notifications').select().order('created_at', ascending: false);
        final reads = await _sb.from('notification_reads').select('notification_id');
        final readIds = {for (final r in reads) r['notification_id'] as String};
        return [
          for (final r in rows)
            AppNotification(
              id: r['id'] as String,
              title: r['title'] as String,
              body: r['body'] as String? ?? '',
              linkType: r['link_type'] as String?,
              linkId: r['link_id'] as String?,
              createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
              read: readIds.contains(r['id']),
            ),
        ];
      });

  @override
  Future<void> markRead(String notificationId) => _guard(() async {
        await _sb.rpc('mark_notifications_read', params: {'p_ids': [notificationId]});
      });

  @override
  Future<List<Album>> albums() => _guard(() async {
        final rows = await _sb
            .from('gallery_albums')
            .select('id, title, event_date, cover_path, cover_thumb_path, tournament_id, tournaments(title), gallery_photos(count)')
            .order('event_date', ascending: false);
        final urls = await _albumUrls(
          rows.expand((row) => [
            row['cover_thumb_path'] as String?,
            row['cover_path'] as String?,
          ]).nonNulls,
        );
        return [
          for (final r in rows)
            Album(
              id: r['id'] as String,
              title: r['title'] as String,
              date: r['event_date'] == null ? null : DateTime.parse(r['event_date'] as String),
              coverUrl: urls[r['cover_thumb_path'] ?? r['cover_path']],
              coverFullUrl: urls[r['cover_path']],
              tournamentId: r['tournament_id'] as String?,
              tournamentTitle: r['tournaments']?['title'] as String?,
              coverPath: r['cover_path'] as String?,
              count: ((r['gallery_photos'] as List).firstOrNull?['count'] as int?) ?? 0,
            ),
        ];
      });

  @override
  Future<List<Photo>> photos(String albumId) => _guard(() async {
        final rows = await _sb.from('gallery_photos').select('path, thumb_path, caption').eq('album_id', albumId).order('sort', ascending: true);
        final urls = await _albumUrls(rows.expand((row) => [row['path'] as String, ?(row['thumb_path'] as String?)]));
        return [
          for (final row in rows)
            Photo(path: row['path'] as String, url: urls[row['path']] ?? '', caption: row['caption'] as String?, thumbUrl: urls[row['thumb_path']]),
        ];
      });

  Future<Map<String, String>> _albumUrls(Iterable<String> paths) async {
    return {for (final path in paths) path: _sb.storage.from('albums').getPublicUrl(path)};
  }

  @override
  Future<Uint8List> downloadPhoto(String path) => _guard(() async {
    final url = _sb.storage.from('albums').getPublicUrl(path);
    final bytes = await NetworkAssetBundle(Uri.parse(url)).load(url);
    return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  });

  @override
  Future<String> uploadAlbumPhoto(String albumId, Uint8List bytes, String extension) => _guard(() async {
    final path = '$albumId/${_uuid()}.$extension';
    final thumbnail = await resizePhoto(bytes, 480, 75);
    final bucket = _sb.storage.from('albums');
    await bucket.uploadBinary(path, bytes, fileOptions: FileOptions(contentType: _mime(extension), cacheControl: '31536000'));
    try {
      await bucket.uploadBinary(_thumbnailPath(path), thumbnail,
          fileOptions: const FileOptions(contentType: 'image/jpeg', cacheControl: '31536000'));
    } catch (_) {
      try {
        await bucket.remove([path]);
      } catch (_) {
        // Album deletion can clean up the orphan.
      }
      rethrow;
    }
    return path;
  });

  @override
  Future<List<CommitteeMember>> committee() => _guard(() async {
        final rows = await positionHolders();
        return [
          for (final r in rows)
            CommitteeMember(name: r['name'] as String, role: r['position'] as String, photoUrl: r['photo_url'] as String?),
        ];
      });

  @override
  Future<List<ContactChannel>> contacts() => _guard(() async {
        final rows = await _sb.from('contacts').select().order('sort', ascending: true).order('id', ascending: true);
        return [
          for (final r in rows)
            ContactChannel(
              id: r['id'] as String,
              kind: r['kind'] as String,
              label: r['label'] as String,
              value: r['value'] as String,
              sort: r['sort'] as int,
            ),
        ];
      });

  @override
  Future<void> saveContact(ContactChannel channel) => _guard(() async {
        final fields = {
          'kind': channel.kind,
          'label': channel.label,
          'value': channel.value,
        };
        if (channel.id case final id?) {
          await _sb.from('contacts').update(fields).eq('id', id);
        } else {
          await _sb.from('contacts').insert({...fields, 'sort': channel.sort});
        }
      });

  @override
  Future<void> deleteContact(String id) => _guard(() async {
        await _sb.from('contacts').delete().eq('id', id);
      });

  @override
  Future<void> reorderContacts(List<ContactChannel> channels) => _guard(() async {
        // Sort-only updates preserve contact details when another officer edits them.
        for (final (sort, channel) in channels.indexed) {
          if (channel.sort == sort) continue;
          final updated = await _sb.from('contacts')
              .update({'sort': sort})
              .eq('id', channel.id!)
              .eq('sort', channel.sort)
              .select('id')
              .maybeSingle();
          if (updated == null) throw const AppException('error_generic');
        }
      });

  // ---------------------------------------------------------------- officials
  @override
  Future<List<Tournament>> adminTournaments({required bool completed, DateTime? from, DateTime? to}) => _guard(() async {
        final base = _sb.from('tournaments').select('*, tournament_entries(count), tournament_results(count)')
            .eq('tournament_entries.status', 'confirmed');
        var query = completed
            ? base.eq('status', 'completed')
            : base.inFilter('status', ['upcoming', 'cancelled']);
        if (from != null) query = query.gte('ends_on', _day(from));
        if (to != null) query = query.lte('starts_on', _day(to));
        final rows = await query.order('starts_on', ascending: !completed);
        final tournaments = await _parseTournaments(rows);
        return [
          for (var i = 0; i < rows.length; i++)
            tournaments[i].withEntries(((rows[i]['tournament_entries'] as List).firstOrNull?['count'] as int?) ?? 0),
        ];
      });

  @override
  Future<String> saveTournament(String? id, Map<String, dynamic> fields) => _guard(() async {
        try {
          if (id == null) {
            final row = await _sb.from('tournaments').insert(fields).select('id').single();
            return row['id'] as String;
          }
          await _sb.from('tournaments').update(fields).eq('id', id);
          return id;
        } on PostgrestException catch (error) {
          if (error.code == '23514') throw const AppException('entry_fee_range');
          rethrow;
        }
      });

  @override
  Future<void> deleteTournament(String id) => _guard(() async {
        final row = await _sb.from('tournaments').select('image_url').eq('id', id).maybeSingle();
        await _sb.from('tournaments').delete().eq('id', id);
        await _removeStored(row?['image_url'] as String?);
      });

  @override
  Future<List<EntryRow>> tournamentEntries(String id) => _guard(() async {
    final rows = await _sb.rpc('entry_list', params: {'p_tournament_id': id}) as List;
    return [for (final row in rows) EntryRow.fromJson(row as Map<String, dynamic>)];
  });

  @override
  Future<List<PlayerSearchResult>> searchMembers(String query, {int limit = 20}) =>
      _guard(() async {
        final text = query.trim();
        if (text.runes.length < 2) return [];
        final rows = await _sb.rpc('search_members', params: {
          'p_query': text,
          'p_limit': limit,
        }) as List;
        return rows.cast<Map<String, dynamic>>().map(PlayerSearchResult.fromJson).toList();
      });

  @override
  Future<List<ResultRow>> adminResults(String tournamentId) => _guard(() async {
        final rows = await _sb
            .from('tournament_results')
            .select('position, entry_label, member_ids')
            .eq('tournament_id', tournamentId)
            .order('position', ascending: true);
        final ids = {for (final r in rows) ...(r['member_ids'] as List).cast<String>()};
        final nos = <String, String>{};
        if (ids.isNotEmpty) {
          final ms = await _sb.from('members').select('id, member_no').inFilter('id', ids.toList());
          for (final m in ms) {
            nos[m['id'] as String] = m['member_no'] as String;
          }
        }
        return [
          for (final r in rows)
            ResultRow(
              position: r['position'] as int,
              label: r['entry_label'] as String,
              memberNos: [for (final id in (r['member_ids'] as List).cast<String>()) ?nos[id]],
              memberIdsByNo: {
                for (final id in (r['member_ids'] as List).cast<String>())
                  if (nos[id] case final no?) no.toUpperCase(): id,
              },
              unresolvedMemberIds: (r['member_ids'] as List).cast<String>().where((id) => !nos.containsKey(id)).toList(),
            ),
        ];
      });

  @override
  Future<int> saveResults(String tournamentId, List<ResultRow> rows, {required bool? publish, required int expectedRev}) => _guard(() async {
        final result = await _sb.rpc('save_results', params: {
          'p_tournament_id': tournamentId,
          'p_rows': [
            for (final row in rows)
              {
                'position': row.position,
                'entry_label': row.label,
                'member_nos': row.memberNos,
                'member_ids': row.linkedMemberIds.toList(),
              },
          ],
          'p_publish': publish,
          'p_expected_rev': expectedRev,
        }) as Map;
        if (result['ok'] == true) return result['rev'] as int;
        final code = switch (result['code']) {
          'bad_position' => 'result_bad_position',
          'cancelled' => 'results_cancelled',
          final String code => code,
          _ => 'error_generic',
        };
        throw AppException(code, result['member_no'] as String?);
      });

  @override
  Future<String> uploadImage(Uint8List bytes, String extension, String folder) => _guard(() async {
        final path = '$folder/${_uuid()}.$extension';
        await _sb.storage.from(_bucket).uploadBinary(path, bytes,
            fileOptions: FileOptions(contentType: 'image/$extension', cacheControl: '31536000'));
        return _sb.storage.from(_bucket).getPublicUrl(path);
      });

  /// Deletes a gallery-bucket file given its public URL; other URLs are ignored.
  Future<void> _removeStored(String? url) async {
    if (url == null) return;
    const marker = '/object/public/$_bucket/';
    final i = url.indexOf(marker);
    if (i < 0) return;
    try {
      await _sb.storage.from(_bucket).remove([Uri.decodeComponent(url.substring(i + marker.length))]);
    } catch (_) {
      // The row is already gone; a leftover file is harmless.
    }
  }

  @override
  Future<String> saveAlbum(String? id, {required String title, DateTime? date, String? coverUrl, String? tournamentId}) => _guard(() async {
        final cover = coverUrl == null || id == null ? null : await _sb.from('gallery_photos')
            .select('thumb_path').eq('album_id', id).eq('path', coverUrl).maybeSingle();
        final fields = {
          'cover_thumb_path': cover?['thumb_path'],
          'title': title.trim(),
          'event_date': date == null ? null : _day(date),
          'cover_path': coverUrl,
          'tournament_id': tournamentId,
        };
        if (id == null) {
          final row = await _sb.from('gallery_albums').insert(fields).select('id').single();
          return row['id'] as String;
        }
        await _sb.from('gallery_albums').update(fields).eq('id', id);
        return id;
      });

  @override
  Future<void> deleteAlbum(String id) => _guard(() async {
        final bucket = _sb.storage.from('albums');
        const pageSize = 100;
        final folders = [id];
        final paths = <String>[];
        while (folders.isNotEmpty) {
          final folder = folders.removeLast();
          for (var offset = 0; ; offset += pageSize) {
            final objects = await bucket.list(
              path: folder,
              searchOptions: SearchOptions(limit: pageSize, offset: offset),
            );
            for (final object in objects) {
              final path = '$folder/${object.name}';
              if (object.id == null) {
                folders.add(path);
              } else {
                paths.add(path);
              }
            }
            if (objects.length < pageSize) break;
          }
        }
        for (var offset = 0; offset < paths.length; offset += pageSize) {
          await bucket.remove(paths.sublist(offset, min(offset + pageSize, paths.length)));
        }
        await _sb.from('gallery_albums').delete().eq('id', id);
      });

  @override
  Future<List<AdminPhoto>> adminPhotos(String albumId) => _guard(() async {
        final rows = await _sb
            .from('gallery_photos')
            .select('id, path, thumb_path')
            .eq('album_id', albumId)
            .order('sort', ascending: true);
        final urls = await _albumUrls(rows.expand((row) => [row['path'] as String, ?(row['thumb_path'] as String?)]));
        return [
          for (final row in rows)
            AdminPhoto(id: row['id'] as String, path: row['path'] as String, url: urls[row['path']] ?? '', thumbPath: row['thumb_path'] as String?, thumbUrl: urls[row['thumb_path']]),
        ];
      });

  @override
  Future<void> addPhotos(String albumId, List<String> urls) => _guard(() async {
        if (urls.isEmpty) return;
        final last = await _sb
            .from('gallery_photos')
            .select('sort')
            .eq('album_id', albumId)
            .order('sort', ascending: false)
            .limit(1);
        var sort = last.isEmpty ? 0 : last.first['sort'] as int;
        await _sb.from('gallery_photos').insert([
          for (final u in urls) {'album_id': albumId, 'path': u, 'thumb_path': _thumbnailPath(u), 'sort': ++sort},
        ]);
        // First photos of an album without a cover become its cover.
        await _sb.from('gallery_albums').update({'cover_path': urls.first, 'cover_thumb_path': _thumbnailPath(urls.first)}).eq('id', albumId).isFilter('cover_path', null);
      });

  StaffMember _staff(Map<String, dynamic> r) => StaffMember(
        memberNo: r['member_no'] as String,
        fullName: r['full_name'] as String,
        role: r['role'] as String,
        position: r['position'] as String?,
      );

  @override
  Future<StaffMember> createMember(NewMemberInput i) => _guard(() async {
        final res = await _sb.functions.invoke('members-admin', body: {
          'action': 'create',
          'full_name': i.fullName,
          'phone': i.phone,
          'email': i.email,
          'gender': i.gender,
          'category': i.category,
          'role': i.role,
          'position': i.position,
          'expires_on': i.expiresOn == null ? null : _day(i.expiresOn!),
          'password': i.password,
        });
        final data = res.data as Map<String, dynamic>;
        if (data['ok'] != true) throw AppException((data['code'] as String?) ?? 'error_generic');
        return _staff(data);
      });

  @override
  Future<void> deletePhoto(AdminPhoto photo) => _guard(() async {
        await _sb.storage.from('albums').remove([photo.path, ?photo.thumbPath]);
        await _sb.from('gallery_albums').update({'cover_path': null, 'cover_thumb_path': null}).eq('cover_path', photo.path);
        await _sb.from('gallery_photos').delete().eq('id', photo.id);
      });
}

/// yyyy-mm-dd for date columns.
String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Random v4 UUID for uploaded image paths.
String _uuid() {
  final rnd = Random.secure();
  final b = List<int>.generate(16, (_) => rnd.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

String _thumbnailPath(String path) => '${path.substring(0, path.lastIndexOf('.'))}_t.jpg';
