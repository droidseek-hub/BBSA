import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'core/l10n.dart';
import 'core/theme.dart';
import 'data/repository.dart';
import 'data/supabase_repository.dart';
import 'router.dart';
import 'state/session.dart';
import 'widgets/app_update.dart';

/// Backend settings, passed at build time:
/// `flutter build apk --dart-define=SUPABASE_KEY=<publishable key>`
/// SUPABASE_URL defaults to the BBSA project; override it for a local stack
/// (`--dart-define=SUPABASE_URL=http://127.0.0.1:54321`).
const _supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://xafcytnfmjokoirtidvq.supabase.co',
);
const _supabaseKey = String.fromEnvironment('SUPABASE_KEY');

/// Test aid for comparing web screenshots with the iPhone reference:
/// `--dart-define=SIM_INSETS=true` adds a 47px status bar and 34px home bar.
const _simInsets = bool.fromEnvironment('SIM_INSETS');

Widget _withPhoneInsets(BuildContext context, Widget? child) {
  final mq = MediaQuery.of(context);
  const pad = EdgeInsets.only(top: 47, bottom: 34);
  return MediaQuery(
    data: mq.copyWith(padding: pad, viewPadding: pad),
    child: child!,
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (_supabaseKey.isEmpty) {
    // A build without the backend key cannot work; say so instead of crashing.
    runApp(const _NotConfiguredApp());
    return;
  }

  final prefs = await SharedPreferences.getInstance();
  await Supabase.initialize(url: _supabaseUrl, publishableKey: _supabaseKey);
  final Repository repo = SupabaseRepository(Supabase.instance.client);

  final settings = AppSettings(prefs);
  final session = Session(repo);

  final updater = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? AppUpdateController(prefs)
      : null;
  runApp(BbsaApp(settings: settings, session: session, updater: updater));
  unawaited(session.init());
}

class _NotConfiguredApp extends StatelessWidget {
  const _NotConfiguredApp();

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      backgroundColor: AppColors.dark.bg,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'BBSA Connect belum dikonfigurasi.\n'
            'BBSA Connect has not been configured.',
            textAlign: TextAlign.center,
            style: roboto(size: 16, color: C.white),
          ),
        ),
      ),
    ),
  );
}

class BbsaApp extends StatefulWidget {
  const BbsaApp({
    super.key,
    required this.settings,
    required this.session,
    this.updater,
  });
  final AppSettings settings;
  final Session session;
  final AppUpdateController? updater;

  @override
  State<BbsaApp> createState() => _BbsaAppState();
}

class _BbsaAppState extends State<BbsaApp> with WidgetsBindingObserver {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _updateRoutes = UpdateRouteObserver();
  late final GoRouter _router = buildRouter(
    widget.session,
    widget.settings,
    observers: [_updateRoutes],
  );

  void _checkForUpdate({bool startup = false, bool pendingOnly = false}) {
    if (!mounted) return;
    final context = _router.routerDelegate.navigatorKey.currentContext;
    if (context != null) {
      widget.updater?.check(
        context,
        startup: startup,
        pendingOnly: pendingOnly,
      );
    }
  }

  void _schedulePendingUpdate() {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _checkForUpdate(pendingOnly: true),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.updater != null) {
      _updateRoutes.onTopChanged = _schedulePendingUpdate;
      _router.routerDelegate.addListener(_schedulePendingUpdate);
    }
    widget.session.accessError.addListener(_showAccessError);
    WidgetsBinding.instance.addPostFrameCallback((_) => _showAccessError());
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _checkForUpdate(startup: true),
    );
  }

  void _showAccessError() {
    if (!mounted) return;
    final error = widget.session.accessError.value;
    final messenger = _messenger.currentState;
    final messageContext = _router.routerDelegate.navigatorKey.currentContext;
    if (error == null || messenger == null || messageContext == null) return;
    messenger.showSnackBar(SnackBar(content: Text(messageContext.tr(error))));
    widget.session.accessError.value = null;
  }

  @override
  void dispose() {
    widget.session.accessError.removeListener(_showAccessError);
    WidgetsBinding.instance.removeObserver(this);
    _router.routerDelegate.removeListener(_schedulePendingUpdate);
    _updateRoutes.onTopChanged = null;
    _router.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.session.refreshCachedData();
      _checkForUpdate();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<UpdateRouteObserver>.value(value: _updateRoutes),
        Provider<AppUpdateController?>.value(value: widget.updater),
        ChangeNotifierProvider.value(value: widget.settings),
        ChangeNotifierProvider.value(value: widget.session),
      ],
      child: Consumer<AppSettings>(
        builder: (context, settings, _) => MaterialApp.router(
          title: 'BBSA',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(brightness: Brightness.light),
          darkTheme: buildTheme(brightness: Brightness.dark),
          themeMode: settings.themeMode,
          locale: Locale(settings.lang.name),
          supportedLocales: const [Locale('ms'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          routerConfig: _router,
          scaffoldMessengerKey: _messenger,
          builder: (context, child) => AnnotatedRegion(
            value: context.systemBars,
            child: _simInsets ? _withPhoneInsets(context, child) : child!,
          ),
        ),
      ),
    );
  }
}
