import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/repository.dart';

/// Signed-in member and the single membership record shared by the profile,
/// digital card and fees screens.
class Session extends ChangeNotifier {
  Session(this.repo);

  final Repository repo;
  Member? _member;
  MemberAccess _access = const MemberAccess();
  int _accessRequest = 0;

  Set<String> get perms => _access.perms;
  String? get position => _access.position;
  String? get actingAs => _access.actingAs;
  bool allows(String permission) => perms.contains(permission);
  bool get hasAdminAccess => perms.any((permission) => permission != 'card.scan');

  Future<void> refreshAccess() async {
    final request = ++_accessRequest;
    if (!signedIn) return;
    MemberAccess access;
    try {
      access = await repo.myAccess();
    } on AppException {
      access = const MemberAccess();
    }
    if (request != _accessRequest) return;
    _access = access;
    notifyListeners();
  }

  bool _ready = false;
  bool _recovering = false;

  Member? get member => _member;
  bool get signedIn => _member != null;
  bool get ready => _ready;

  /// True after the user opened a password-reset link.
  bool get recovering => _recovering;

  Future<void> init() async {
    repo.passwordRecovery.listen((_) {
      _recovering = true;
      notifyListeners();
    });
    _member = await repo.restoreSession();
    await refreshAccess();
    _ready = true;
    notifyListeners();
  }

  Future<void> signIn(String identifier, String password) async {
    _member = await repo.signIn(identifier, password);
    await refreshAccess();
  }

  Future<void> signOut() async {
    await repo.signOut();
    _member = null;
    _accessRequest++;
    _access = const MemberAccess();
    notifyListeners();
  }

  /// Reload after anything that changes membership (e.g. a confirmed renewal).
  Future<void> refresh() async {
    _member = await repo.currentMember();
    notifyListeners();
  }

  Future<void> uploadPhoto(Uint8List bytes, String ext) async {
    _member = await repo.uploadPhoto(bytes, ext);
    notifyListeners();
  }

  void recoveryDone() {
    _recovering = false;
    notifyListeners();
  }
}
