import 'package:bbsa_connect/core/l10n.dart';
import 'package:bbsa_connect/core/theme.dart';
import 'package:bbsa_connect/data/clubs_api.dart';
import 'package:bbsa_connect/data/models.dart';
import 'package:bbsa_connect/data/repository.dart';
import 'package:bbsa_connect/screens/admin.dart';
import 'package:bbsa_connect/screens/events.dart';
import 'package:bbsa_connect/screens/home.dart';
import 'package:bbsa_connect/state/session.dart';
import 'package:bbsa_connect/widgets/common.dart';
import 'package:flutter_test/flutter_test.dart';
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
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = const FakeViewPadding(top: _statusBar);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetPadding);
  SharedPreferences.setMockInitialValues({'lang': lang});
  final prefs = await SharedPreferences.getInstance();
  final session = Session(_LayoutRepository());
  addTearDown(session.dispose);
  if (signedIn) await session.signIn('officer', 'test');
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppSettings(prefs)),
        ChangeNotifierProvider.value(value: session),
      ],
      child: MaterialApp(theme: buildTheme(), home: screen),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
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
  @override
  Future<void> signIn(String identifier, String password) async {}

  @override
  Future<MemberAccess> myAccess() async => const MemberAccess(kind: 'officer');

  @override
  Future<List<AppNotification>> notifications() async => [];

  @override
  Future<List<Tournament>> tournaments({
    required bool completed,
    DateTime? from,
    DateTime? to,
  }) async => [await tournament('event')];

  @override
  Future<List<Tournament>> adminTournaments({
    required bool completed,
    DateTime? from,
    DateTime? to,
  }) async => [];

  @override
  Future<Tournament> tournament(String id) async => Tournament.fromJson({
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
  });

  @override
  Future<List<EntryRow>> tournamentEntries(String tournamentId) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
