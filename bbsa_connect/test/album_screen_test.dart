import 'package:bbsa_connect/core/l10n.dart';
import 'package:bbsa_connect/data/models.dart';
import 'package:bbsa_connect/data/repository.dart';
import 'package:bbsa_connect/screens/info.dart';
import 'package:bbsa_connect/state/session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> openAlbum(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'lang': 'ms'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AppSettings(prefs)),
          ChangeNotifierProvider(create: (_) => Session(_AlbumRepository())),
        ],
        child: const MaterialApp(
          home: AlbumScreen(id: 'album', title: 'Kejohanan'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder thumbnail(int index) => find.byKey(ValueKey('album-photo-$index'));

  testWidgets('viewer opens at the tapped photo and swipes at normal zoom', (
    tester,
  ) async {
    await openAlbum(tester);
    await tester.tap(thumbnail(1));
    await tester.pumpAndSettle();

    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.text('Gambar kedua'), findsOneWidget);
    expect(find.byTooltip('Muat turun'), findsOneWidget);

    await tester.fling(find.byType(PageView), const Offset(-550, 0), 900);
    await tester.pumpAndSettle();
    expect(find.text('3 / 3'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(thumbnail(1), findsOneWidget);
  });

  testWidgets('long press starts selection and the title tracks its count', (
    tester,
  ) async {
    await openAlbum(tester);
    await tester.longPress(thumbnail(0));
    await tester.pumpAndSettle();
    expect(find.text('1 dipilih'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);

    await tester.tap(thumbnail(1));
    await tester.pumpAndSettle();
    expect(find.text('2 dipilih'), findsOneWidget);

    await tester.tap(find.byTooltip('Pilih semua'));
    await tester.pumpAndSettle();
    expect(find.text('3 dipilih'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsNWidgets(3));

    await tester.tap(thumbnail(0));
    await tester.pumpAndSettle();
    expect(find.text('2 dipilih'), findsOneWidget);
  });

  testWidgets('pinching zooms the current photo without paging', (
    tester,
  ) async {
    await openAlbum(tester);
    await tester.tap(thumbnail(1));
    await tester.pumpAndSettle();

    final viewer = find.byType(InteractiveViewer);
    final center = tester.getCenter(viewer);
    final left = await tester.startGesture(center - const Offset(45, 0));
    final right = await tester.startGesture(center + const Offset(45, 0));
    await left.moveBy(const Offset(-45, 0));
    await right.moveBy(const Offset(45, 0));
    await left.moveBy(const Offset(-45, 0));
    await right.moveBy(const Offset(45, 0));
    await tester.pump();
    await left.up();
    await right.up();
    await tester.pumpAndSettle();

    final transform = tester
        .widget<InteractiveViewer>(viewer)
        .transformationController!;
    expect(transform.value.getMaxScaleOnAxis(), greaterThan(1));
    expect(find.text('2 / 3'), findsOneWidget);
  });
}

class _AlbumRepository implements Repository {
  @override
  Future<List<Photo>> photos(String albumId) async => const [
    Photo(url: '', path: 'one.jpg'),
    Photo(url: '', path: 'two.jpg', caption: 'Gambar kedua'),
    Photo(url: '', path: 'three.jpg'),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
