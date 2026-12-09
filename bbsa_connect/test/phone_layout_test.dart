import 'dart:async';

import 'package:bbsa_connect/core/contact_channels.dart';
import 'package:bbsa_connect/core/l10n.dart';
import 'package:bbsa_connect/screens/info.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:bbsa_connect/main.dart';
import 'package:bbsa_connect/screens/administration.dart';
import 'package:bbsa_connect/screens/player_picker.dart';
import 'package:bbsa_connect/screens/public_registration.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:bbsa_connect/core/theme.dart';
import 'package:bbsa_connect/data/clubs_api.dart';
import 'package:bbsa_connect/data/models.dart';
import 'package:bbsa_connect/data/repository.dart';
import 'package:bbsa_connect/router.dart';
import 'package:bbsa_connect/screens/admin.dart';
import 'package:bbsa_connect/screens/auth.dart';
import 'package:bbsa_connect/screens/calendar.dart';
import 'package:bbsa_connect/screens/events.dart';
import 'package:bbsa_connect/screens/home.dart';
import 'package:bbsa_connect/screens/hosted_tournaments.dart';
import 'package:bbsa_connect/screens/member.dart';
import 'package:bbsa_connect/state/session.dart';
import 'package:bbsa_connect/widgets/common.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _statusBar = 24.0;

Future<void> _open(
  WidgetTester tester,
  Size size,
  Widget screen, {
  String lang = 'ms',
  bool signedIn = false,
  _LayoutRepository? repo,
  bool routed = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = const FakeViewPadding(top: _statusBar);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetPadding);
  SharedPreferences.setMockInitialValues({'lang': lang});
  final prefs = await SharedPreferences.getInstance();
  final session = Session(repo ?? _LayoutRepository());
  final settings = AppSettings(prefs);
  final router = routed ? buildRouter(session, settings) : null;
  addTearDown(settings.dispose);
  if (router != null) addTearDown(router.dispose);
  addTearDown(session.dispose);
  if (signedIn) await session.signIn('officer', 'test');
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: session),
      ],
      child: router == null
          ? MaterialApp(theme: buildTheme(), home: screen)
          : MaterialApp.router(theme: buildTheme(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

Future<Session> _openPendingHome(
  WidgetTester tester,
  _LayoutRepository repo, {
  Size size = const Size(360, 690),
}) async {
  await _open(tester, size, const HomeScreen(), repo: repo);
  final session = tester.element(find.byType(HomeScreen)).read<Session>();
  unawaited(session.init());
  await tester.pump();
  await tester.pump();
  return session;
}

void main() {
  testWidgets('Android short-list refresh returns to its original position', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    var loads = 0;
    await _open(
      tester,
      const Size(360, 690),
      Scaffold(
        body: AsyncView<int>(
          refreshable: true,
          load: () async => ++loads,
          builder: (_, value, _) =>
              ListView(children: const [Text('First item')]),
        ),
      ),
    );
    final item = find.text('First item');
    final start = tester.getTopLeft(item);
    await tester.drag(item, const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(loads, 2);
    expect(tester.getTopLeft(item), start);
    expect(find.byType(RefreshProgressIndicator), findsNothing);
  });

  for (final size in [const Size(343, 740), const Size(360, 690)]) {
    testWidgets('Assign Position fields are filled and separated at $size', (
      tester,
    ) async {
      await _open(tester, size, const PositionsScreen(), lang: 'en');
      await tester.tap(find.text('Assign Position'));
      await tester.pumpAndSettle();
      final member = find.byType(TextField);
      final position = find.byType(DropdownButtonFormField<String>);
      expect(tester.widget<TextField>(member).decoration!.filled, isTrue);
      final decorator = find.descendant(
        of: position,
        matching: find.byType(InputDecorator),
      );
      expect(
        tester.widget<InputDecorator>(decorator).decoration.filled,
        isTrue,
      );
      expect(
        tester.getTopLeft(find.text('Position')).dy,
        greaterThan(tester.getBottomLeft(member).dy),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Player picker fits above the keyboard and scrolls', (
    tester,
  ) async {
    await _open(
      tester,
      const Size(360, 690),
      Builder(
        builder: (context) {
          return Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => PlayerPicker(repo: _LayoutRepository()),
              ),
              child: const Text('Open picker'),
            ),
          );
        },
      ),
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Ali');
    await tester.pump(const Duration(milliseconds: 301));
    await tester.pumpAndSettle();
    final list = find.byType(ListView);
    expect(list, findsOneWidget);
    await tester.drag(list, const Offset(0, -250));
    await tester.pumpAndSettle();
    final scrollable = find.descendant(
      of: list,
      matching: find.byType(Scrollable),
    );
    expect(
      tester.state<ScrollableState>(scrollable).position.pixels,
      greaterThan(0),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Public Home renders while account access hangs', (tester) async {
    SharedPreferences.setMockInitialValues({'lang': 'en'});
    final settings = AppSettings(await SharedPreferences.getInstance());
    final repo = _LayoutRepository()
      ..access = Completer<MemberAccess?>().future;
    final session = Session(repo);
    final init = session.init();
    await tester.pumpWidget(BbsaApp(settings: settings, session: session));
    await tester.pump();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byIcon(Icons.login), findsNothing);
    expect(find.text('Connecting to your account…'), findsOneWidget);
    expect(session.ready, isFalse);
    await tester.pump(const Duration(seconds: 6));
    await init;
    expect(session.ready, isTrue);
    await tester.pumpWidget(const SizedBox());
    session.dispose();
    settings.dispose();
  });

  for (final size in [const Size(343, 740), const Size(360, 690)]) {
    testWidgets('Home shows pending access and recovers at $size', (
      tester,
    ) async {
      final repo = _LayoutRepository()..accessTimeouts = 2;
      final session = await _openPendingHome(tester, repo, size: size);
      const connecting = 'Menyambung ke akaun anda…';
      expect(session.accessPending, isTrue);
      expect(find.byIcon(Icons.login), findsNothing);
      expect(find.text(connecting), findsOneWidget);
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(connecting), findsNWidgets(2));
      expect(find.text('Log Masuk'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(seconds: 3));
      expect(repo.accessCalls, 2);
      await tester.pump(const Duration(seconds: 6));
      expect(find.byIcon(Icons.login), findsNothing);
      expect(find.text(connecting), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(repo.accessCalls, 3);
      expect(session.accessPending, isFalse);
      expect(session.signedIn, isTrue);
      expect(find.text(connecting), findsNothing);
      expect(find.byIcon(Icons.login), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Four retries exhaust access and pull-to-refresh recovers', (
    tester,
  ) async {
    final repo = _LayoutRepository()..accessTimeouts = 5;
    final session = await _openPendingHome(tester, repo);
    const offline = 'Tiada sambungan. Tarik ke bawah untuk cuba lagi.';
    await tester.pump(const Duration(seconds: 6));
    for (final (index, delay) in [3, 6, 12, 24].indexed) {
      await tester.pump(Duration(seconds: delay - 1));
      expect(repo.accessCalls, index + 1);
      await tester.pump(const Duration(seconds: 1));
      expect(repo.accessCalls, index + 2);
      await tester.pump(const Duration(seconds: 6));
    }
    await tester.pump(const Duration(seconds: 30));
    expect(repo.accessCalls, 5);
    expect(session.accessPending, isTrue);
    expect(find.text(offline), findsOneWidget);
    expect(find.byIcon(Icons.login), findsNothing);

    await tester.drag(find.text(offline), const Offset(0, 300));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(repo.accessCalls, 6);
    expect(session.signedIn, isTrue);
    expect(find.text(offline), findsNothing);
  });

  testWidgets('Sign-out cancels a scheduled network retry', (tester) async {
    final repo = _LayoutRepository()..accessFailures = ['error_network'];
    final session = await _openPendingHome(tester, repo);
    expect(repo.accessCalls, 1);
    await session.signOut();
    await tester.pump(const Duration(seconds: 30));
    expect(repo.accessCalls, 1);
    expect(session.accessPending, isFalse);
    expect(find.byIcon(Icons.login), findsOneWidget);
  });

  testWidgets('A new access check restarts retries and dispose cancels them', (
    tester,
  ) async {
    final repo = _LayoutRepository()
      ..accessFailures = List.filled(4, 'error_network');
    final session = Session(repo);
    await session.init();
    await tester.pump(const Duration(seconds: 3));
    expect(repo.accessCalls, 2);
    await tester.pump(const Duration(seconds: 1));
    await session.refreshAccess();
    expect(repo.accessCalls, 3);
    await tester.pump(const Duration(seconds: 3));
    expect(repo.accessCalls, 4);
    await tester.pump(const Duration(seconds: 2));
    expect(repo.accessCalls, 4);
    session.dispose();
    await tester.pump(const Duration(seconds: 30));
    expect(repo.accessCalls, 4);
  });

  testWidgets('Expired access ends the session on a network retry', (
    tester,
  ) async {
    final repo = _LayoutRepository()
      ..accessFailures = ['error_network', 'access_expired'];
    final session = await _openPendingHome(tester, repo);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 30));
    expect(repo.accessCalls, 2);
    expect(session.signedIn, isFalse);
    expect(session.accessPending, isFalse);
    expect(find.byIcon(Icons.login), findsOneWidget);
  });

  testWidgets('Pushed login returns Home before access times out', (
    tester,
  ) async {
    final repo = _LayoutRepository()..accessTimeouts = 1;
    await _open(
      tester,
      const Size(360, 690),
      const HomeScreen(),
      repo: repo,
      routed: true,
    );
    await tester.tap(find.byIcon(Icons.login));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'officer');
    await tester.enterText(fields.at(1), 'test');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump();
    expect(repo.accessCalls, 1);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.text('Menyambung ke akaun anda…'), findsOneWidget);
    expect(find.byIcon(Icons.login), findsNothing);
    final context = tester.element(find.byType(HomeScreen));
    GoRouter.of(context).go('/login');
    await tester.pump();
    expect(find.byType(LoginScreen), findsNothing);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(repo.accessCalls, 2);
  });

  test('Null access and a signed-out event clear the session', () async {
    final repo = _LayoutRepository();
    final session = Session(repo);
    await session.init();
    expect(session.signedIn, isTrue);
    repo.signOutEvents.add(null);
    await Future<void>.delayed(Duration.zero);
    expect(session.signedIn, isFalse);
    repo.access = Future<MemberAccess?>.value(null);
    await session.signIn('officer', 'test');
    expect(session.signedIn, isFalse);
    session.dispose();
    await repo.signOutEvents.close();
  });

  testWidgets('Inactive host cannot open entries or results', (tester) async {
    final repo = _LayoutRepository(kind: 'club')..clubState = 'ditamatkan';
    await _open(
      tester,
      const Size(360, 690),
      const HostedTournamentScreen(id: 'hosted'),
      repo: repo,
      signedIn: true,
    );
    expect(find.text('Kelab anda tidak aktif. Hubungi BBSA.'), findsOneWidget);
    expect(find.byIcon(Icons.groups_outlined), findsNothing);
    expect(find.byIcon(Icons.leaderboard_outlined), findsNothing);
  });

  testWidgets(
    'Results notice opens officer editor even when marking read fails',
    (tester) async {
      final repo = _LayoutRepository(unread: 1)
        ..noticeType = 'results'
        ..readFails = true;
      await _open(
        tester,
        const Size(360, 690),
        const HomeScreen(),
        repo: repo,
        signedIn: true,
        routed: true,
      );
      await tester.tap(find.byIcon(Icons.notifications));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Notice 0'));
      await tester.pumpAndSettle();
      expect(find.byType(ResultsEditorScreen), findsOneWidget);
      expect(repo.markedNotice, isNull);
    },
  );

  testWidgets('Public detail never fetches draft results for an officer', (
    tester,
  ) async {
    final repo = _LayoutRepository()..completed = true;
    await _open(
      tester,
      const Size(360, 690),
      const EventDetailScreen(id: 'event'),
      repo: repo,
      signedIn: true,
    );
    expect(repo.resultLoads, 0);
    expect(find.text('Unpublished team'), findsNothing);
  });

  testWidgets('Expired registration deep link shows the closed message', (
    tester,
  ) async {
    final repo = _LayoutRepository()..startsOn = '2020-01-01';
    expect((await repo.tournament('event')).registrationOpen, isFalse);
    await _open(
      tester,
      const Size(360, 690),
      const EventRegisterScreen(id: 'event'),
      repo: repo,
    );
    expect(find.text('Pendaftaran ditutup'), findsOneWidget);
    expect(find.byType(RegistrationForm), findsNothing);
  });

  testWidgets(
    'Password reset shows rate limit and tolerates leaving during a request',
    (tester) async {
      final repo = _LayoutRepository();
      await _open(
        tester,
        const Size(360, 690),
        const ForgotScreen(),
        repo: repo,
      );
      await tester.enterText(find.byType(TextField).first, 'BBSA-K001');
      await tester.enterText(find.byType(TextField).last, '1234');
      final action = find.byType(RedButton);
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(
        find.text('Terlalu banyak cubaan. Cuba lagi selepas 1 jam.'),
        findsOneWidget,
      );
      final pending = Completer<String>();
      repo.resetResult = pending.future;
      await tester.tap(action);
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      pending.complete('test@example.com');
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'A removed result row keeps the remaining teams tied to their positions',
    (tester) async {
      final repo = _LayoutRepository()
        ..draftRows = [
          ResultRow(position: 1, label: 'First'),
          ResultRow(position: 2, label: 'Second'),
          ResultRow(position: 3, label: 'Third'),
        ];
      await _open(
        tester,
        const Size(360, 690),
        const HomeScreen(),
        repo: repo,
        signedIn: true,
        routed: true,
      );
      final router = GoRouter.of(tester.element(find.byType(HomeScreen)));
      router.push('/admin/kejohanan/event/keputusan');
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.remove_circle_outline).first);
      await tester.pumpAndSettle();
      expect(find.text('First'), findsNothing);
      expect(find.text('Second'), findsOneWidget);
      expect(find.text('Third'), findsOneWidget);
      final save = find.widgetWithText(RedButton, 'Simpan');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repo.savedRows.map((row) => (row.position, row.label)), [
        (2, 'Second'),
        (3, 'Third'),
      ]);
    },
  );

  testWidgets(
    'A stale result save reloads rows and sends the fresh revision on retry',
    (tester) async {
      final repo = _LayoutRepository()..staleOnce = true;
      await _open(
        tester,
        const Size(360, 690),
        const HomeScreen(),
        repo: repo,
        signedIn: true,
        routed: true,
      );
      GoRouter.of(tester.element(find.byType(HomeScreen)))
          .push('/admin/kejohanan/event/keputusan');
      await tester.pumpAndSettle();
      final save = find.widgetWithText(RedButton, 'Simpan');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Keputusan telah dikemas kini oleh orang lain. Muat semula dan cuba lagi.',
        ),
        findsOneWidget,
      );
      expect(find.text('Latest team'), findsOneWidget);
      await tester.ensureVisible(save);
      expect(save.hitTestable(), findsOneWidget);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repo.savedRevisions, [3, 4]);
    },
  );

  test('App text styles use the platform font family', () {
    final style = roboto(size: 17, weight: FontWeight.w700);
    expect(style.fontFamily, isNull);
    expect(style.fontSize, 17);
    expect(style.fontWeight, FontWeight.w700);
  });

  test(
    'An account without access signs out while a scanner stays signed in',
    () async {
      final repo = _LayoutRepository(kind: 'member');
      final session = Session(repo);
      await session.init();
      expect(session.signedIn, isFalse);
      expect(session.accessError.value, 'no_account_access');
      repo.access = Future.value(const MemberAccess(perms: {'card.scan'}));
      await session.signIn('scanner', 'test');
      expect(session.signedIn, isTrue);
      expect(session.allows('card.scan'), isTrue);
      session.dispose();
      await repo.signOutEvents.close();
    },
  );

  test(
    'WhatsApp uses the country code and the phone link keeps its local prefix',
    () {
      const phone = ContactChannel(
        kind: 'phone',
        label: '',
        value: '012 3456789',
      );
      const chat = ContactChannel(
        kind: 'whatsapp',
        label: '',
        value: '012 3456789',
      );
      expect(contactUri(phone).toString(), 'tel:0123456789');
      expect(contactUri(chat).toString(), 'https://wa.me/60123456789');
    },
  );

  testWidgets('A failed contact launch shows the translated error', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    final launchedUrls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'launch');
      launchedUrls.add(call.arguments['url'] as String);
      return false;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _open(tester, const Size(360, 690), const ContactScreen());
    await tester.tap(find.text('012 3456789'));
    await tester.pumpAndSettle();
    expect(launchedUrls, ['tel:0123456789']);
    expect(find.text('Tidak dapat membuka pautan.'), findsOneWidget);
  });

  testWidgets('Tournament deadline displays and saves the Malaysian date', (
    tester,
  ) async {
    final repo = _LayoutRepository()..deadline = '2026-12-17T17:30:00Z';
    await _open(
      tester,
      const Size(360, 690),
      const HomeScreen(),
      repo: repo,
      lang: 'en',
      signedIn: true,
      routed: true,
    );
    GoRouter.of(tester.element(find.byType(HomeScreen)))
        .push('/admin/kejohanan/event');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Registration closes (optional)'),
      250,
      scrollable: find.descendant(
        of: find.byType(TournamentEditorScreen),
        matching: find.byType(Scrollable),
      ).first,
    );
    expect(find.text('18 Dec 2026'), findsOneWidget);
    final save = find.widgetWithText(RedButton, 'Save');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(
      repo.savedTournament?['registration_closes'],
      '2026-12-18T23:59:59+08:00',
    );
  });

  testWidgets('Cancelled entries use the translated status', (tester) async {
    final repo = _LayoutRepository()
      ..entryRows = [
        _entry('cancelled', 'Club team', 'Ali', status: 'cancelled'),
      ];
    await _open(
      tester,
      const Size(360, 690),
      const TournamentEntriesScreen(id: 'event'),
      repo: repo,
      signedIn: true,
    );
    expect(find.text('Dibatalkan'), findsOneWidget);
    expect(find.text('cancelled'), findsNothing);
  });

  testWidgets(
    'Duplicate names are selectable by entry ID and save the team name',
    (tester) async {
      final repo = _LayoutRepository()
        ..draftRows = [ResultRow(position: 1, label: '')]
        ..entryRows = [
          _entry('one', 'Club team', 'Ali'),
          _entry('two', 'Club team', 'Siti'),
        ];
      await _open(
        tester,
        const Size(360, 690),
        const HomeScreen(),
        repo: repo,
        signedIn: true,
        routed: true,
      );
      GoRouter.of(tester.element(find.byType(HomeScreen)))
          .push('/admin/kejohanan/event/keputusan');
      await tester.pumpAndSettle();
      final picker = find.byType(DropdownButtonFormField<String>);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Club team (Siti)').last);
      await tester.pumpAndSettle();
      expect(tester.state<FormFieldState<String>>(picker).value, 'two');
      final save = find.widgetWithText(RedButton, 'Simpan');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repo.savedRows.single.label, 'Club team');
    },
  );

  testWidgets('Add Photos locks while the native picker is open', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/image_picker');
    final picker = Completer<List<String>>();
    var calls = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) {
      calls++;
      return picker.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _open(
      tester,
      const Size(360, 690),
      const AdminAlbumScreen(id: 'album'),
      signedIn: true,
      repo: _LayoutRepository(),
    );
    final add = find.text('Tambah Gambar');
    await tester.tap(add);
    await tester.pump();
    expect(
      tester
          .widget<RedButton>(find.widgetWithText(RedButton, 'Tambah Gambar'))
          .onPressed,
      isNull,
    );
    expect(calls, 1);
    picker.complete([]);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Leaving the album during photo deletion skips the reload', (
    tester,
  ) async {
    final pending = Completer<void>();
    final repo = _LayoutRepository()
      ..photoDelete = pending.future
      ..albumPhotos = [
        const AdminPhoto(id: 'photo', url: '', path: 'album/photo.jpg'),
      ];
    await _open(
      tester,
      const Size(360, 690),
      const AdminAlbumScreen(id: 'album'),
      signedIn: true,
      repo: repo,
    );
    await tester.tap(find.byType(BbsaImage).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Padam gambar'));
    await tester.pumpAndSettle();
    expect(repo.deletedPhoto, 'photo');
    final loads = repo.albumLoads;
    await tester.pumpWidget(const SizedBox());
    pending.complete();
    await tester.pump();
    expect(repo.albumLoads, loads);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Add Album locks until its save request completes', (
    tester,
  ) async {
    final pending = Completer<String>();
    final repo = _LayoutRepository()..albumSave = pending.future;
    await _open(
      tester,
      const Size(360, 690),
      const HomeScreen(),
      repo: repo,
      signedIn: true,
      routed: true,
    );
    GoRouter.of(tester.element(find.byType(HomeScreen))).push('/admin/galeri');
    await tester.pumpAndSettle();
    final add = find.widgetWithText(RedButton, 'Tambah Album');
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Album ujian');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kejohanan Bintulu').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(tester.widget<RedButton>(add).onPressed, isNull);
    pending.completeError(const AppException('error_network'));
    await tester.pumpAndSettle();
    expect(tester.widget<RedButton>(add).onPressed, isNotNull);
  });

  testWidgets('Pushed login returns to Home after sign-in', (tester) async {
    await _open(tester, const Size(360, 690), const HomeScreen(), routed: true);
    await tester.tap(find.byIcon(Icons.login));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'officer');
    await tester.enterText(find.byType(TextField).last, 'password');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byIcon(Icons.notifications), findsOneWidget);
  });

  for (final (unread, badge) in [(3, '3'), (12, '9+')]) {
    testWidgets('Home and drawer display $badge for $unread unread', (
      tester,
    ) async {
      await _open(
        tester,
        const Size(360, 690),
        const HomeScreen(),
        signedIn: true,
        repo: _LayoutRepository(unread: unread),
      );
      expect(find.widgetWithText(Badge, badge), findsOneWidget);
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      final drawer = find.byType(Drawer);
      expect(
        find.descendant(
          of: drawer,
          matching: find.widgetWithText(Badge, badge),
        ),
        findsOneWidget,
      );
    });
  }

  testWidgets('Signed-out Home shows no bell or badge', (tester) async {
    await _open(
      tester,
      const Size(360, 690),
      const HomeScreen(),
      repo: _LayoutRepository(unread: 3),
    );
    expect(find.byIcon(Icons.notifications), findsNothing);
    expect(find.byType(Badge), findsNothing);
  });

  testWidgets('Home refreshes the badge on return, resume and pull', (
    tester,
  ) async {
    final repo = _LayoutRepository(unread: 3);
    await _open(
      tester,
      const Size(360, 690),
      const HomeScreen(),
      repo: repo,
      signedIn: true,
      routed: true,
    );
    await tester.tap(find.byIcon(Icons.notifications));
    await tester.pumpAndSettle();
    repo.unread = 4;
    GoRouter.of(tester.element(find.text('Notice 0'))).pop();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Badge, '4'), findsOneWidget);

    repo.unread = 5;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Badge, '5'), findsOneWidget);

    repo.unread = 6;
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Badge, '6'), findsOneWidget);
  });

  testWidgets('A deleted notice target stays on the notifications screen', (
    tester,
  ) async {
    final repo = _LayoutRepository(unread: 1, showTournament: false);
    await _open(
      tester,
      const Size(360, 690),
      const HomeScreen(),
      repo: repo,
      signedIn: true,
      routed: true,
    );
    await tester.tap(find.byIcon(Icons.notifications));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notice 0'));
    await tester.pumpAndSettle();
    expect(repo.markedNotice, '0');
    expect(find.text('Item ini telah dipadam.'), findsOneWidget);
    expect(find.byType(EventDetailScreen), findsNothing);
  });

  for (final size in [
    const Size(343, 740),
    const Size(360, 690),
    const Size(800, 1280),
  ]) {
    testWidgets('Three featured tournaments fit at $size', (tester) async {
      await _open(
        tester,
        size,
        const HomeScreen(),
        repo: _LayoutRepository(featured: true),
      );
      final cards = find.byType(FeaturedTournamentCard);
      expect(cards, findsNWidgets(3));
      final first = tester.getRect(cards.at(0));
      final second = tester.getRect(cards.at(1));
      final third = tester.getRect(cards.at(2));
      if (size.width == 800) {
        expect(second.top, first.top);
        expect(second.left, greaterThan(first.left));
        expect(third.top, greaterThan(first.top));
        expect(third.left, first.left);
      } else {
        expect(second.top, greaterThan(first.top));
        expect(second.left, first.left);
      }
      expect(find.text('Dibatalkan'), findsOneWidget);
      expect(find.text('Daftar'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    for (final zeroTrend in [true, false]) {
      testWidgets('Dashboard fits at $size, zero trend $zeroTrend', (
        tester,
      ) async {
        await _open(
          tester,
          size,
          const AdminHomeScreen(),
          signedIn: true,
          repo: _LayoutRepository(zeroTrend: zeroTrend),
        );
        expect(find.text('Papan Pemuka'), findsOneWidget);
        expect(
          find.text(zeroTrend ? 'Belum ada pendaftaran' : 'Ogos'),
          findsOneWidget,
        );
        expect(find.text('3 Pasukan'), findsOneWidget);
        final tiles = [
          find.text('Jumlah Pasukan'),
          find.text('Kejohanan Aktif').first,
          find.text('Kejohanan Baharu'),
          find.text('Sahkan Bayaran'),
        ];
        if (size.width == 800) {
          final rectangles = [
            for (final tile in tiles)
              tester.getRect(
                find.ancestor(of: tile, matching: find.byType(InkWell)),
              ),
          ];
          for (var i = 1; i < rectangles.length; i++) {
            expect(rectangles[i].left, greaterThan(rectangles[i - 1].left));
            expect(rectangles[i].top, rectangles.first.top);
          }
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final language in ['ms', 'en']) {
    testWidgets('v0.5.1 strings are present in $language', (tester) async {
      await _open(
        tester,
        const Size(360, 690),
        const HomeScreen(),
        lang: language,
      );
      final context = tester.element(find.byType(HomeScreen));
      for (final key in [
        'home_banner_title',
        'home_banner_subtitle',
        'home_featured',
        'home_no_events',
        'register_short',
        'notice_deleted',
        'dashboard',
        'dashboard_subtitle',
        'dashboard_teams',
        'dashboard_active',
        'dashboard_actions',
        'dashboard_new',
        'dashboard_payment',
        'dashboard_team_count',
        'dashboard_manage',
        'dashboard_trend',
        'dashboard_no_entries',
      ]) {
        expect(context.tr(key).trim(), isNot(isIn(['', key])), reason: key);
      }
    });
  }

  testWidgets('Home pull refresh removes a deleted tournament', (tester) async {
    final repo = _LayoutRepository();
    await _open(tester, const Size(343, 740), const HomeScreen(), repo: repo);
    expect(find.text('Kejohanan Bintulu'), findsOneWidget);
    repo.showTournament = false;
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(find.text('Kejohanan Bintulu'), findsNothing);
    expect(find.text('Tiada kejohanan'), findsOneWidget);
  });

  testWidgets('Home reloads after a root route, tab switch, and app resume', (
    tester,
  ) async {
    final repo = _LayoutRepository();
    await _open(
      tester,
      const Size(360, 690),
      const HomeScreen(),
      repo: repo,
      routed: true,
    );
    expect(find.text('Kejohanan Bintulu'), findsOneWidget);
    final router = GoRouter.of(tester.element(find.byType(HomeScreen)));
    router.push('/takwim');
    await tester.pumpAndSettle();
    repo.showTournament = false;
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Tiada kejohanan'), findsOneWidget);

    router.go('/kejohanan');
    await tester.pumpAndSettle();
    repo.showTournament = true;
    router.go('/home');
    await tester.pumpAndSettle();
    expect(find.text('Kejohanan Bintulu'), findsOneWidget);

    repo.showTournament = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Tiada kejohanan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('A club saves hosted results as a draft', (tester) async {
    final repo = _LayoutRepository(kind: 'club');
    await _open(
      tester,
      const Size(343, 740),
      const HomeScreen(),
      repo: repo,
      signedIn: true,
      routed: true,
    );
    final router = GoRouter.of(tester.element(find.byType(HomeScreen)));
    router.push('/kejohanan-anjuran');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kejohanan Bintulu'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.leaderboard_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(SwitchListTile), findsNothing);
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(repo.savedResultId, 'hosted');
    expect(repo.savedPublish, isNull);
    expect(
      find.text('Keputusan dihantar kepada BBSA untuk diterbitkan'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final language in ['ms', 'en']) {
    testWidgets('Section 9 errors are translated in $language', (tester) async {
      await _open(
        tester,
        const Size(343, 740),
        const SizedBox(),
        lang: language,
      );
      final context = tester.element(find.byType(SizedBox).last);
      for (final key in [
        'admin_only',
        'not_authorized',
        'not_found',
        'reason_required',
        'not_cancellable',
        'entry_closed',
        'logo_not_club',
        'club_not_active',
        'bad_image',
        'announcement_expiry_order',
        'bad_rows',
        'result_bad_position',
        'label_required',
        'duplicate_result',
        'member_not_found',
      ]) {
        expect(context.tr(key), isNot(isIn(['', key])), reason: key);
      }
    });
  }

  for (final size in [const Size(343, 740), const Size(360, 690)]) {
    final viewport = '${size.width.toInt()}x${size.height.toInt()}';
    for (final (lang, labels) in [
      (
        'ms',
        [
          'Takwim',
          'Kejohanan',
          'Pengumuman',
          'Galeri',
          'AJK BBSA',
          'Hubungi Kami',
        ],
      ),
      (
        'en',
        [
          'Calendar',
          'Tournaments',
          'Announcements',
          'Gallery',
          'Committee',
          'Contact Us',
        ],
      ),
    ]) {
      testWidgets('Home fits at $viewport in $lang', (tester) async {
        await _open(tester, size, const HomeScreen(), lang: lang);
        final menu = find.ancestor(
          of: find.byTooltip('Open navigation menu'),
          matching: find.byType(IconButton),
        );
        expect(
          tester
              .getTopLeft(find.byWidget(tester.widget<IconButton>(menu).icon))
              .dy,
          greaterThanOrEqualTo(_statusBar),
        );
        expect(
          tester.getTopLeft(find.byIcon(Icons.login)).dy,
          greaterThanOrEqualTo(_statusBar),
        );

        final grid = find.byType(GridView);
        await tester.ensureVisible(grid);
        await tester.pumpAndSettle();
        final tiles = find.descendant(of: grid, matching: find.byType(InkWell));
        expect(tiles, findsNWidgets(6));
        final bounds = [
          for (final tile in tiles.evaluate())
            tester.getRect(find.byWidget(tile.widget)),
        ];
        for (var i = 0; i < labels.length; i++) {
          final finder = find.descendant(
            of: grid,
            matching: find.text(labels[i]),
          );
          expect(finder, findsOneWidget);
          final label = tester.widget<Text>(finder);
          final singleLine = TextPainter(
            text: TextSpan(text: label.data, style: label.style),
            textDirection: TextDirection.ltr,
          )..layout();
          expect(tester.getSize(finder).height, closeTo(singleLine.height, 1));
          singleLine.dispose();
          expect(bounds[i].width, closeTo(bounds.first.width, 0.01));
          expect(bounds[i].height, closeTo(bounds.first.height, 0.01));
          expect(bounds[i].top, bounds[i < 3 ? 0 : 3].top);
          expect(bounds[i].left, closeTo(bounds[i % 3].left, 0.01));
        }
        expect(bounds[3].top, greaterThan(bounds[0].top));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Home bell clears the status bar at $viewport', (tester) async {
      await _open(tester, size, const HomeScreen(), signedIn: true);
      expect(
        tester.getTopLeft(find.byIcon(Icons.notifications)).dy,
        greaterThanOrEqualTo(_statusBar),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Tournament editor fits at $viewport', (tester) async {
      await _open(tester, size, const TournamentEditorScreen(id: 'event'));
      final category = find.widgetWithText(InputDecorator, 'Kategori');
      final quota = find.widgetWithText(InputDecorator, 'Kuota');
      final host = find.widgetWithText(InputDecorator, 'Anjuran');
      await tester.scrollUntilVisible(
        quota,
        120,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      final categoryDecoration = tester
          .widget<InputDecorator>(category)
          .decoration;
      final quotaDecoration = tester.widget<InputDecorator>(quota).decoration;
      final hostDecoration = tester.widget<InputDecorator>(host).decoration;
      expect(hostDecoration.filled, isTrue);
      expect(hostDecoration.fillColor, categoryDecoration.fillColor);
      expect(hostDecoration.border, categoryDecoration.border);
      expect(categoryDecoration.filled, isTrue);
      expect(categoryDecoration.fillColor, quotaDecoration.fillColor);
      expect(categoryDecoration.border, quotaDecoration.border);
      expect(categoryDecoration.contentPadding, quotaDecoration.contentPadding);
      final categoryBounds = tester.getRect(category);
      final quotaBounds = tester.getRect(quota);
      expect(categoryBounds.height, closeTo(quotaBounds.height, 1));
      expect(quotaBounds.top - categoryBounds.bottom, closeTo(12, 1));
      final labelBounds = tester.getRect(find.text('Kuota'));
      expect(labelBounds.top, greaterThan(categoryBounds.bottom));
      final categoryLabel = tester.getRect(find.text('Kategori'));
      expect(categoryBounds.contains(categoryLabel.topLeft), isTrue);
      expect(categoryBounds.contains(categoryLabel.bottomRight), isTrue);
      expect(labelBounds.top, greaterThanOrEqualTo(_statusBar));
      expect(labelBounds.bottom, lessThan(size.height));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Hosted tournaments list fits at $viewport', (tester) async {
      await _open(
        tester,
        size,
        const HostedTournamentsScreen(),
        repo: _LayoutRepository(kind: 'club'),
        signedIn: true,
      );
      expect(find.text('Kejohanan Anjuran Kami'), findsOneWidget);
      expect(find.widgetWithText(Chip, 'Dibatalkan'), findsOneWidget);
      expect(find.text('Hujan lebat'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Cancelled card with a long host name fits at $viewport', (
      tester,
    ) async {
      final repo = _LayoutRepository(cancelled: true);
      await _open(tester, size, const EventsScreen(), repo: repo);
      expect(
        find.text('Anjuran: ${_LayoutRepository.longHost}'),
        findsOneWidget,
      );
      expect(find.widgetWithText(Chip, 'Dibatalkan'), findsOneWidget);
      expect(find.text('Hujan lebat'), findsOneWidget);
      expect(find.text('Daftar Pasukan'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Club card with a logo fits at $viewport', (tester) async {
      await _open(
        tester,
        size,
        const CardScreen(),
        repo: _LayoutRepository(kind: 'club'),
        signedIn: true,
      );
      final avatar = tester.widget<Image>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Image &&
              widget.image is ResizeImage &&
              (widget.image as ResizeImage).imageProvider is NetworkImage,
        ),
      );
      expect(
        ((avatar.image as ResizeImage).imageProvider as NetworkImage).url,
        endsWith('/club-logos/club/logo.png'),
      );
      expect(find.text('Tukar logo'), findsOneWidget);
      expect(find.text('Buang logo'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Announcement expiry field fits at $viewport', (tester) async {
      await _open(
        tester,
        size,
        const AnnouncementEditorScreen(id: 'news'),
        signedIn: true,
      );
      expect(find.text('Tarikh tamat'), findsOneWidget);
      final clear = find.byIcon(Icons.close);
      expect(clear, findsOneWidget);
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(clear, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Calendar row with photos fits at $viewport', (tester) async {
      await _open(tester, size, const CalendarScreen());
      await tester.tap(find.text('Selesai'));
      await tester.pumpAndSettle();
      expect(
        find.text('Anjuran: ${_LayoutRepository.longHost}'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(OutlinedButton, 'Lihat Gambar'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    for (final (name, screen) in [
      ('Manage tournaments', const AdminTournamentsScreen()),
      ('Public tournaments', const EventsScreen()),
    ]) {
      testWidgets('$name date chips align at $viewport', (tester) async {
        await _open(tester, size, screen);
        const labels = ['Semua', 'Bulan ini', 'Tahun ini', 'Pilih tarikh'];
        final chips = [
          for (final label in labels) find.widgetWithText(ChoiceChip, label),
        ];
        final tabLeft = tester.getTopLeft(find.byType(PillTabs)).dx;
        final first = tester.getRect(chips.first);
        expect(tabLeft, closeTo(16, 1));
        expect(first.left, closeTo(tabLeft, 1));
        final baseline = tester.getBottomLeft(find.text(labels.first)).dy;
        for (var i = 0; i < chips.length; i++) {
          final chip = tester.getRect(chips[i]);
          expect(chip.top, closeTo(first.top, 1));
          expect(chip.height, closeTo(first.height, 1));
          expect(
            tester.getBottomLeft(find.text(labels[i])).dy,
            closeTo(baseline, 1),
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}

EntryRow _entry(
  String id,
  String name,
  String player, {
  String status = 'confirmed',
}) => EntryRow.fromJson({
  'entry_id': id,
  'team_name': name,
  'status': status,
  'players': [
    {'full_name': player, 'id_type': 'other'},
  ],
});

class _LayoutRepository implements Repository {
  _LayoutRepository({
    this.kind = 'officer',
    this.cancelled = false,
    this.unread = 0,
    this.featured = false,
    this.zeroTrend = false,
    this.showTournament = true,
  });

  int unread;
  String noticeType = 'tournament';
  bool readFails = false;
  bool completed = false;
  String startsOn = '2026-12-19';
  int resultLoads = 0;
  List<ResultRow> draftRows = [ResultRow(position: 1, label: 'Team A')];
  List<ResultRow> savedRows = [];
  final savedRevisions = <int>[];
  int revision = 3;
  bool staleOnce = false;
  Future<String>? resetResult;
  String? deadline;
  Map<String, dynamic>? savedTournament;
  List<EntryRow> entryRows = [];
  Future<String>? albumSave;
  Future<void>? photoDelete;
  String? deletedPhoto;
  List<AdminPhoto> albumPhotos = [];
  int albumLoads = 0;
  final bool featured, zeroTrend;
  static const longTitle =
      'Kejohanan Petanque Terbuka Bintulu dan Sebauh dengan Penyertaan Seluruh Sarawak';

  static const longHost =
      'Kelab Sukan Boules Komuniti Bintulu dan Seberang Sebauh Sarawak';
  final String kind;
  final bool cancelled;
  bool showTournament;
  String clubState = 'aktif';
  String? markedNotice;
  String? savedResultId;
  bool? savedPublish;

  @override
  Future<List<PublicClub>> publicClubs() async => [
    PublicClub.fromJson({
      'club_id': 'club',
      'club_no': 'BBSA-K001',
      'name': longHost,
    }),
  ];

  @override
  Future<List<Tournament>> hostedTournaments() async => [
    _tournament('hosted', cancelled: true),
  ];

  @override
  Future<Club?> myClub() async => Club.fromJson({
    'club_no': 'BBSA-K001',
    'name': longHost,
    'contact1_name': 'Ali',
    'state': clubState,
    'logo_path': 'club-logos/club/logo.png',
  });

  @override
  String galleryUrl(String path) => 'https://example.test/$path';

  @override
  Future<Announcement> announcement(String id) async => Announcement(
    id: id,
    title: 'Pengumuman',
    body: 'Makluman BBSA',
    date: DateTime(2026, 12, 1),
    expiresOn: DateTime(2026, 12, 31),
  );

  @override
  Future<List<CalendarTournament>> takwim(int? year) async => [
    CalendarTournament.fromJson({
      'tournament_id': 'event',
      'title': 'Kejohanan Bintulu',
      'category': 'beregu',
      'starts_on': '2026-12-19',
      'ends_on': '2026-12-20',
      'venue_short': 'Bintulu',
      'status': 'completed',
      'host_name': longHost,
      'album_id': 'album',
    }),
  ];
  @override
  Future<List<ResultRow>> adminResults(String tournamentId) async => draftRows;

  @override
  Future<String?> tournamentAlbum(String id, int year) async => null;

  @override
  Future<List<TournamentResult>> results(String id) async {
    resultLoads++;
    return [];
  }

  @override
  Future<List<Map<String, dynamic>>> positionHolders() async => [];

  @override
  Future<List<PlayerSearchResult>> searchMembers(
    String query, {
    int limit = 20,
  }) async => [
    for (var i = 0; i < limit; i++)
      PlayerSearchResult(memberNo: 'BBSA-$i', fullName: 'Ali $i'),
  ];

  @override
  Future<String> requestPasswordReset(
    String identifier,
    String phoneLast4,
  ) async {
    final pending = resetResult;
    if (pending != null) return pending;
    throw const AppException('too_many');
  }

  @override
  Future<List<PublicEntry>> publicEntries(String id) async => [
    PublicEntry.fromJson({
      'team_name': 'Team A',
      'players': ['A', 'B'],
    }),
  ];

  @override
  Future<int> saveResults(
    String id,
    List<ResultRow> rows, {
    required bool? publish,
    required int expectedRev,
  }) async {
    savedRevisions.add(expectedRev);
    if (staleOnce) {
      staleOnce = false;
      revision++;
      draftRows = [ResultRow(position: 1, label: 'Latest team')];
      throw const AppException('stale_results');
    }
    savedRows = rows;
    savedResultId = id;
    savedPublish = publish;
    return expectedRev + 1;
  }

  @override
  Future<void> signIn(String identifier, String password) async {}

  @override
  Future<MemberAccess?> myAccess() async {
    accessCalls++;
    if (accessCalls <= accessFailures.length) {
      throw AppException(accessFailures[accessCalls - 1]);
    }
    if (accessCalls <= accessTimeouts) return Completer<MemberAccess?>().future;
    if (access != null) return access;
    return MemberAccess(
      kind: kind,
      perms: kind == 'officer'
          ? {
              'tournaments.manage',
              'payments.view',
              'results.enter',
              'results.publish',
              'gallery.upload',
              'gallery.delete',
            }
          : {},
    );
  }

  int accessCalls = 0;
  int accessTimeouts = 0;
  List<String> accessFailures = [];
  Future<MemberAccess?>? access;
  final signOutEvents = StreamController<void>.broadcast();

  @override
  Stream<void> get signedOut => signOutEvents.stream;

  @override
  Stream<void> get passwordRecovery => const Stream.empty();

  @override
  Future<bool> restoreSession() async => true;

  @override
  Future<void> signOut() async {}

  @override
  Future<List<Payment>> paymentQueue(String? status) async => [
    Payment(
      id: 'payment',
      date: DateTime(2026, 12),
      amount: 60,
      status: PaymentStatus.pending,
    ),
  ];

  @override
  Future<List<AppNotification>> notifications() async => [
    for (var i = 0; i <= unread; i++)
      AppNotification(
        id: '$i',
        title: 'Notice $i',
        body: 'BBSA',
        linkType: noticeType,
        linkId: 'event',
        createdAt: DateTime(2026, 12),
        read: i == unread || markedNotice == '$i',
      ),
  ];

  @override
  Future<void> markRead(String notificationId) async {
    if (readFails) throw const AppException('error_network');
    markedNotice = notificationId;
  }

  @override
  Future<OfficerDashboard> officerDashboard() async =>
      OfficerDashboard.fromJson({
        'total_entries': 3,
        'active_tournaments': 1,
        'tournaments': [
          {
            'id': 'event',
            'title': longTitle,
            'category': 'beregu',
            'starts_on': '2026-12-19',
            'ends_on': '2026-12-20',
            'entries': 3,
          },
        ],
        'trend': [
          for (var month = 7; month <= 12; month++)
            {
              'month': '2026-${month.toString().padLeft(2, '0')}',
              'entries': zeroTrend ? 0 : month - 6,
            },
        ],
      });

  @override
  Future<List<Tournament>> tournaments({
    required bool completed,
    DateTime? from,
    DateTime? to,
  }) async => !showTournament
      ? []
      : [
          await tournament('event'),
          if (featured) ...[
            _tournament('long', cancelled: false, title: longTitle),
            _tournament('cancelled', cancelled: true),
          ],
        ];

  @override
  Future<List<Tournament>> adminTournaments({
    required bool completed,
    DateTime? from,
    DateTime? to,
  }) async => albumSave == null ? [] : [_tournament('event', cancelled: false)];

  @override
  Future<Tournament> tournament(String id) async {
    if (id == 'event' && !showTournament) throw const AppException('not_found');
    return _tournament(id, cancelled: cancelled);
  }

  Tournament _tournament(
    String id, {
    required bool cancelled,
    String title = 'Kejohanan Bintulu',
  }) => Tournament.fromJson({
    'id': id,
    'title': title,
    'starts_on': startsOn,
    'ends_on': '2026-12-20',
    'venue': 'Gelanggang Bintulu',
    'venue_short': 'Bintulu',
    'format': 'beregu',
    'category': 'beregu',
    'team_size': 2,
    'capacity': 32,
    'gender': 'any',
    'active_member_only': false,
    'results_published': false,
    'host_club_id': 'club',
    'status': cancelled
        ? 'cancelled'
        : completed
        ? 'completed'
        : 'upcoming',
    'results_rev': revision,
    'registration_closes': deadline,
    if (cancelled) 'cancel_reason': 'Hujan lebat',
  }, hostName: longHost);

  @override
  Future<List<EntryRow>> tournamentEntries(String tournamentId) async =>
      entryRows;

  @override
  Future<String> saveTournament(String? id, Map<String, dynamic> fields) async {
    savedTournament = fields;
    return id ?? 'event';
  }

  @override
  Future<List<ContactChannel>> contacts() async => const [
    ContactChannel(kind: 'phone', label: '', value: '012 3456789'),
  ];

  @override
  Future<List<Album>> albums() async {
    albumLoads++;
    return const [
      Album(
        id: 'album',
        title: 'Album ujian',
        date: null,
        coverUrl: null,
        coverPath: null,
        tournamentId: null,
        tournamentTitle: null,
        count: 0,
      ),
    ];
  }

  @override
  Future<List<AdminPhoto>> adminPhotos(String albumId) async => albumPhotos;

  @override
  Future<void> deletePhoto(AdminPhoto photo) async {
    deletedPhoto = photo.id;
    await photoDelete;
  }

  @override
  Future<String> saveAlbum(
    String? id, {
    required String title,
    DateTime? date,
    String? coverUrl,
    String? tournamentId,
  }) async => await albumSave ?? 'album';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
