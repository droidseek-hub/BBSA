import 'package:bbsa_connect/core/l10n.dart';
import 'package:bbsa_connect/core/theme.dart';
import 'package:bbsa_connect/data/clubs_api.dart';
import 'package:bbsa_connect/data/models.dart';
import 'package:bbsa_connect/data/repository.dart';
import 'package:bbsa_connect/router.dart';
import 'package:bbsa_connect/screens/admin.dart';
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

void main() {
  testWidgets('Home pull refresh removes a deleted tournament', (tester) async {
    final repo = _LayoutRepository();
    await _open(tester, const Size(343, 740), const HomeScreen(), repo: repo);
    expect(find.text('Kejohanan Bintulu'), findsOneWidget);
    repo.showTournament = false;
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(find.text('Kejohanan Bintulu'), findsNothing);
    expect(find.text('Tiada kejohanan.'), findsOneWidget);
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
    expect(find.text('Tiada kejohanan.'), findsOneWidget);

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
    expect(find.text('Tiada kejohanan.'), findsOneWidget);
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
          (widget) => widget is Image && widget.image is NetworkImage,
        ),
      );
      expect(
        (avatar.image as NetworkImage).url,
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

class _LayoutRepository implements Repository {
  _LayoutRepository({this.kind = 'officer', this.cancelled = false});

  static const longHost =
      'Kelab Sukan Boules Komuniti Bintulu dan Seberang Sebauh Sarawak';
  final String kind;
  final bool cancelled;
  bool showTournament = true;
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
    'state': 'aktif',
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
  Future<List<ResultRow>> adminResults(String tournamentId) async => [
    ResultRow(position: 1, label: 'Team A'),
  ];

  @override
  Future<List<PublicEntry>> publicEntries(String id) async => [
    PublicEntry.fromJson({
      'team_name': 'Team A',
      'players': ['A', 'B'],
    }),
  ];

  @override
  Future<void> saveResults(
    String id,
    List<ResultRow> rows, {
    required bool? publish,
  }) async {
    savedResultId = id;
    savedPublish = publish;
  }

  @override
  Future<void> signIn(String identifier, String password) async {}

  @override
  Future<MemberAccess> myAccess() async => MemberAccess(kind: kind);

  @override
  Future<List<AppNotification>> notifications() async => [];

  @override
  Future<List<Tournament>> tournaments({
    required bool completed,
    DateTime? from,
    DateTime? to,
  }) async => showTournament ? [await tournament('event')] : [];

  @override
  Future<List<Tournament>> adminTournaments({
    required bool completed,
    DateTime? from,
    DateTime? to,
  }) async => [];

  @override
  Future<Tournament> tournament(String id) async =>
      _tournament(id, cancelled: cancelled);

  Tournament _tournament(String id, {required bool cancelled}) =>
      Tournament.fromJson({
        'id': id,
        'title': 'Kejohanan Bintulu',
        'starts_on': '2026-12-19',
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
        'status': cancelled ? 'cancelled' : 'upcoming',
        if (cancelled) 'cancel_reason': 'Hujan lebat',
      }, hostName: longHost);

  @override
  Future<List<EntryRow>> tournamentEntries(String tournamentId) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
