import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';
import 'repository.dart';

/// BBSA backend on Supabase. Rules (eligibility, capacity, renewal, payment
/// confirmation) are enforced in the database and edge functions.
class SupabaseRepository implements Repository {
  SupabaseRepository(this._sb) {
    _sb.auth.onAuthStateChange.listen((s) {
      if (s.event == AuthChangeEvent.passwordRecovery) _recovery.add(null);
    });
  }

  final SupabaseClient _sb;
  final _recovery = StreamController<void>.broadcast();
  Member? _me;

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
        throw AppException(details['code'] as String);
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
  Future<Member?> restoreSession() async {
    if (_sb.auth.currentSession == null) return null;
    try {
      return await currentMember();
    } on AppException {
      return null;
    }
  }

  @override
  Future<Member> signIn(String identifier, String password) async {
    try {
      return await _guard(() async {
        final res = await _sb.functions.invoke('login', body: {'identifier': identifier, 'password': password});
        final data = res.data as Map<String, dynamic>;
        if (data['ok'] != true) throw const AppException('login_failed');
        await _sb.auth.setSession(data['refresh_token'] as String);
        return currentMember();
      });
    } on AppException catch (e) {
      // The login function answers 401 {code: invalid} / 400 {code: missing}.
      if (e.code == 'invalid' || e.code == 'missing') throw const AppException('login_failed');
      rethrow;
    }
  }

  @override
  Future<void> signOut() async {
    _me = null;
    await _sb.auth.signOut();
  }

  @override
  Future<Member> currentMember() => _guard(() async {
        final uid = _sb.auth.currentUser?.id;
        if (uid == null) throw const AppException('login_failed');
        final row = await _sb.from('members').select().eq('user_id', uid).single();
        return _me = Member.fromJson(row);
      });

  @override
  Future<String> submitApplication(ApplicationInput i) => _guard(() async {
        final data = await _sb.rpc('submit_application', params: {
          'p_full_name': i.fullName,
          'p_ic_no': i.icNo,
          'p_phone': i.phone,
          'p_email': i.email,
          'p_gender': i.gender,
        }) as Map<String, dynamic>;
        if (data['ok'] != true) throw AppException(data['code'] as String, data['field'] as String?);
        return data['reference'] as String;
      });

  @override
  Future<ApplicationStatusResult> applicationStatus(String reference) => _guard(() async {
        try {
          final rows = await _sb.rpc('application_status', params: {'app_id': reference.trim()}) as List;
          if (rows.isEmpty) throw const AppException('application_reference_not_found');
          final row = rows.first as Map<String, dynamic>;
          final reviewedAt = row['reviewed_at'] as String?;
          return ApplicationStatusResult(
            status: ApplicationStatus.values.byName(row['status'] as String),
            memberNo: row['member_no'] as String?,
            reviewedAt: reviewedAt == null ? null : DateTime.parse(reviewedAt),
            reviewNote: row['review_note'] as String?,
          );
        } on PostgrestException catch (e) {
          if (e.code == '22P02') throw const AppException('application_reference_not_found');
          rethrow;
        }
      });

  @override
  Future<List<PendingApplication>> pendingApplications() => _guard(() async {
        final rows = await _sb
            .from('applications')
            .select('id, full_name, ic_no, phone, email, gender, category, submitted_at')
            .eq('status', 'pending')
            .order('submitted_at', ascending: true);
        return rows.map(PendingApplication.fromJson).toList();
      });

  @override
  Future<ApplicationApproval> approveApplication(String id, {String? category, DateTime? expiresOn}) async {
    final data = await _reviewApplication({
      'action': 'approve_application',
      'application_id': id,
      if (category != null && category.trim().isNotEmpty) 'category': category.trim(),
      if (expiresOn != null) 'expires_on': _day(expiresOn),
    });
    return ApplicationApproval(memberNo: data['member_no'] as String, emailSent: data['email_sent'] == true);
  }

  @override
  Future<void> rejectApplication(String id, {String? note}) async {
    await _reviewApplication({
      'action': 'reject_application',
      'application_id': id,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    });
  }

  Future<Map<String, dynamic>> _reviewApplication(Map<String, dynamic> body) async {
    try {
      return await _guard(() async {
        final res = await _sb.functions.invoke('members-admin', body: body);
        final data = res.data as Map<String, dynamic>;
        if (data['ok'] != true) throw AppException((data['code'] as String?) ?? 'error_generic');
        return data;
      });
    } on AppException catch (e) {
      if (e.code == 'not_found' || e.code == 'not_pending') {
        throw AppException('application_${e.code}');
      }
      rethrow;
    }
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

  @override
  Future<Member> uploadPhoto(Uint8List bytes, String extension) => _guard(() async {
        final uid = _sb.auth.currentUser!.id;
        final path = '$uid/photo_${DateTime.now().millisecondsSinceEpoch}.$extension';
        await _sb.storage.from('avatars').uploadBinary(path, bytes,
            fileOptions: FileOptions(contentType: 'image/$extension', upsert: true));
        final url = _sb.storage.from('avatars').getPublicUrl(path);
        await _sb.from('members').update({'photo_url': url}).eq('user_id', uid);
        return currentMember();
      });

  // ------------------------------------------------------------ tournaments
  @override
  Future<List<Tournament>> tournaments({required bool completed}) => _guard(() async {
        final rows = await _sb
            .from('tournaments')
            .select()
            .eq('status', completed ? 'completed' : 'upcoming')
            .order('sort', ascending: true)
            .order('starts_on', ascending: !completed);
        return rows.map(Tournament.fromJson).toList();
      });

  @override
  Future<Tournament> tournament(String id) =>
      _guard(() async => Tournament.fromJson(await _sb.from('tournaments').select().eq('id', id).single()));

  @override
  Future<List<TournamentResult>> results(String tournamentId) => _guard(() async {
        final rows = await _sb
            .from('tournament_results')
            .select('position, entry_label')
            .eq('tournament_id', tournamentId)
            .order('position', ascending: true);
        return [for (final r in rows) TournamentResult(r['position'] as int, r['entry_label'] as String)];
      });

  @override
  Future<bool> isRegistered(String tournamentId) => _guard(() async {
        final me = _me ?? await currentMember();
        final rows = await _sb
            .from('registration_members')
            .select('registration_id')
            .eq('tournament_id', tournamentId)
            .eq('member_id', me.id);
        return rows.isNotEmpty;
      });

  @override
  Future<RegistrationResult> register(String tournamentId,
          {String? teamName, List<String> teammates = const []}) =>
      _guard(() async {
        final r = await _sb.rpc('register_for_tournament', params: {
          'p_tournament_id': tournamentId,
          'p_team_name': teamName,
          'p_teammates': teammates,
        }) as Map<String, dynamic>;
        return RegistrationResult(
          ok: r['ok'] == true,
          code: r['code'] as String?,
          memberNo: r['member_no'] as String?,
          teamSize: r['team_size'] as int?,
        );
      });

  // --------------------------------------------------------------- rankings
  @override
  Future<List<RankingEntry>> rankings(String gender) => _guard(() async {
        final rows = await _sb
            .from('player_rankings')
            .select('full_name, points, rank')
            .eq('gender', gender)
            .order('rank', ascending: true)
            .limit(100);
        return [
          for (final r in rows)
            RankingEntry(rank: r['rank'] as int, name: r['full_name'] as String, points: r['points'] as int),
        ];
      });

  // -------------------------------------------------------------------- fees
  @override
  Future<double> annualFee() => _guard(() async {
        final r = await _sb.from('fee_settings').select('annual_fee').single();
        return (r['annual_fee'] as num).toDouble();
      });

  @override
  Future<List<Payment>> payments() => _guard(() async {
        final me = _me ?? await currentMember();
        final rows = await _sb
            .from('payments')
            .select('id, amount, status, created_at, paid_at')
            .eq('member_id', me.id)
            .order('created_at', ascending: false);
        return rows.map(Payment.fromJson).toList();
      });

  Future<Map<String, dynamic>> _pay(Map<String, dynamic> body) async {
    final res = await _sb.functions.invoke('payments', body: body);
    final data = res.data as Map<String, dynamic>;
    if (data['ok'] != true) throw AppException((data['code'] as String?) ?? 'error_generic');
    return data;
  }

  PaymentOutcome _outcome(Map<String, dynamic> d) => PaymentOutcome(
        PaymentStatus.values.byName(d['status'] as String),
        d['covers_until'] == null ? null : DateTime.parse(d['covers_until'] as String),
      );

  @override
  Future<PaymentStart> startPayment() => _guard(() async {
        final d = await _pay({'action': 'create'});
        return PaymentStart(
          paymentId: d['payment_id'] as String,
          amount: (d['amount'] as num).toDouble(),
          sandbox: d['sandbox'] == true,
          checkoutUrl: d['checkout_url'] as String?,
        );
      });

  @override
  Future<PaymentOutcome> completeSandboxPayment(String paymentId, PaymentStatus outcome) => _guard(() async {
        final o = _outcome(await _pay({'action': 'sandbox_complete', 'payment_id': paymentId, 'outcome': outcome.name}));
        if (o.status == PaymentStatus.success) await currentMember();
        return o;
      });

  @override
  Future<PaymentOutcome> paymentStatus(String paymentId) =>
      _guard(() async => _outcome(await _pay({'action': 'status', 'payment_id': paymentId})));

  // ------------------------------------------------------ association info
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
        final me = _me ?? await currentMember();
        await _sb.from('notification_reads').upsert({'notification_id': notificationId, 'member_id': me.id});
      });

  @override
  Future<List<Album>> albums() => _guard(() async {
        final rows = await _sb
            .from('gallery_albums')
            .select('id, title, event_date, cover_url, gallery_photos(count)')
            .order('event_date', ascending: false);
        return [
          for (final r in rows)
            Album(
              id: r['id'] as String,
              title: r['title'] as String,
              date: r['event_date'] == null ? null : DateTime.parse(r['event_date'] as String),
              coverUrl: r['cover_url'] as String?,
              count: ((r['gallery_photos'] as List).firstOrNull?['count'] as int?) ?? 0,
            ),
        ];
      });

  @override
  Future<List<Photo>> photos(String albumId) => _guard(() async {
        final rows = await _sb.from('gallery_photos').select('url, caption').eq('album_id', albumId).order('sort', ascending: true);
        return [for (final r in rows) Photo(url: r['url'] as String, caption: r['caption'] as String?)];
      });

  @override
  Future<List<CommitteeMember>> committee() => _guard(() async {
        final rows = await _sb.from('committee_members').select().order('sort', ascending: true);
        return [
          for (final r in rows)
            CommitteeMember(name: r['name'] as String, role: r['role'] as String, photoUrl: r['photo_url'] as String?),
        ];
      });

  @override
  Future<List<ContactChannel>> contacts() => _guard(() async {
        final rows = await _sb.from('contacts').select().order('sort', ascending: true);
        return [
          for (final r in rows)
            ContactChannel(kind: r['kind'] as String, label: r['label'] as String, value: r['value'] as String),
        ];
      });

  // ---------------------------------------------------------------- officials
  @override
  Future<VerifiedMember?> verifyMember(String memberNo) => _guard(() async {
        final rows = await _sb.rpc('verify_member', params: {'p_member_no': memberNo}) as List;
        if (rows.isEmpty) return null;
        final r = rows.first as Map<String, dynamic>;
        return VerifiedMember(
          memberNo: r['member_no'] as String,
          fullName: r['full_name'] as String,
          category: r['category'] as String,
          photoUrl: r['photo_url'] as String?,
          expiresOn: r['expires_on'] == null ? null : DateTime.parse(r['expires_on'] as String),
        );
      });

  // -------------------------------------------------------------------- admin
  static const _bucket = 'gallery';

  @override
  Future<List<Tournament>> adminTournaments({required bool completed}) => _guard(() async {
        final rows = await _sb
            .from('tournaments')
            .select('*, registrations(count)')
            .eq('status', completed ? 'completed' : 'upcoming')
            .order('starts_on', ascending: !completed);
        return [
          for (final r in rows)
            Tournament.fromJson(r).withEntries(((r['registrations'] as List).firstOrNull?['count'] as int?) ?? 0),
        ];
      });

  @override
  Future<String> saveTournament(String? id, Map<String, dynamic> fields) => _guard(() async {
        if (id == null) {
          final row = await _sb.from('tournaments').insert(fields).select('id').single();
          return row['id'] as String;
        }
        await _sb.from('tournaments').update(fields).eq('id', id);
        return id;
      });

  @override
  Future<void> deleteTournament(String id) => _guard(() async {
        final row = await _sb.from('tournaments').select('image_url').eq('id', id).maybeSingle();
        await _sb.from('tournaments').delete().eq('id', id);
        await _removeStored(row?['image_url'] as String?);
      });

  @override
  Future<List<EntryRow>> tournamentEntries(String tournamentId) => _guard(() async {
        final rows = await _sb
            .from('registrations')
            .select('team_name, status, created_at, registration_members(members(member_no, full_name))')
            .eq('tournament_id', tournamentId)
            .order('created_at', ascending: true);
        return [
          for (final r in rows)
            EntryRow(
              teamName: r['team_name'] as String?,
              status: r['status'] as String,
              players: [
                for (final rm in r['registration_members'] as List)
                  if (rm['members'] != null) '${rm['members']['member_no']} ${rm['members']['full_name']}',
              ],
            ),
        ];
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
            ),
        ];
      });

  @override
  Future<void> saveResults(String tournamentId, List<ResultRow> rows, {required bool publish}) => _guard(() async {
        // Resolve member numbers first so nothing is written if one is wrong.
        final wanted = {for (final r in rows) ...r.memberNos.map((n) => n.trim().toUpperCase())}..remove('');
        final idOf = <String, String>{};
        if (wanted.isNotEmpty) {
          final ms = await _sb.from('members').select('id, member_no').inFilter('member_no', wanted.toList());
          for (final m in ms) {
            idOf[(m['member_no'] as String).toUpperCase()] = m['id'] as String;
          }
          for (final n in wanted) {
            if (!idOf.containsKey(n)) throw AppException('member_not_found', n);
          }
        }
        await _sb.from('tournament_results').delete().eq('tournament_id', tournamentId);
        if (rows.isNotEmpty) {
          await _sb.from('tournament_results').insert([
            for (final r in rows)
              {
                'tournament_id': tournamentId,
                'position': r.position,
                'entry_label': r.label.trim(),
                'member_ids': [
                  for (final n in r.memberNos.map((n) => n.trim().toUpperCase()))
                    if (n.isNotEmpty) idOf[n]!,
                ],
              },
          ]);
        }
        await _sb.from('tournaments').update({
          'results_published': publish,
          if (publish) 'status': 'completed',
        }).eq('id', tournamentId);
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
  Future<String> saveAlbum(String? id, {required String title, DateTime? date, String? coverUrl}) => _guard(() async {
        final fields = {
          'title': title.trim(),
          'event_date': date == null ? null : _day(date),
          'cover_url': coverUrl,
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
        final photos = await _sb.from('gallery_photos').select('url').eq('album_id', id);
        await _sb.from('gallery_albums').delete().eq('id', id);
        for (final p in photos) {
          await _removeStored(p['url'] as String?);
        }
      });

  @override
  Future<List<AdminPhoto>> adminPhotos(String albumId) => _guard(() async {
        final rows = await _sb
            .from('gallery_photos')
            .select('id, url')
            .eq('album_id', albumId)
            .order('sort', ascending: true);
        return [for (final r in rows) AdminPhoto(id: r['id'] as String, url: r['url'] as String)];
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
          for (final u in urls) {'album_id': albumId, 'url': u, 'sort': ++sort},
        ]);
        // First photos of an album without a cover become its cover.
        await _sb.from('gallery_albums').update({'cover_url': urls.first}).eq('id', albumId).isFilter('cover_url', null);
      });

  @override
  Future<List<StaffMember>> staff() => _guard(() async {
        final rows = await _sb
            .from('members')
            .select('member_no, full_name, role')
            .neq('role', 'member')
            .order('member_no', ascending: true);
        return [for (final r in rows) _staff(r)];
      });

  StaffMember _staff(Map<String, dynamic> r) => StaffMember(
        memberNo: r['member_no'] as String,
        fullName: r['full_name'] as String,
        role: r['role'] as String,
      );

  @override
  Future<StaffMember> setRole(String memberNo, String role) => _guard(() async {
        final r = await _sb.rpc('set_member_role', params: {'p_member_no': memberNo, 'p_role': role})
            as Map<String, dynamic>;
        if (r['ok'] != true) throw AppException((r['code'] as String?) ?? 'error_generic', memberNo);
        return _staff(r);
      });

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
          'expires_on': i.expiresOn == null ? null : _day(i.expiresOn!),
          'password': i.password,
        });
        final data = res.data as Map<String, dynamic>;
        if (data['ok'] != true) throw AppException((data['code'] as String?) ?? 'error_generic');
        return _staff(data);
      });

  @override
  Future<void> deletePhoto(AdminPhoto photo) => _guard(() async {
        await _sb.from('gallery_photos').delete().eq('id', photo.id);
        await _sb.from('gallery_albums').update({'cover_url': null}).eq('cover_url', photo.url);
        await _removeStored(photo.url);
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
