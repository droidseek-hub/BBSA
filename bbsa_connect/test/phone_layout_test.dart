import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bbsa_connect/data/complaints.dart';
import 'package:file_picker/file_picker.dart';

import 'package:bbsa_connect/core/contact_channels.dart';
import 'package:bbsa_connect/core/l10n.dart';
import 'package:bbsa_connect/core/format.dart';
import 'package:bbsa_connect/screens/info.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:bbsa_connect/main.dart';
import 'package:bbsa_connect/data/app_release.dart';
import 'package:bbsa_connect/widgets/app_update.dart';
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
import 'package:bbsa_connect/screens/clubs.dart';
import 'package:bbsa_connect/screens/events.dart';
import 'package:bbsa_connect/screens/home.dart';
import 'package:bbsa_connect/screens/hosted_tournaments.dart';
import 'package:bbsa_connect/screens/member.dart';
import 'package:bbsa_connect/screens/profile.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:bbsa_connect/state/session.dart';
import 'package:bbsa_connect/widgets/common.dart';
import 'package:bbsa_connect/widgets/tournament_info.dart';
import 'package:cached_network_image/cached_network_image.dart';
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
  double textScale = 1.3,
  Brightness brightness = Brightness.dark,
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
  Widget scale(BuildContext context, Widget? child) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  );
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: session),
      ],
      child: router == null
          ? MaterialApp(theme: buildTheme(brightness: brightness), home: screen, builder: scale)
          : MaterialApp.router(
              theme: buildTheme(brightness: brightness),
              routerConfig: router,
              builder: scale,
            ),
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

void _complaintTests() {
  const size = Size(360, 690);

  Future<GoRouter> start(
    WidgetTester tester,
    _LayoutRepository repo, {
    bool signedIn = false,
    Size viewport = size,
    Brightness brightness = Brightness.dark,
  }) async {
    await _open(
      tester,
      viewport,
      const HomeScreen(),
      repo: repo,
      routed: true,
      signedIn: signedIn,
      brightness: brightness,
    );
    return GoRouter.of(tester.element(find.byType(HomeScreen)));
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String label, String value) async {
    final field = find.widgetWithText(TextField, label);
    await tester.ensureVisible(field);
    await tester.enterText(field, value);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  for (final signedIn in [false, true]) {
    testWidgets(
      'Aduan replaces the fee tile and opens for ${signedIn ? 'officers' : 'the public'}',
      (tester) async {
        await start(tester, _LayoutRepository(), signedIn: signedIn);
        final shortcuts = find.byKey(const ValueKey('home-shortcuts'));
        await tester.scrollUntilVisible(
          shortcuts,
          160,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: shortcuts,
            matching: find.text('Yuran\nKeahlian'),
          ),
          findsNothing,
        );
        await tap(
          tester,
          find.descendant(of: shortcuts, matching: find.text('Aduan')),
        );
        expect(
          find.text(signedIn ? 'Pengurusan Aduan' : 'Hantar aduan baharu'),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets(
    'Complaint form validates all limits and saves the public ticket',
    (tester) async {
      final repo = _LayoutRepository();
      final router = await start(tester, repo);
      router.push('/aduan');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Hantar aduan baharu'));
      final send = find.widgetWithText(FilledButton, 'Hantar aduan');
      const errors = [
        'Nama mesti 2 hingga 80 aksara.',
        'Masukkan nombor telefon yang sah.',
        'Tajuk mesti 3 hingga 120 aksara.',
        'Penerangan mesti 10 hingga 2000 aksara.',
      ];
      await tap(tester, send);
      for (final error in errors) {
        expect(find.text(error), findsOneWidget);
      }
      await enter(tester, 'Nama', 'A' * 81);
      await enter(tester, 'No. telefon', '+' * 13 + '012345678');
      await enter(tester, 'Tajuk', 'T' * 121);
      await enter(tester, 'Penerangan', 'P' * 2001);
      await tap(tester, send);
      for (final error in errors) {
        expect(find.text(error), findsOneWidget);
      }
      expect(repo.complaintSubmission, isNull);
      await enter(tester, 'Nama', 'Nur Ali');
      await enter(tester, 'No. telefon', '+60 12-3456789');
      await enter(tester, 'Tajuk', 'Court surface');
      await enter(tester, 'Penerangan', 'The court needs repair.');
      await tap(tester, send);
      expect(find.text(_LayoutRepository.ticket), findsOneWidget);
      expect(repo.complaintSubmission, (
        'Nur Ali',
        '+60 12-3456789',
        'Court surface',
        'The court needs repair.',
        null,
      ));
      final prefs = await SharedPreferences.getInstance();
      final rows = jsonDecode(prefs.getString('my_complaints')!) as List;
      expect(rows.single, containsPair('ticket', _LayoutRepository.ticket));
      expect(rows.single, containsPair('title', 'Court surface'));
      expect(DateTime.tryParse(rows.single['sent_at'] as String), isNotNull);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Court surface'), findsOneWidget);
      await tap(tester, find.byTooltip('Buang tiket dari telefon'));
      expect(prefs.getString('my_complaints'), '[]');
    },
  );

  testWidgets(
    'Club complaint has a fixed club, accepts a blank phone and stays off the device list',
    (tester) async {
      final repo = _LayoutRepository(kind: 'club')..clubState = 'ditamatkan';
      final router = await start(tester, repo, signedIn: true);
      router.push('/aduan');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Hantar aduan baharu'));
      expect(find.text(_LayoutRepository.longHost), findsOneWidget);
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
      expect(find.text('No. telefon (pilihan)'), findsOneWidget);
      await enter(tester, 'Nama', 'Nur Ali');
      await enter(tester, 'Tajuk', 'Court surface');
      await enter(tester, 'Penerangan', 'The court needs repair.');
      await tap(tester, find.widgetWithText(FilledButton, 'Hantar aduan'));
      expect(repo.complaintSubmission, (
        'Nur Ali',
        null,
        'Court surface',
        'The court needs repair.',
        null,
      ));
      expect(find.text(_LayoutRepository.ticket), findsOneWidget);
      expect(
        (await SharedPreferences.getInstance()).containsKey('my_complaints'),
        isFalse,
      );
    },
  );

  testWidgets(
    'Complaint attachments enforce size and count and report failures with the ticket',
    (tester) async {
      final previous = FilePickerPlatform.instance;
      final picker = _ComplaintFilePicker();
      FilePickerPlatform.instance = picker;
      addTearDown(() => FilePickerPlatform.instance = previous);
      final repo = _LayoutRepository()..failComplaintAttachment = true;
      final router = await start(tester, repo);
      router.push('/aduan');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Hantar aduan baharu'));
      Future<void> pick(String name, int size) async {
        picker.file = _PickedComplaintFile(name, size);
        await tap(tester, find.text('Tambah lampiran'));
        await tap(tester, find.text('Pilih fail'));
      }

      await pick('too-large.pdf', complaintFileLimit + 1);
      expect(
        find.text('Saiz setiap lampiran mestilah tidak melebihi 3 MB.'),
        findsOneWidget,
      );
      for (final name in ['first.pdf', 'second.pdf', 'third.pdf']) {
        await pick(name, 100);
      }
      expect(find.text('Maksimum 3 lampiran.'), findsOneWidget);
      expect(find.text('Tambah lampiran'), findsNothing);
      await enter(tester, 'Nama', 'Nur Ali');
      await enter(tester, 'No. telefon', '0123456789');
      await enter(tester, 'Tajuk', 'Court surface');
      await enter(tester, 'Penerangan', 'The court needs repair.');
      await tap(tester, find.widgetWithText(FilledButton, 'Hantar aduan'));
      expect(find.text(_LayoutRepository.ticket), findsOneWidget);
      expect(
        find.textContaining('second.pdf gagal dilampirkan'),
        findsOneWidget,
      );
      expect(repo.complaintUploads, [
        '1_first.pdf',
        '2_second.pdf',
        '3_third.pdf',
      ]);
      expect(repo.complaintAttachAttempts, [
        'event/test-code-1_first.pdf',
        'event/test-code-2_second.pdf',
        'event/test-code-2_second.pdf',
        'event/test-code-3_third.pdf',
      ]);
    },
  );

  testWidgets(
    'Semak tiket shows status and replies or the ticket not found message',
    (tester) async {
      final router = await start(tester, _LayoutRepository());
      router.push('/aduan');
      await tester.pumpAndSettle();
      await tap(tester, find.widgetWithText(OutlinedButton, 'Semak tiket'));
      await enter(tester, 'Nombor tiket', 'missing');
      final check = find.widgetWithText(FilledButton, 'Semak tiket');
      await tap(tester, check);
      expect(
        find.text('Tiket tidak dijumpai. Semak semula nombor tiket.'),
        findsOneWidget,
      );
      await enter(tester, 'Nombor tiket', _LayoutRepository.ticket);
      await tap(tester, check);
      expect(find.textContaining('Baru diterima'), findsOneWidget);
      expect(find.text('Reply from BBSA'), findsOneWidget);
      expect(find.text('Nur Ali'), findsNothing);
      expect(find.text('court.pdf'), findsNothing);
    },
  );

  testWidgets('Officer counts, expansion, reply and status changes', (
    tester,
  ) async {
    final repo = _LayoutRepository();
    final router = await start(tester, repo, signedIn: true);
    router.push('/aduan');
    await tester.pumpAndSettle();
    expect(find.text('Baru diterima (1)'), findsOneWidget);
    expect(find.text('Dalam siasatan (0)'), findsOneWidget);
    await tap(tester, find.text(_LayoutRepository.ticket));
    expect(find.text('Nur Ali'), findsOneWidget);
    expect(find.text('court.pdf'), findsOneWidget);
    expect(find.text('Reply from BBSA'), findsOneWidget);
    await enter(
      tester,
      'Tulis maklum balas / tindakan di sini…',
      'We will inspect it.',
    );
    await tap(tester, find.widgetWithText(FilledButton, 'Hantar Maklum Balas'));
    expect(repo.complaintReply, ('event', 'We will inspect it.'));
    final save = find.widgetWithText(OutlinedButton, 'Simpan Status');
    await tester.ensureVisible(save);
    expect(tester.widget<OutlinedButton>(save).onPressed, isNull);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Dalam siasatan'));
    expect(tester.widget<OutlinedButton>(save).onPressed, isNotNull);
    await tap(tester, save);
    expect(repo.complaintChange, ('event', ComplaintStatus.siasatan));
    expect(find.text('Baru diterima (0)'), findsOneWidget);
    expect(find.text('Dalam siasatan (1)'), findsOneWidget);
  });

  for (final kind in ['officer', 'club']) {
    testWidgets('Complaint notice opens the linked $kind complaint', (
      tester,
    ) async {
      final repo = _LayoutRepository(kind: kind)..noticeType = 'complaint';
      final router = await start(tester, repo, signedIn: true);
      router.push('/notifikasi');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Notice 0'));
      expect(router.state.uri.toString(), '/aduan?id=event');
      expect(find.text('The court needs repair.'), findsOneWidget);
      expect(find.text('court.pdf'), findsOneWidget);
    });
  }

  for (final viewport in [const Size(343, 740), size]) {
    for (final brightness in Brightness.values) {
      testWidgets('Complaint views fit at $viewport in ${brightness.name}', (
        tester,
      ) async {
        final router = await start(
          tester,
          _LayoutRepository(),
          signedIn: true,
          viewport: viewport,
          brightness: brightness,
        );
        router.push('/aduan?id=event');
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Simpan Status'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
      testWidgets('Sender form fits at $viewport in ${brightness.name}', (
        tester,
      ) async {
        final router = await start(
          tester,
          _LayoutRepository(),
          viewport: viewport,
          brightness: brightness,
        );
        router.push('/aduan');
        await tester.pumpAndSettle();
        await tap(tester, find.text('Hantar aduan baharu'));
        await tester.ensureVisible(find.text('Hantar aduan'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}

void main() {
  _clubDetailTests();
  _complaintTests();
  final dispatcher = TestWidgetsFlutterBinding.ensureInitialized()
      .platformDispatcher;
  setUp(() {
    dispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
  });
  _followup18Tests();
  _mockupTests();
  test('Tournament parses numeric fees and preserves them with entry counts', () async {
    final repo = _LayoutRepository();
    for (final (raw, expected) in <(Object?, double?)>[
      (30, 30),
      (30.5, 30.5),
      ('30.00', 30),
      (null, null),
    ]) {
      repo.entryFee = raw;
      final tournament = await repo.tournament('event');
      expect(tournament.entryFee, expected);
      expect(tournament.withEntries(1).entryFee, expected);
    }
  });

  test('Tournament fee output distinguishes missing, free and paid fees', () {
    expect(formatFee(null), isNull);
    expect(formatFee(0), 'Percuma');
    expect(formatFee(0, lang: Lang.en), 'Free');
    expect(formatFee(30), 'RM30.00');
    expect(formatFee(30.5), 'RM30.50');
  });

  for (final (input, expected, errorCode, message) in <
    (String, double?, String?, String?)
  >[
    ('', null, null, null),
    ('25.5', 25.5, null, null),
    ('10001', null, null, 'Contribution must be between RM0 and RM10,000.'),
    ('-1', null, null, 'Contribution must be between RM0 and RM10,000.'),
    ('25.555', null, null, 'Enter an amount with at most 2 decimal places.'),
    ('25.5', 25.5, '23514', 'Contribution must be between RM0 and RM10,000.'),
  ]) {
    testWidgets('Tournament editor fee "$input" with server error $errorCode', (
      tester,
    ) async {
      final repo = _LayoutRepository()
        ..entryFee = 30
        ..tournamentSaveError = errorCode;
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
      final field = find.widgetWithText(TextField, 'Contribution (RM)');
      await tester.scrollUntilVisible(
        field,
        150,
        scrollable: find.descendant(
          of: find.byType(TournamentEditorScreen),
          matching: find.byType(Scrollable),
        ).first,
      );
      expect(tester.widget<TextField>(field).controller!.text, '30.00');
      await tester.enterText(field, input);
      await tester.tap(find.widgetWithText(RedButton, 'Save'));
      await tester.pumpAndSettle();
      if (message != null) expect(find.text(message), findsOneWidget);
      if (message == null || errorCode != null) {
        expect(repo.savedTournament, containsPair('entry_fee', expected));
      } else {
        expect(repo.savedTournament, isNull);
      }
    });
  }

  for (final fee in <double?>[30, 0, null]) {
    testWidgets('Public registration displays the appropriate fee for $fee', (
      tester,
    ) async {
      final repo = _LayoutRepository()
        ..entryFee = fee
        ..startsOn = '2099-12-19';
      await _open(
        tester,
        const Size(360, 690),
        const EventRegisterScreen(id: 'event'),
        repo: repo,
      );
      expect(find.byType(RegistrationForm), findsOneWidget);
      expect(find.text('Sumbangan'), fee == null ? findsNothing : findsOneWidget);
      expect(find.text('RM30.00'), fee == 30 ? findsOneWidget : findsNothing);
      expect(find.text('Percuma'), fee == 0 ? findsOneWidget : findsNothing);
      if (fee == 30) {
        await tester.scrollUntilVisible(
          find.text('Cara Bayar Sumbangan'),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Cara Bayar Sumbangan'), findsOneWidget);
      } else {
        expect(find.byType(RadioListTile<String>), findsNothing);
      }
    });
  }

  for (final size in [const Size(343, 740), const Size(360, 690)]) {
    for (final fee in <double?>[30, null]) {
      testWidgets('Kejohanan card with fee $fee fits at $size and 1.3x text', (
        tester,
      ) async {
        final repo = _LayoutRepository()
          ..entryFee = fee
          ..tournamentHost = 'Kelab Bintulu'
          ..startsOn = '2099-12-19';
        await _open(
          tester,
          size,
          const EventsScreen(),
          repo: repo,
          textScale: 1.3,
        );
        final card = find.byType(EventCard);
        expect(card, findsOneWidget);
        final feeIcon = find.descendant(
          of: card,
          matching: find.byIcon(Icons.payments_outlined),
        );
        expect(feeIcon, fee == null ? findsNothing : findsOneWidget);
        expect(find.text('Sumbangan RM30.00'), fee == null ? findsNothing : findsOneWidget);
        expect(tester.getRect(card).right, lessThanOrEqualTo(size.width));
        expect(tester.getRect(card).bottom, lessThanOrEqualTo(size.height));
        expect(tester.takeException(), isNull);
      });
    }
  }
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

  testWidgets('Generic access failures retry and leave connecting', (
    tester,
  ) async {
    final repo = _LayoutRepository()..accessFailures = ['error_generic'];
    final session = await _openPendingHome(tester, repo);
    await tester.pump(const Duration(seconds: 3));
    expect(session.signedIn, isTrue);
    expect(repo.accessCalls, 2);
  });

  testWidgets('Handover returns home without an access error', (tester) async {
    final repo = _LayoutRepository()
      ..access = Future.value(
        const MemberAccess(kind: 'officer', perms: {'positions.assign'}),
      );
    await _open(
      tester,
      const Size(390, 800),
      const HomeScreen(),
      repo: repo,
      signedIn: true,
      routed: true,
      lang: 'en',
    );
    final context = tester.element(find.byType(HomeScreen));
    final session = context.read<Session>();
    GoRouter.of(context).push('/admin/jawatan');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Assign Position'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'TEST-2');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(session.signedIn, isFalse);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(session.accessError.value, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Audit filter translates all new tables', (tester) async {
    await _open(
      tester,
      const Size(360, 700),
      const AuditScreen(),
      signedIn: true,
      lang: 'en',
    );
    final items = tester
        .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
        .items!;
    for (final table in [
      'clubs',
      'payment_info',
      'about_page',
      'entry_payments',
      'complaints',
      'complaint_replies',
      'club_presidents',
    ]) {
      final item = items.singleWhere((item) => item.value == table);
      expect((item.child as Text).data, isNot('audit_$table'));
    }
  });

  testWidgets('Sign-out cancels a scheduled network retry', (tester) async {
    final repo = _LayoutRepository()..accessFailures = ['error_network'];
    final session = await _openPendingHome(tester, repo);
    expect(repo.accessCalls, 1);
    await session.signOut();
    await tester.pump(const Duration(seconds: 30));
    expect(repo.accessCalls, 1);
    expect(session.accessPending, isFalse);
    expect(find.byIcon(Icons.notifications), findsOneWidget);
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
    expect(find.byIcon(Icons.notifications), findsOneWidget);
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
    GoRouter.of(tester.element(find.byType(HomeScreen))).push('/login');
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

  testWidgets('handover hides stale controls only after a failed check', (tester) async {
    final repo = _LayoutRepository();
    final session = Session(repo);
    addTearDown(session.dispose);
    await session.signIn('officer', 'test');
    final pending = <bool>[];
    session.addListener(() => pending.add(session.accessPending));
    await session.refreshAccess(afterAssignment: true);
    expect(pending, [false]);
    repo.accessFailures = List.filled(7, 'error_network');
    await session.refreshAccess(afterAssignment: true);
    expect(session.accessPending, isTrue);
    expect(session.hasAdminAccess, isFalse);
    expect(session.perms, isEmpty);
    for (final seconds in [3, 6, 12, 24]) {
      await tester.pump(Duration(seconds: seconds));
    }
    expect(session.accessOffline, isTrue);
    await session.refreshAccess();
    expect(session.hasAdminAccess, isTrue);
  });

  testWidgets('mark all sends 190 unread IDs once and clears the bell', (tester) async {
    final repo = _LayoutRepository(unread: 190);
    await _open(tester, const Size(360, 690), const NotificationsScreen(),
        repo: repo, signedIn: true);
    final action = find.text('Tandai semua dibaca');
    final session = tester.element(action).read<Session>();
    expect(session.unreadNotices.value, 190);
    final press = tester.widget<TextButton>(find.widgetWithText(TextButton,
        'Tandai semua dibaca')).onPressed!;
    press();
    press();
    await tester.pumpAndSettle();
    expect(repo.markedBatches.single, List.generate(190, (i) => '$i'));
    expect(session.unreadNotices.value, 0);
    expect(action, findsNothing);
  });

  testWidgets('pull replaces initial event and removes cancelled registration', (tester) async {
    final repo = _LayoutRepository(cancelled: true)..startsOn = '2099-12-19';
    final initial = repo._tournament('event', cancelled: false);
    await _open(tester, const Size(360, 900),
        EventDetailScreen(id: 'event', initial: initial), repo: repo);
    expect(find.text('Daftar Pasukan'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 360));
    await tester.pumpAndSettle();
    expect(find.text('Daftar Pasukan'), findsNothing);
    expect(find.textContaining('Hujan lebat'), findsOneWidget);
  });

  testWidgets('returning to an event replaces its initial registration state', (tester) async {
    final repo = _LayoutRepository(cancelled: true)..startsOn = '2099-12-19';
    await _open(tester, const Size(360, 900), EventDetailScreen(
      id: 'event', initial: repo._tournament('event', cancelled: false),
    ), repo: repo);
    expect(find.text('Daftar Pasukan'), findsOneWidget);
    final navigator = Navigator.of(tester.element(find.byType(EventDetailScreen)));
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('Daftar Pasukan'), findsNothing);
    expect(find.textContaining('Hujan lebat'), findsOneWidget);
  });

  testWidgets('empty publication stops before save', (tester) async {
    final repo = _LayoutRepository()..draftRows = [];
    await _open(tester, const Size(360, 900), const ResultsEditorScreen(id: 'event'),
        repo: repo, signedIn: true);
    await tester.scrollUntilVisible(find.byType(SwitchListTile), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(RedButton, 'Simpan'));
    await tester.pumpAndSettle();
    expect(repo.savedRevisions, isEmpty);
    expect(find.text('Masukkan sekurang-kurangnya satu pemenang sebelum terbitkan.'), findsOneWidget);
  });

  const winner = 'Aurora (Pemain Awan Perak, Pemain Bintang Jingga)';
  testWidgets('190 teams preserve duplicate winners and legacy labels', (tester) async {
    final repo = _LayoutRepository()
      ..draftRows = [ResultRow(position: 1, label: 'Aurora')]
      ..entryRows = [
        for (var i = 0; i < 190; i++)
          EntryRow.fromJson({
            'entry_id': '$i',
            'team_name': i == 0 ? 'Aurora' : i == 1 ? ' aurora ' : 'Team $i',
            'status': 'confirmed',
            'players': [
              for (final name in ['Pemain Awan Perak', 'Pemain Bintang Jingga'])
                {'full_name': i == 0 ? name : '$name $i', 'id_type': 'other'},
            ],
          }),
      ];
    await _open(tester, const Size(360, 690), const HomeScreen(),
        repo: repo, signedIn: true, routed: true);
    final router = GoRouter.of(tester.element(find.byType(HomeScreen)));
    const route = '/admin/kejohanan/event/keputusan';
    router.push(route);
    await tester.pumpAndSettle();
    final picker = find.byType(DropdownButtonFormField<String>);
    expect(find.text('Aurora'), findsOneWidget);
    tester.widget<DropdownButtonFormField<String>>(picker).onChanged!('0');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(RedButton, 'Simpan'));
    await tester.pumpAndSettle();
    expect(repo.savedRows.single.label, winner);
    repo.draftRows = repo.savedRows;
    router.push(route);
    await tester.pumpAndSettle();
    expect(tester.widget<DropdownButtonFormField<String>>(picker).initialValue, '0');
  });

  for (final calendar in [false, true]) {
    testWidgets('long public winner fits at 320 and 1.3x, calendar=$calendar', (tester) async {
      final repo = _LayoutRepository()
        ..published = true
        ..publicResults = [for (var i = 1; i <= 3; i++) TournamentResult(i, winner)];
      await _open(tester, const Size(320, 740),
          calendar ? const CalendarScreen() : const TournamentResultsScreen(id: 'event'),
          repo: repo, textScale: 1.3);
      if (calendar) {
        await tester.tap(find.text('Selesai'));
        await tester.pumpAndSettle();
        expect(find.textContaining(winner), findsOneWidget);
      } else {
        expect(find.text(winner), findsNWidgets(3));
        await tester.scrollUntilVisible(find.textContaining(winner, findRichText: true).last,
            250, scrollable: find.byType(Scrollable).first);
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(find.textContaining('(Johan)', findRichText: true), findsWidgets);
      }
      expect(tester.takeException(), isNull);
    });
  }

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
      await tester.scrollUntilVisible(
        action,
        100,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ).first,
      );
      await tester.pumpAndSettle();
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

  testWidgets('Poster picker disables tournament Save until it returns', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/image_picker');
    final picker = Completer<String?>();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) => picker.future);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _open(
      tester,
      const Size(360, 690),
      const TournamentEditorScreen(id: 'event'),
      signedIn: true,
    );
    await tester.tap(find.byIcon(Icons.add_photo_alternate_outlined));
    await tester.pump();
    expect(tester.widget<RedButton>(find.byType(RedButton)).onPressed, isNull);
    picker.complete(null);
    await tester.pumpAndSettle();
    expect(
      tester.widget<RedButton>(find.byType(RedButton)).onPressed,
      isNotNull,
    );
  });

  testWidgets('Entries return keeps draft and uses newly published status', (
    tester,
  ) async {
    final repo = _LayoutRepository();
    await _open(
      tester,
      const Size(390, 800),
      const HomeScreen(),
      repo: repo,
      lang: 'en',
      signedIn: true,
      routed: true,
    );
    final router = GoRouter.of(tester.element(find.byType(HomeScreen)));
    router.push('/admin/kejohanan/event');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Draft event');
    await tester.scrollUntilVisible(
      find.text('Entries'),
      240,
      scrollable: find
          .descendant(
            of: find.byType(TournamentEditorScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Entries'));
    await tester.pumpAndSettle();
    repo.completed = repo.published = true;
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(RedButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repo.savedTournament?['title'], 'Draft event');
    expect(repo.savedTournament?['status'], 'completed');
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
      scrollable: find
          .descendant(
            of: find.byType(TournamentEditorScreen),
            matching: find.byType(Scrollable),
          )
          .first,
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

  testWidgets('The first tournament entry is numbered 1.', (tester) async {
    final repo = _LayoutRepository()
      ..entryRows = [_entry('first', 'First team', 'Ali')];
    await _open(
      tester,
      const Size(360, 690),
      const TournamentEntriesScreen(id: 'event'),
      repo: repo,
      signedIn: true,
    );
    final entry = find.ancestor(
      of: find.text('First team'),
      matching: find.byType(SurfaceCard),
    );
    expect(find.descendant(of: entry, matching: find.text('1.')), findsOneWidget);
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
    'Duplicate names are selectable by entry ID and save the displayed label',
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
      expect(repo.savedRows.single.label, 'Club team (Siti)');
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
    GoRouter.of(tester.element(find.byType(HomeScreen))).push('/login');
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

  testWidgets('Signed-out Home shows a disabled bell without an unread badge', (
    tester,
  ) async {
    await _open(
      tester,
      const Size(360, 690),
      const HomeScreen(),
      repo: _LayoutRepository(unread: 3),
    );
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byIcon(Icons.notifications),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNull,
    );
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
    await tester.drag(find.byType(ListView), const Offset(0, 320));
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
    testWidgets('Home shows only the next upcoming tournament at $size', (
      tester,
    ) async {
      await _open(
        tester,
        size,
        const HomeScreen(),
        repo: _LayoutRepository(featured: true),
      );
      expect(find.text('KEJOHANAN AKAN DATANG'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
      expect(find.text('Dibatalkan'), findsNothing);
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
        final teamCount = find.text('3 Pasukan');
        await tester.scrollUntilVisible(teamCount, 100);
        expect(teamCount, findsOneWidget);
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
        final trend = find.text(zeroTrend ? 'Belum ada pendaftaran' : 'Ogos');
        await tester.scrollUntilVisible(trend, 100);
        expect(trend, findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final language in ['ms', 'en']) {
    testWidgets('Home and mockup strings are present in $language', (
      tester,
    ) async {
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
        'home_upcoming_label',
        'home_banner_image',
        'membership',
        'join_club_info',
        'about_us',
        'about_intro',
        'register_tournament',
        'either_or',
        'reset_footnote',
        'back_to_login',
        'digital_card',
        'affiliated_club',
        'active_club',
        'card_word_one',
        'card_word_two',
        'card_terminated',
        'card_valid_until',
        'representative',
        'representative_two',
        'administration',
        'gallery_search',
        'gallery_title',
        'gallery_no_matches',
        'gallery_year',
        'gallery_photo_count',
        'view_album',
        'winners_congrats',
        'full_results',
        'result_place_1',
        'result_place_2',
        'result_place_3',
        'result_place_4',
        'result_place_n',
        'back_to_events',
        'register_now',
        'registration_not_yet',
        'registration_full',
        'registration_closed_short',
        'entry_id_retention',
        'entry_id_consent',
        'payment_screen_title',
        'pay_annual_heading',
        'pay_receipt_notice',
        'pay_cash_notice',
        'upload_receipt',
        'submit_receipt',
        'scan_duitnow',
        'bank_transfer_title',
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
    await tester.drag(find.byType(ListView), const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(find.text('Kejohanan Bintulu'), findsNothing);
    expect(find.text('Tiada kejohanan akan datang'), findsOneWidget);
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
    expect(find.text('Tiada kejohanan akan datang'), findsOneWidget);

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
    expect(find.text('Tiada kejohanan akan datang'), findsOneWidget);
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
          'Keahlian',
          'Kejohanan',
          'Takwim',
          'Aduan',
          'Pengumuman',
          'Galeri',
          'Tentang Kami',
          'Hubungi\nKami',
        ],
      ),
      (
        'en',
        [
          'Membership',
          'Tournaments',
          'Event Calendar',
          'Complaints',
          'Announcements',
          'Gallery',
          'About Us',
          'Contact\nUs',
        ],
      ),
    ]) {
      testWidgets('Home fits at $viewport in $lang', (tester) async {
        await _open(tester, size, const HomeScreen(), lang: lang);
        expect(
          tester.getTopLeft(find.byIcon(Icons.menu)).dy,
          greaterThanOrEqualTo(_statusBar),
        );
        final grid = find.byKey(const ValueKey('home-shortcuts'));
        await tester.scrollUntilVisible(grid, 160, scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        final tiles = find.descendant(
          of: grid,
          matching: find.byType(SurfaceCard),
        );
        expect(tiles, findsNWidgets(8));
        for (var i = 0; i < labels.length; i++) {
          final tile = tiles.at(i);
          expect(
            find.descendant(of: tile, matching: find.text(labels[i])),
            findsOneWidget,
          );
          final bounds = tester.getRect(tile);
          expect(bounds.top, tester.getRect(tiles.at(i < 4 ? 0 : 4)).top);
          expect(
            bounds.left,
            closeTo(tester.getRect(tiles.at(i % 4)).left, .01),
          );
        }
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
      await Scrollable.ensureVisible(tester.element(quota), alignment: .8);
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
      expect(find.text('Dibatalkan'), findsOneWidget);
      expect(find.text('Hujan lebat'), findsOneWidget);
      expect(find.text('Daftar Sekarang'), findsNothing);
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
      final avatar = find.descendant(
        of: find.byType(ClubLogo),
        matching: find.byType(CachedNetworkImage),
      );
      final image = tester.widget<CachedNetworkImage>(avatar);
      expect(image.imageUrl, endsWith('/club-logos/club/logo.png'));
      expect(tester.getSize(avatar), const Size.square(104));
      expect(
        image.memCacheWidth,
        (104 * 16 / 9 * tester.view.devicePixelRatio).round(),
      );
      expect(find.byType(QrImageView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Announcement expiry field fits at $viewport', (tester) async {
      await _open(
        tester,
        size,
        const AnnouncementEditorScreen(id: 'news'),
        signedIn: true,
      );
      expect(find.text('Tajuk'), findsOneWidget);
      expect(find.text('Nama Kejohanan'), findsNothing);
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

void _followup18Tests() {
  test('Theme defaults to dark and persists across preferences reloads', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = AppSettings(prefs);
    expect(settings.themeMode, ThemeMode.dark);
    for (final mode in [ThemeMode.light, ThemeMode.system, ThemeMode.dark]) {
      await settings.setThemeMode(mode);
      await prefs.reload();
      final restored = AppSettings(prefs);
      expect(restored.themeMode, mode);
      restored.dispose();
    }
    settings.dispose();
  });

  for (final size in [const Size(343, 740), const Size(360, 690)]) {
    testWidgets('Light Home banner and calendar tab fit at $size', (tester) async {
      await _open(tester, size, const HomeScreen(), brightness: Brightness.light,
        lang: 'en', textScale: 1.3, routed: true,
        repo: _LayoutRepository(featured: true));
      final home = tester.element(find.byType(HomeScreen));
      expect(Theme.of(home).scaffoldBackgroundColor, const Color(0xFFF5F6F8));
      expect(find.byKey(const ValueKey('home-header-streak')), findsOneWidget);
      final banner = find.byWidgetPredicate(
        (widget) => widget is Image &&
            widget.semanticLabel == 'BBSA and affiliated clubs',
      );
      expect(tester.getSize(banner).aspectRatio, closeTo(16 / 9, .001));
      final tab = find.descendant(
        of: find.byKey(const ValueKey('main-tabs')),
        matching: find.text('Event Calendar'),
      );
      expect(tab.hitTestable(), findsOneWidget);
      final upcoming = find.text('UPCOMING TOURNAMENT');
      await tester.scrollUntilVisible(upcoming, 150,
        scrollable: find.byType(Scrollable).first);
      expect(upcoming.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final screen in <Widget>[
    const LoginScreen(),
    const LanguageScreen(),
    const HomeScreen(),
  ]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets(
        'Light ${screen.runtimeType} stripe stays above the title at ${scale}x',
        (tester) async {
          await _open(
            tester,
            const Size(360, 690),
            screen,
            brightness: Brightness.light,
            textScale: scale,
          );
          final stripe = find.descendant(
            of: find.byType(LightBrandStreak),
            matching: find.byType(ShaderMask),
          );
          expect(stripe, findsOneWidget);
          expect(
            tester.getBottomLeft(stripe).dy,
            lessThan(tester.getTopLeft(find.byType(BrandTitle)).dy),
          );
        },
      );
    }
  }

  for (final size in [const Size(343, 740), const Size(360, 690)]) {
    for (final brightness in Brightness.values) {
      testWidgets('Language options fit at $size in $brightness at 1.3x', (
        tester,
      ) async {
        await _open(
          tester,
          size,
          const LanguageScreen(),
          brightness: brightness,
          textScale: 1.3,
        );
        for (final label in [
          'Teruskan dalam Bahasa Melayu',
          'Continue in English',
        ]) {
          final option = find.text(label);
          await tester.ensureVisible(option);
          await tester.pumpAndSettle();
          expect(option.hitTestable(), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final screen in <Widget>[
    const LoginScreen(),
    const ProfileScreen(),
    const CardScreen(),
    const EventsScreen(),
    const TournamentResultsScreen(id: 'event'),
    const GalleryScreen(),
  ]) {
    testWidgets('Light ${screen.runtimeType} fits at 360x690', (tester) async {
      final club = screen is CardScreen || screen is ProfileScreen;
      await _open(tester, const Size(360, 690), screen,
        brightness: Brightness.light, textScale: 1.3, signedIn: club,
        repo: _LayoutRepository(kind: 'club')..published = true
          ..publicResults = [TournamentResult(1, 'Juara')]);
      if (screen is CardScreen) {
        expect(find.byKey(const ValueKey('card-header-streak')), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  _themeSettingTests();
  _updateTests();
}

void _themeSettingTests() {
  for (final systemBrightness in [null, ...Brightness.values]) {
    testWidgets('Theme toggle with saved system brightness $systemBrightness', (
      tester,
    ) async {
      final usesSystem = systemBrightness != null;
      tester.binding.platformDispatcher.platformBrightnessTestValue =
          systemBrightness ?? Brightness.light;
      addTearDown(
        tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
      );
      SharedPreferences.setMockInitialValues({
        'lang': usesSystem ? 'en' : 'ms',
        if (usesSystem) 'theme': 'system',
      });
      final prefs = await SharedPreferences.getInstance();
      final settings = AppSettings(prefs);
      addTearDown(settings.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: settings,
          child: Consumer<AppSettings>(
            builder: (_, settings, _) => MaterialApp(
              theme: ThemeData.light(),
              darkTheme: ThemeData.dark(),
              themeMode: settings.themeMode,
              home: const Scaffold(body: ThemeSetting()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final tile = find.byType(ThemeSetting);
      Brightness brightness() => Theme.of(tester.element(tile)).brightness;
      final startsDark = systemBrightness != Brightness.light;
      final lightTooltip = usesSystem ? 'Switch to light mode' : 'Tukar ke mod cerah';
      final darkTooltip = usesSystem ? 'Switch to dark mode' : 'Tukar ke mod gelap';
      final firstButton = find.byTooltip(startsDark ? lightTooltip : darkTooltip);
      expect(brightness(), startsDark ? Brightness.dark : Brightness.light);
      expect(prefs.getString('theme'), usesSystem ? 'system' : isNull);
      expect(find.byIcon(startsDark ? Icons.light_mode : Icons.dark_mode), findsOneWidget);
      expect(find.byType(DropdownButton<ThemeMode>), findsNothing);

      await tester.tap(firstButton);
      await tester.pumpAndSettle();
      expect(brightness(), startsDark ? Brightness.light : Brightness.dark);
      expect(prefs.getString('theme'), startsDark ? 'light' : 'dark');
      expect(find.byTooltip(startsDark ? darkTooltip : lightTooltip), findsOneWidget);
      expect(find.byIcon(startsDark ? Icons.dark_mode : Icons.light_mode), findsOneWidget);

      await tester.tap(find.text(usesSystem ? 'Theme' : 'Tema'));
      await tester.pumpAndSettle();
      expect(brightness(), startsDark ? Brightness.dark : Brightness.light);
      expect(prefs.getString('theme'), startsDark ? 'dark' : 'light');
      expect(firstButton, findsOneWidget);
    });
  }
}

void _updateTests() {
  testWidgets('A pending update waits for login and an open dialog', (tester) async {
    SharedPreferences.setMockInitialValues({'lang': 'ms'});
    final prefs = await SharedPreferences.getInstance();
    final settings = AppSettings(prefs);
    final session = Session(_LayoutRepository());
    addTearDown(settings.dispose);
    addTearDown(session.dispose);
    final release = Completer<AppRelease>();
    final updater = AppUpdateController(prefs,
      readVersion: () async => '0.6.2',
      fetch: () => release.future,
    );
    await tester.pumpWidget(BbsaApp(settings: settings, session: session, updater: updater));
    await tester.pumpAndSettle();
    final router = GoRouter.of(tester.element(find.byType(HomeScreen)));
    router.go('/login');
    await tester.pumpAndSettle();
    final login = tester.element(find.byType(LoginScreen));
    unawaited(showDialog<void>(
      context: login,
      builder: (context) => AlertDialog(
        title: const Text('Another dialog'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
      ),
    ));
    release.complete(AppRelease.fromJson({
      'tag_name': '0.6.3',
      'assets': [
        {
          'name': 'BBSA.apk',
          'size': 1,
          'browser_download_url': 'https://github.com/droidseek-hub/BBSA/releases/download/v0.6.3/BBSA.apk',
        },
      ],
    }));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Another dialog'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    router.go('/home');
    await tester.pumpAndSettle();
    expect(find.text('Versi baharu 0.6.3 tersedia'), findsOneWidget);
    await tester.tap(find.text('Nanti'));
    await tester.pumpAndSettle();
  });

  for (final scenario in ['newer', 'current', 'offline']) {
    testWidgets('Automatic release checks on start and resume ($scenario)', (tester) async {
      SharedPreferences.setMockInitialValues({'lang': 'ms'});
      final prefs = await SharedPreferences.getInstance();
      final settings = AppSettings(prefs);
      final session = Session(_LayoutRepository());
      addTearDown(settings.dispose);
      addTearDown(session.dispose);
      var now = DateTime(2026, 12, 10);
      var calls = 0;
      final updater = AppUpdateController(
        prefs,
        now: () => now,
        readVersion: () async => '9.1.0',
        fetch: () async {
          calls++;
          if (scenario == 'offline') throw StateError('network error');
          return AppRelease.fromJson({
            'tag_name': scenario == 'newer' ? '9.1.1' : '9.1.0',
            'body': 'Release notes',
            'assets': [
              {
                'name': 'BBSA.apk',
                'size': 1,
                'browser_download_url': 'https://github.com/droidseek-hub/BBSA/releases/download/v9.1.1/BBSA.apk',
              },
            ],
          });
        },
      );
      await tester.pumpWidget(BbsaApp(settings: settings, session: session, updater: updater));
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      expect(calls, 1);
      expect(find.byType(SnackBar), findsNothing);

      Future<void> resumeAfter(Duration delay) async {
        now = now.add(delay);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();
      }

      if (scenario == 'newer') {
        expect(dialog, findsOneWidget);
        await resumeAfter(Duration.zero);
        expect(dialog, findsOneWidget);
        await tester.tap(find.text('Nanti'));
        await tester.pumpAndSettle();
      }
      expect(dialog, findsNothing);
      await resumeAfter(const Duration(hours: 5));
      expect(calls, 1);
      await resumeAfter(const Duration(hours: 1));
      expect(calls, 2);
      expect(dialog, findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      await resumeAfter(const Duration(hours: 18));
      expect(calls, 3);
      expect(dialog, scenario == 'newer' ? findsOneWidget : findsNothing);
      if (scenario == 'newer') {
        await tester.tap(find.text('Nanti'));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      expect(find.text('Semak kemas kini'), findsNothing);
      final version = find.text('Versi 9.1.0');
      await tester.scrollUntilVisible(
        version,
        120,
        scrollable: find.descendant(
          of: find.byType(Drawer),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(version.hitTestable(), findsOneWidget);
      if (scenario == 'current') {
        await tester.tap(version);
        await tester.pumpAndSettle();
        expect(calls, 4);
        expect(find.byType(SnackBar), findsOneWidget);
      }
    });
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

class _ComplaintFilePicker extends FilePickerPlatform {
  PlatformFile? file;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => file;
}

final class _PickedComplaintFile extends PlatformFile {
  _PickedComplaintFile(this.name, this.size);
  @override
  final String name;
  final int size;

  @override
  Future<int> length() async => size;

  @override
  Future<Uint8List> readAsBytes() async => Uint8List(size);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LayoutRepository implements Repository {
  static const ticket = 'AD-2026-7K3QX9MP';
  (String, String?, String, String, String?)? complaintSubmission;
  (String, String)? complaintReply;
  (String, ComplaintStatus)? complaintChange;
  bool failComplaintAttachment = false;
  final complaintUploads = <String>[];
  final complaintAttachAttempts = <String>[];
  bool complaintDeleted = false;
  bool complaintReplyDeleted = false;

  Complaint _complaint({bool private = true}) => Complaint.fromJson({
    'ticket': ticket,
    'title': 'Court surface',
    'status': complaintChange?.$2.name ?? 'baru',
    'created_at': '2026-12-12T06:30:00Z',
    if (private) ...{
      'id': 'event',
      'sender_name': 'Nur Ali',
      'sender_phone': '0123456789',
      'club': {'name': longHost},
      'from_club': true,
      'body': 'The court needs repair.',
      'files': [
        {'path': 'event/court.pdf', 'name': 'court.pdf', 'size': 100},
      ],
    },
    'replies': [
      if (!complaintReplyDeleted)
        {
          'id': 'reply',
          'author_member_id': 'member',
          'body': 'Reply from BBSA',
          'created_at': '2026-12-12T07:30:00Z',
        },
      if (complaintReply case (_, final body))
        {'body': body, 'created_at': '2026-12-12T08:30:00Z'},
    ],
  });

  @override
  Future<ComplaintSubmission> submitComplaint({
    required String name,
    required String? phone,
    required String title,
    required String body,
    String? clubId,
  }) async {
    complaintSubmission = (name, phone, title, body, clubId);
    return (id: 'event', ticket: ticket, uploadCode: 'test-code');
  }

  @override
  Future<String> uploadComplaintFile(
    String id,
    String uploadCode,
    String name,
    Uint8List bytes,
  ) async {
    complaintUploads.add(name);
    return '$id/$uploadCode-$name';
  }

  @override
  Future<void> attachComplaintFile(
    String id,
    String uploadCode,
    String path,
  ) async {
    complaintAttachAttempts.add(path);
    if (failComplaintAttachment && path.endsWith('second.pdf')) {
      throw const AppException('complaint_no_file');
    }
  }

  @override
  Future<Complaint> complaintStatus(String value) async {
    if (value != ticket) throw const AppException('complaint_ticket_not_found');
    return _complaint(private: false);
  }

  @override
  Future<List<Complaint>> myClubComplaints() async => [_complaint()];

  @override
  Future<OfficerComplaints> officerComplaints() async =>
      (complaints: [if (!complaintDeleted) _complaint()], memberId: 'member');

  @override
  Future<void> replyComplaint(String id, String body) async {
    complaintReply = (id, body);
  }

  @override
  Future<void> setComplaintStatus(String id, ComplaintStatus status) async {
    complaintChange = (id, status);
  }

  @override
  Future<void> deleteComplaint(String id) async => complaintDeleted = true;

  @override
  Future<void> deleteComplaintReply(String id) async =>
      complaintReplyDeleted = true;

  @override
  Future<String> complaintFileUrl(String path) async =>
      'https://example.test/$path';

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
  int capacity = 32;
  bool published = false;
  List<TournamentResult> publicResults = [];
  List<Album>? galleryAlbums;
  PaymentInfo details = const PaymentInfo();
  double fee = 60;
  Object? entryFee;
  String tournamentHost = longHost;
  String? tournamentSaveError;

  @override
  Future<double> annualFee() async => fee;

  @override
  Future<PaymentInfo> paymentInfo() async => details;

  @override
  Future<String> paymentQrUrl(String path) async => 'asset:logo';

  @override
  Future<List<Payment>> payments() async => [];

  @override
  Future<List<Club>> listClubs(String query) async => [];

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
    'expires_on': '2026-12-31',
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
      'winners': [for (final r in publicResults) {'position': r.position, 'entry_label': r.label}],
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
    return publicResults;
  }

  @override
  Future<String?> assignPosition(String memberNo, String? position) async {
    access = Future.value(const MemberAccess(kind: 'member'));
    return 'TEST-1';
  }

  @override
  Future<List<Map<String, dynamic>>> auditEntries(String? table) async => [];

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
              'members.view',
              'payments.view',
              'results.enter',
              'results.publish',
              'gallery.upload',
              'gallery.delete',
              'complaints.manage',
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

  final markedBatches = <List<String>>[];
  @override
  Future<void> markRead(List<String> ids) async {
    if (readFails) throw const AppException('error_network');
    markedBatches.add(ids);
    if (ids.length > 1) {
      unread = 0;
    } else {
      markedNotice = ids.single;
    }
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
    'ends_on': startsOn == '2099-12-19' ? '2099-12-20' : '2026-12-20',
    'venue': 'Gelanggang Bintulu',
    'venue_short': 'Bintulu',
    'format': 'beregu',
    'category': 'beregu',
    'team_size': 2,
    'capacity': capacity,
    'entry_fee': entryFee,
    'gender': 'any',
    'active_member_only': false,
    'results_published': published,
    'host_club_id': 'club',
    'status': cancelled
        ? 'cancelled'
        : completed
        ? 'completed'
        : 'upcoming',
    'results_rev': revision,
    'registration_closes': deadline,
    if (cancelled) 'cancel_reason': 'Hujan lebat',
  }, hostName: tournamentHost);

  @override
  Future<List<Map<String, dynamic>>> entryPayments(String tournamentId) async => [];

  @override
  Future<List<EntryRow>> tournamentEntries(String tournamentId) async =>
      entryRows;

  @override
  Future<String> saveTournament(String? id, Map<String, dynamic> fields) async {
    savedTournament = fields;
    if (tournamentSaveError case final code?) throw AppException(code);
    return id ?? 'event';
  }

  @override
  Future<List<ContactChannel>> contacts() async => const [
    ContactChannel(kind: 'phone', label: '', value: '012 3456789'),
  ];

  @override
  Future<List<Album>> albums() async {
    albumLoads++;
    return galleryAlbums ??
        const [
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

void _mockupTests() {
  const phone = Size(360, 690);

  GoRouter router(WidgetTester tester) =>
      GoRouter.of(tester.element(find.byType(HomeScreen)));

  testWidgets(
    'The shell has four ordered tabs and public profile reuses login',
    (tester) async {
      await _open(tester, phone, const HomeScreen(), routed: true);
      final tabs = find.byKey(const ValueKey('main-tabs'));
      expect(
        tester
            .widgetList<Text>(
              find.descendant(of: tabs, matching: find.byType(Text)),
            )
            .map((text) => text.data),
        ['Home', 'Kejohanan', 'Takwim', 'Profil'],
      );
      expect(find.text('Ranking'), findsNothing);
      await tester.tap(
        find.descendant(of: tabs, matching: find.text('Takwim')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CalendarScreen), findsOneWidget);
      await tester.tap(
        find.descendant(of: tabs, matching: find.text('Profil')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.text('Daftar Ahli Baharu'), findsNothing);
      final register = find.text('Daftar Kejohanan');
      await tester.ensureVisible(register);
      await tester.tap(register);
      await tester.pumpAndSettle();
      expect(find.byType(EventsScreen), findsOneWidget);
      await tester.tap(find.byIcon(Icons.date_range));
      await tester.pumpAndSettle();
      expect(find.text('Pilih tarikh'), findsOneWidget);
    },
  );

  for (final kind in ['public', 'club', 'officer']) {
    testWidgets('Home membership opens the correct destination for $kind', (
      tester,
    ) async {
      final repo = _LayoutRepository(kind: kind, showTournament: false);
      await _open(
        tester,
        phone,
        const HomeScreen(),
        routed: true,
        repo: repo,
        signedIn: kind != 'public',
      );
      expect(find.text('Tiada kejohanan akan datang'), findsOneWidget);
      final membership = find.ancestor(
        of: find.text('Keahlian'),
        matching: find.byType(SurfaceCard),
      );
      await tester.scrollUntilVisible(
        membership,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(membership);
      await tester.pumpAndSettle();
      if (kind == 'public') {
        expect(find.textContaining('Yuran RM60 setahun'), findsOneWidget);
      } else {
        expect(
          kind == 'club' ? find.byType(CardScreen) : find.byType(ClubsScreen),
          findsOneWidget,
        );
      }
    });
  }

  testWidgets('Officer profile provides the administration link', (
    tester,
  ) async {
    await _open(
      tester,
      phone,
      const HomeScreen(),
      routed: true,
      signedIn: true,
    );
    router(tester).go('/profil');
    await tester.pumpAndSettle();
    expect(find.text('Pentadbiran'), findsOneWidget);
  });

  testWidgets('A tournament with no remaining capacity shows Penuh', (
    tester,
  ) async {
    final repo = _LayoutRepository()
      ..startsOn = '2099-12-19'
      ..capacity = 1;
    await _open(tester, phone, const EventsScreen(), repo: repo);
    expect(find.text('Penuh'), findsOneWidget);
    expect(find.text('Daftar Sekarang'), findsNothing);
  });

  testWidgets('Gallery searches tournament title and filters by album year', (
    tester,
  ) async {
    final repo = _LayoutRepository()
      ..galleryAlbums = [
        Album(
          id: 'one',
          title: 'Album Satu',
          tournamentTitle: 'Piala Pusingan',
          date: DateTime(2026),
          coverUrl: null,
          count: 8,
        ),
        Album(
          id: 'two',
          title: 'Album Dua',
          date: DateTime(2025),
          coverUrl: null,
          count: 2,
        ),
      ];
    await _open(tester, phone, const GalleryScreen(), repo: repo);
    expect(find.textContaining('8 Foto'), findsOneWidget);
    expect(find.textContaining('Pasukan'), findsNothing);
    await tester.enterText(find.byType(TextField), 'pusingan');
    await tester.pumpAndSettle();
    expect(find.text('Album Satu'), findsOneWidget);
    expect(find.text('Album Dua'), findsNothing);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Tahun 2025'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tahun 2025'));
    await tester.pumpAndSettle();
    expect(find.text('Album Satu'), findsNothing);
    expect(find.text('Album Dua'), findsOneWidget);
  });

  for (final count in [5, 1, 0]) {
    testWidgets('Results render $count published places', (tester) async {
      final repo = _LayoutRepository()
        ..published = count > 0
        ..publicResults = [
          for (var i = 1; i <= 5; i++) TournamentResult(i, 'Team $i'),
        ].take(count == 0 ? 5 : count).toList();
      await _open(
        tester,
        phone,
        const TournamentResultsScreen(id: 'event'),
        repo: repo,
      );
      final first = find.byKey(const ValueKey('podium-1'));
      expect(first, count == 0 ? findsNothing : findsOneWidget);
      if (count == 5) {
        expect(
          tester.getTopLeft(find.byKey(const ValueKey('podium-2'))).dx,
          lessThan(tester.getTopLeft(first).dx),
        );
        expect(
          tester.getTopLeft(first).dx,
          lessThan(
            tester.getTopLeft(find.byKey(const ValueKey('podium-3'))).dx,
          ),
        );
        final scrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.text('5'),
          130,
          scrollable: scrollable,
        );
        expect(find.text('4'), findsOneWidget);
        expect(find.text('5'), findsOneWidget);
      } else {
        expect(find.byKey(const ValueKey('podium-2')), findsNothing);
        expect(find.byKey(const ValueKey('podium-3')), findsNothing);
      }
      if (count == 0) {
        expect(find.text('Keputusan belum diumumkan'), findsOneWidget);
        expect(repo.resultLoads, 0);
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(343, 740), phone]) {
    testWidgets('Mockup routes fit at $size with 1.3x text', (tester) async {
      final repo = _LayoutRepository(kind: 'club')
        ..published = true
        ..publicResults = const [
          TournamentResult(1, 'Team A'),
          TournamentResult(2, 'Team B'),
          TournamentResult(3, 'Team C'),
        ]
        ..startsOn = '2099-12-19'
        ..fee = 73.5
        ..details = const PaymentInfo(
          bankName: 'Test Bank',
          accountNo: '1234567',
          accountName: 'Test Account',
          qrPath: 'test-qr',
        );
      await _open(
        tester,
        size,
        const HomeScreen(),
        routed: true,
        signedIn: true,
        repo: repo,
        textScale: 1.3,
      );
      final go = router(tester);
      expect(tester.takeException(), isNull);
      for (final route in [
        '/profil',
        '/kad',
        '/kejohanan',
        '/events/event/keputusan',
        '/events/event/daftar',
        '/galeri',
        '/yuran',
      ]) {
        go.go(route);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: route);
        if (route == '/profil') {
          expect(find.byType(ProfileScreen), findsOneWidget);
          expect(find.text(_LayoutRepository.longHost), findsOneWidget);
          expect(find.text('BBSA-K001'), findsWidgets);
          final qr = find.byType(QrImageView);
          await tester.scrollUntilVisible(qr, 130);
          expect(qr, findsOneWidget);
          expect(find.text('31 Dis 2026'), findsOneWidget);
        }
        if (route.endsWith('/daftar')) {
          expect(find.byKey(const ValueKey('player-0')), findsOneWidget);
          final registrationScroll = find
              .descendant(
                of: find.byType(RegistrationForm),
                matching: find.byType(Scrollable),
              )
              .first;
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('player-1')),
            100,
            scrollable: registrationScroll,
          );
          await tester.scrollUntilVisible(
            find.text('Daftar Pasukan'),
            150,
            scrollable: registrationScroll,
          );
          expect(find.byKey(const ValueKey('player-2')), findsNothing);
          expect(find.textContaining('Sumbangan'), findsNothing);
          expect(find.text('Daftar Pasukan'), findsOneWidget);
        }
      }
      await tester.tap(find.text('Pembayaran'));
      await tester.pumpAndSettle();
      expect(find.text('Pembayaran Yuran Tahunan (RM73.50)'), findsOneWidget);
      expect(find.text('Test Bank'), findsOneWidget);
      expect(find.text('1234567'), findsOneWidget);
      expect(find.text('Test Account'), findsOneWidget);
      final bank = find.text('Test Bank');
      final qr = find.byKey(const ValueKey('test-qr'));
      expect(qr, findsOneWidget);
      if (size.width < 360) {
        expect(
          tester.getTopLeft(qr).dy,
          greaterThan(tester.getBottomLeft(bank).dy),
        );
      } else {
        expect(
          tester.getTopLeft(qr).dx,
          greaterThan(tester.getTopRight(bank).dx),
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('Login fits at $size with 1.3x text', (tester) async {
      await _open(tester, size, const LoginScreen(), textScale: 1.3);
      expect(find.byType(TextField), findsNWidgets(2));
      expect(find.text('Daftar Kejohanan'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

class _DetailRepository extends _LayoutRepository {
  _DetailRepository({this.terminated = false, bool canDelete = true}) {
    access = Future.value(
      MemberAccess(
        kind: 'officer',
        perms: {
          'members.view',
          'members.edit',
          if (canDelete) 'members.delete',
        },
      ),
    );
  }

  final bool terminated;
  final pending = Completer<void>();
  final reasons = <String>[];
  final reinstated = <String>[];
  int loads = 0;

  @override
  Future<List<Club>> listClubs(String query) async {
    loads++;
    return [
      Club.fromJson({
        'club_no': 'TEST-K001',
        'name': 'Kelab Ujian Sukan Boules Cawangan Bahagian Utara dan Selatan',
        'contact1_name': 'Wakil A',
        'contact1_phone': '000-000-A',
        'contact2_name': 'Wakil B',
        'contact2_phone': '000-000-B',
        'state': terminated ? 'ditamatkan' : 'tidak_aktif',
        if (terminated) 'terminate_reason': 'Sebab ujian',
      }),
    ];
  }

  @override
  Future<void> terminateClub(String number, String reason) async {
    reasons.add(reason);
  }

  @override
  Future<void> reinstateClub(String number) {
    reinstated.add(number);
    return pending.future;
  }
}

void _clubDetailTests() {
  Future<void> open(
    WidgetTester tester,
    _DetailRepository repo, {
    String lang = 'en',
    bool narrow = false,
  }) async {
    await _open(
      tester,
      narrow ? const Size(320, 640) : const Size(400, 850),
      const ClubsScreen(),
      repo: repo,
      signedIn: true,
      lang: lang,
      brightness: lang == 'ms' ? Brightness.light : Brightness.dark,
      textScale: narrow ? 2 : 1,
    );
    final row = tester.getRect(find.byType(ListTile).first);
    await tester.tapAt(row.topLeft + const Offset(32, 24));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  }

  testWidgets('Club detail edit-only officer cannot delete', (tester) async {
    await open(tester, _DetailRepository(canDelete: false));
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Delete'), findsNothing);
    expect(find.text('Termination reason'), findsNothing);
    expect(
      tester.widget<ClubLogoActions>(find.byType(ClubLogoActions)).compact,
      isTrue,
    );
  });

  testWidgets('Club detail termination requires and sends one reason', (
    tester,
  ) async {
    final repo = _DetailRepository();
    await open(tester, repo);
    final initialLoads = repo.loads;
    await tester.ensureVisible(find.text('Terminate'));
    await tester.tap(find.text('Terminate'));
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, 'Terminate');
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('Enter a reason.'), findsOneWidget);
    expect(repo.reasons, isEmpty);
    await tester.enterText(find.byType(TextFormField).last, '  Test reason  ');
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(repo.reasons, ['Test reason']);
    expect(repo.loads, initialLoads + 1);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('Club detail blocks repeated reinstatement and back while busy', (
    tester,
  ) async {
    final repo = _DetailRepository(terminated: true);
    await open(tester, repo);
    final initialLoads = repo.loads;
    expect(find.text('Sebab ujian'), findsOneWidget);
    final button = find.text('Reinstate');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    await tester.tap(button);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(repo.reinstated, ['TEST-K001']);
    repo.pending.complete();
    await tester.pumpAndSettle();
    expect(repo.loads, initialLoads + 1);
    expect(find.byType(BottomSheet), findsNothing);
  });

  for (final lang in ['ms', 'en']) {
    testWidgets('Club detail fits 320px at double text scale in $lang', (
      tester,
    ) async {
      await open(tester, _DetailRepository(), lang: lang, narrow: true);
      for (final text in [
        'Wakil A',
        '000-000-A',
        'Wakil B',
        '000-000-B',
        lang == 'ms' ? 'Belum bayar' : 'Not paid yet',
        lang == 'ms' ? 'Padam' : 'Delete',
      ]) {
        expect(find.text(text), findsOneWidget);
        await tester.ensureVisible(find.text(text));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  }
}
