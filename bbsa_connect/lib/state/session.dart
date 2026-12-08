import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/repository.dart';

/// Authentication and the server-assigned access for the active account.
class Session extends ChangeNotifier {
  Session(this.repo);

  final Repository repo;
  bool _signedIn = false;
  MemberAccess _access = const MemberAccess();
  int _accessRequest = 0;

  Set<String> get perms => _access.perms;
  String? get position => _access.position;
  String? get clubNo => _access.clubNo;
  bool get isClub => _access.kind == 'club';
  bool allows(String permission) => perms.contains(permission);
  bool get hasAdminAccess => _access.kind == 'officer';
  bool get hasNotifications => isClub || hasAdminAccess;

  Future<void> refreshAccess() async {
    final request = ++_accessRequest;
    if (!signedIn) return;
    MemberAccess access;
    try {
      access = await repo.myAccess();
    } on AppException {
      if (request == _accessRequest) notifyListeners();
      return;
    }
    if (request != _accessRequest) return;
    _access = access;
    notifyListeners();
  }

  int _contactsVersion = 0;
  int get contactsVersion => _contactsVersion;

  void contactsChanged() {
    _contactsVersion++;
    notifyListeners();
  }

  bool _ready = false;
  bool _recovering = false;

  bool get signedIn => _signedIn;
  bool get ready => _ready;

  /// True after the user opened a password-reset link.
  bool get recovering => _recovering;

  Future<void> init() async {
    repo.passwordRecovery.listen((_) {
      _recovering = true;
      notifyListeners();
    });
    _signedIn = await repo.restoreSession();
    await refreshAccess();
    _ready = true;
    notifyListeners();
  }

  Future<void> signIn(String identifier, String password) async {
    await repo.signIn(identifier, password);
    _signedIn = true;
    await refreshAccess();
  }

  Future<void> signOut() async {
    await repo.signOut();
    _signedIn = false;
    _accessRequest++;
    _access = const MemberAccess();
    notifyListeners();
  }

  Future<void> recoveryDone() async {
    _signedIn = await repo.restoreSession();
    await refreshAccess();
    _recovering = false;
    notifyListeners();
  }
}
