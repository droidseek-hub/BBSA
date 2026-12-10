import 'dart:async';
import 'dart:io';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/l10n.dart';
import '../data/app_release.dart';
import '../state/session.dart';
import 'common.dart';

class UpdateRouteObserver extends NavigatorObserver {
  VoidCallback? onTopChanged;
  Route<dynamic>? _top;

  bool get hasPopup => _top is PopupRoute;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    _top = topRoute;
    onTopChanged?.call();
  }
}

class AppUpdateController {
  AppUpdateController(
    this._prefs, {
    Future<AppRelease> Function()? fetch,
    Future<String> Function()? readVersion,
    DateTime Function()? now,
  }) : _fetch = fetch ?? _fetchRelease,
       _readVersion = readVersion ?? _packageVersion,
       _now = now ?? DateTime.now;

  static const _lastCheck = 'update_last_check';

  final SharedPreferences _prefs;
  final Future<AppRelease> Function() _fetch;
  final Future<String> Function() _readVersion;
  final DateTime Function() _now;
  late final Future<String> installedVersion = _readVersion();
  bool _checking = false;
  AppRelease? _pending;

  static Future<String> _packageVersion() async =>
      (await PackageInfo.fromPlatform()).version;

  static Future<AppRelease> _fetchRelease() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      return await fetchLatestRelease(client)
          .timeout(const Duration(seconds: 15));
    } finally {
      client.close(force: true);
    }
  }

  Future<void> check(
    BuildContext context, {
    bool manual = false,
    bool startup = false,
    bool pendingOnly = false,
  }) async {
    if (_checking || (pendingOnly && _pending == null)) return;
    _checking = true;
    try {
      final now = _now().millisecondsSinceEpoch;
      final last = _prefs.getInt(_lastCheck);
      if (!pendingOnly &&
          (manual ||
              startup ||
              last == null ||
              now - last >= const Duration(hours: 6).inMilliseconds)) {
        await _prefs.setInt(_lastCheck, now);
        final installed = await installedVersion;
        final latest = await _fetch();
        _pending = compareVersions(latest.version, installed) > 0
            ? latest
            : null;
        if (_pending == null && manual && context.mounted) {
          showSnack(
            context,
            context.tr('update_current', {'version': installed}),
          );
        }
      }
      final release = _pending;
      if (release == null || !context.mounted) return;
      if (context.read<UpdateRouteObserver?>()?.hasPopup == true) return;
      final router = GoRouter.maybeOf(context);
      final location = router?.state.matchedLocation;
      if (const {
            '/language',
            '/login',
            '/lupa',
            '/kata-laluan-baharu',
          }.contains(location) ||
          (location == '/profil' &&
              context.read<Session?>()?.signedIn != true)) {
        return;
      }
      final snoozeKey = 'update_snoozed_at_${release.version}';
      final snoozedAt = _prefs.getInt(snoozeKey);
      if (snoozedAt != null &&
          now - snoozedAt < const Duration(hours: 24).inMilliseconds) {
        return;
      }

      _pending = null;
      final later = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _UpdateDialog(release: release),
      );
      if (later == true) {
        await _prefs.setInt(snoozeKey, _now().millisecondsSinceEpoch);
      }
    } catch (_) {
      if (manual && context.mounted) {
        showSnack(context, context.tr('update_check_error'));
      }
    } finally {
      _checking = false;
    }
  }
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.release});
  final AppRelease release;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _downloading = false;
  int? _percent;
  String? _message;

  Future<void> _install() async {
    setState(() {
      _downloading = true;
      _percent = null;
      _message = null;
    });
    var message = 'update_download_error';
    try {
      await for (final event in OtaUpdate().execute(
        widget.release.apkUrl.toString(),
        destinationFilename: 'BBSA.apk',
        sha256checksum: widget.release.checksum,
      )) {
        if (!mounted) return;
        if (event.status == OtaStatus.DOWNLOADING) {
          setState(
            () => _percent = int.tryParse(event.value ?? '')?.clamp(0, 100),
          );
          continue;
        }
        message = switch (event.status) {
          OtaStatus.INSTALLING ||
          OtaStatus.INSTALLATION_DONE => 'update_installer_opened',
          OtaStatus.PERMISSION_NOT_GRANTED_ERROR => 'update_permission_error',
          OtaStatus.CHECKSUM_ERROR => 'update_checksum_error',
          _ => 'update_download_error',
        };
        break;
      }
    } catch (_) {
      message = 'update_download_error';
    }
    if (mounted) {
      setState(() {
        _downloading = false;
        _message = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: AlertDialog(
      scrollable: true,
      title: Text(
        context.t('update_available', {'version': widget.release.version}),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.release.notes.isNotEmpty) Text(widget.release.notes),
          if (_downloading) ...[
            LinearProgressIndicator(
              value: _percent == null ? null : _percent! / 100,
            ),
            Text(context.t('update_progress', {'percent': _percent ?? 0})),
          ],
          if (_message case final message?) Text(context.t(message)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _downloading ? null : () => Navigator.pop(context, true),
          child: Text(context.t('update_later')),
        ),
        TextButton(
          onPressed: _downloading ? null : _install,
          child: Text(context.t('update_install')),
        ),
      ],
    ),
  );
}
