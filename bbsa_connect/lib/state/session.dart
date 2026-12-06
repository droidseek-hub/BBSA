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
    _ready = true;
    notifyListeners();
  }

  Future<void> signIn(String identifier, String password) async {
    _member = await repo.signIn(identifier, password);
    notifyListeners();
  }

  Future<void> signOut() async {
    await repo.signOut();
    _member = null;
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
