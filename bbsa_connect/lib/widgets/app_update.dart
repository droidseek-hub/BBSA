import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/l10n.dart';
import '../data/app_release.dart';
import 'common.dart';

class AppUpdateTile extends StatelessWidget {
  const AppUpdateTile({super.key, this.closeDrawer = false});

  final bool closeDrawer;

  @override
  Widget build(BuildContext context) {
    final updater = context.read<AppUpdateController?>();
    if (updater == null) return const SizedBox.shrink();
    return ListTile(
      leading: const Icon(Icons.system_update),
      title: Text(context.t('update_check')),
      subtitle: FutureBuilder<String>(
        future: updater.installedVersion,
        builder: (context, snapshot) {
          final version = snapshot.data;
          return version == null
              ? const SizedBox.shrink()
              : Text(
                  context.t('update_installed_version', {'version': version}),
                );
        },
      ),
      onTap: () {
        final rootContext = Navigator.of(context, rootNavigator: true).context;
        if (closeDrawer) Scaffold.of(context).closeDrawer();
        updater.check(rootContext, manual: true);
      },
    );
  }
}

class AppUpdateController {
  AppUpdateController(this._prefs);

  static const _lastCheck = 'update_last_check';
  static const _requiredRelease = 'update_required_release';
  final SharedPreferences _prefs;
  late final Future<String> installedVersion = PackageInfo.fromPlatform().then(
    (info) => info.version,
  );
  bool _checking = false;

  Future<void> check(BuildContext context, {bool manual = false}) async {
    if (_checking) return;
    _checking = true;
    AppRelease? release;
    var required = false;
    var failed = false;
    var installed = '';
    try {
      installed = await installedVersion;
      final cached = _prefs.getString(_requiredRelease);
      if (cached != null) {
        final previous = AppRelease.fromJson(
          jsonDecode(cached) as Map<String, dynamic>,
        );
        if (previous.requiresUpdate(installed) &&
            compareVersions(previous.version, installed) > 0) {
          release = previous;
          required = true;
        }
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      final last = _prefs.getInt(_lastCheck);
      if (manual ||
          last == null ||
          now - last >= const Duration(hours: 6).inMilliseconds) {
        await _prefs.setInt(_lastCheck, now);
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 10);
        try {
          final latest = await fetchLatestRelease(client)
              .timeout(const Duration(seconds: 15));
          release = compareVersions(latest.version, installed) > 0
              ? latest
              : null;
          required = release?.requiresUpdate(installed) ?? false;
          if (required && release != null) {
            await _prefs.setString(
              _requiredRelease,
              jsonEncode({
                'tag_name': release.version,
                'body': release.notes,
                'assets': [
                  {
                    'name': 'BBSA.apk',
                    'browser_download_url': release.apkUrl.toString(),
                    'size': release.size,
                    'digest': release.checksum == null
                        ? null
                        : 'sha256:${release.checksum}',
                  },
                ],
              }),
            );
          } else {
            await _prefs.remove(_requiredRelease);
          }
        } finally {
          client.close(force: true);
        }
      }
    } catch (_) {
      failed = true;
    }

    try {
      if (!context.mounted) return;
      if (release != null) {
        final update = release;
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _UpdateDialog(release: update, required: required),
        );
      } else if (manual) {
        showSnack(
          context,
          failed
              ? context.tr('update_check_error')
              : context.tr('update_current', {'version': installed}),
        );
      }
    } finally {
      _checking = false;
    }
  }
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.release, required this.required});
  final AppRelease release;
  final bool required;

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
    canPop: !widget.required && !_downloading,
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
        if (!widget.required)
          TextButton(
            onPressed: _downloading ? null : () => Navigator.pop(context),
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
