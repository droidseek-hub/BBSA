import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/repository.dart';
import '../data/supabase_repository.dart';

/// Authentication and the server-assigned access for the active account.
class Session extends ChangeNotifier {
  Session(this.repo);

  final Repository repo;
  bool _signedIn = false;
  MemberAccess _access = const MemberAccess();
  int _accessRequest = 0;
  StreamSubscription<void>? _recoverySubscription;
  StreamSubscription<void>? _signedOutSubscription;

  Set<String> get perms => _access.perms;
  String? get position => _access.position;
  String? get clubNo => _access.clubNo;
  bool get isClub => _access.kind == 'club';
  bool allows(String permission) => perms.contains(permission);
  bool get hasAdminAccess => _access.kind == 'officer';
  bool get hasNotifications => isClub || hasAdminAccess;

  final unreadNotices = ValueNotifier<int>(0);
  int _noticeRequest = 0;

  Future<void> refreshNotices() async {
    if (!hasNotifications) return;
    final request = ++_noticeRequest;
    try {
      final notices = await repo.notifications();
      if (request == _noticeRequest && hasNotifications) {
        unreadNotices.value = notices.where((notice) => !notice.read).length;
      }
    } catch (_) {
      // Keep the last known count while offline.
    }
  }

  Future<void> refreshCachedData() {
    if (repo case final SupabaseRepository backend) {
      backend.invalidatePublicClubs();
    }
    return refreshAccess();
  }

  @override
  void dispose() {
    _disposed = true;
    accessError.dispose();
    _noticeRequest++;
    _accessRequest++;
    unawaited(_recoverySubscription?.cancel());
    unawaited(_signedOutSubscription?.cancel());
    unreadNotices.dispose();
    super.dispose();
  }

  Future<void> refreshAccess() async {
    if (!_signedIn || _disposed) return;
    final request = ++_accessRequest;
    MemberAccess? access;
    try {
      access = await repo.myAccess().timeout(const Duration(seconds: 6));
    } on TimeoutException {
      return;
    } on AppException catch (error) {
      if (request == _accessRequest && error.code == 'access_expired') {
        await _endInvalidSession();
      }
      return;
    }
    if (request != _accessRequest) return;
    if (access == null) {
      await _endInvalidSession();
      return;
    }
    if (access.kind != 'club' &&
        access.kind != 'officer' &&
        access.perms.isEmpty) {
      accessError.value = 'no_account_access';
      await _endInvalidSession();
      return;
    }
    _access = access;
    _accessLoaded = true;
    notifyListeners();
  }

  int _contactsVersion = 0;
  int get contactsVersion => _contactsVersion;

  void contactsChanged() {
    _contactsVersion++;
    notifyListeners();
  }

  bool _ready = false;
  bool _disposed = false;
  final accessError = ValueNotifier<String?>(null);
  bool _recovering = false;

  bool _accessLoaded = false;
  int _signOutVersion = 0;
  int get signOutVersion => _signOutVersion;
  bool get signedIn => _signedIn && _accessLoaded;
  bool get ready => _ready;

  /// True after the user opened a password-reset link.
  bool get recovering => _recovering;

  Future<void> init() async {
    final request = _accessRequest;
    _signedOutSubscription = repo.signedOut.listen((_) => _clearSession());
    _recoverySubscription = repo.passwordRecovery.listen((_) {
      _recovering = true;
      notifyListeners();
    });
    final restored = await repo.restoreSession();
    if (request == _accessRequest) {
      _signedIn = restored;
      await refreshAccess();
    }
    if (!_disposed) {
      _ready = true;
      notifyListeners();
    }
  }

  Future<void> signIn(String identifier, String password) async {
    await repo.signIn(identifier, password);
    if (_disposed) return;
    _signedIn = true;
    await refreshAccess();
  }

  Future<void> signOut() async {
    _clearSession();
    await repo.signOut();
  }

  Future<void> _endInvalidSession() async {
    try {
      await signOut();
    } catch (_) {
      // Local access is cleared even if remote sign-out fails.
    }
  }

  void _clearSession() {
    if (_disposed) return;
    if (_signedIn || _recovering) _signOutVersion++;
    _signedIn = false;
    _accessLoaded = false;
    _recovering = false;
    _accessRequest++;
    _noticeRequest++;
    unreadNotices.value = 0;
    _access = const MemberAccess();
    notifyListeners();
  }

  Future<void> recoveryDone() async {
    final request = _accessRequest;
    final restored = await repo.restoreSession();
    if (request != _accessRequest) return;
    _signedIn = restored;
    await refreshAccess();
    if (_disposed) return;
    _recovering = false;
    notifyListeners();
  }
}
