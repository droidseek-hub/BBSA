import 'package:bbsa_connect/core/l10n.dart';
import 'package:bbsa_connect/core/theme.dart';
import 'package:bbsa_connect/data/clubs_api.dart';
import 'package:bbsa_connect/data/repository.dart';
import 'package:bbsa_connect/screens/auth.dart';
import 'package:bbsa_connect/screens/clubs.dart';
import 'package:bbsa_connect/screens/member.dart';
import 'package:bbsa_connect/screens/public_registration.dart';
import 'package:bbsa_connect/state/session.dart';
import 'package:bbsa_connect/widgets/common.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> open(
    WidgetTester tester,
    Widget screen, {
    _Repository? repo,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 690);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({'lang': 'ms'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AppSettings(prefs)),
          ChangeNotifierProvider(create: (_) => Session(repo ?? _Repository())),
        ],
        child: MaterialApp(theme: buildTheme(), home: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder formScroll() => find
      .byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      )
      .first;

  for (final (name, screen, label) in [
    ('login', const LoginScreen(), 'No. ahli / No. kelab / telefon'),
    (
      'registration',
      const Scaffold(
        body: RegistrationForm(id: 'event', category: 'beregu'),
      ),
      'Pemain 1',
    ),
    ('club card', const CardScreen(), 'BBSA-K001'),
    ('create club', const CreateClubScreen(), 'Nama kelab'),
  ]) {
    testWidgets('$name fits at 360×690', (tester) async {
      await open(tester, screen);
      expect(find.text(label), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'registration toggles other ID fields and validates required fields',
    (tester) async {
      final repo = _Repository();
      await open(
        tester,
        const Scaffold(
          body: RegistrationForm(id: 'event', category: 'beregu'),
        ),
        repo: repo,
      );
      await tester.tap(find.text('Pasport / ID lain').first);
      await tester.pumpAndSettle();
      expect(find.text('Negara'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Tahun lahir'),
        110,
        scrollable: formScroll(),
      );
      expect(find.text('Tahun lahir'), findsOneWidget);
      final submit = find.byType(RedButton);
      await tester.scrollUntilVisible(submit, 180, scrollable: formScroll());
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Sila isi nama pasukan.'), findsOneWidget);

      for (final (hint, value, message) in [
        ('Nama Pasukan', 'Pasukan A', 'Sila isi nombor telefon yang sah.'),
        ('Telefon untuk dihubungi', '0123456789', 'Sila isi nama pemain 1.'),
      ]) {
        tester.state<ScrollableState>(formScroll()).position.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.enterText(find.widgetWithText(TextField, hint), value);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(submit, 180, scrollable: formScroll());
        await tester.pumpAndSettle();
        await tester.ensureVisible(submit);
        await tester.pumpAndSettle();
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(find.text(message), findsWidgets);
      }
      expect(repo.calls, 0);
    },
  );

  testWidgets('an indexed server response highlights the matching player', (
    tester,
  ) async {
    final repo = _Repository();
    await open(
      tester,
      const Scaffold(
        body: RegistrationForm(id: 'event', category: 'beregu'),
      ),
      repo: repo,
    );
    Future<void> enter(Finder field, String text) async {
      await tester.scrollUntilVisible(field, 100, scrollable: formScroll());
      await tester.enterText(field, text);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    Finder field(String hint) => find.widgetWithText(TextField, hint);
    Finder playerField(int index, String hint) => find.descendant(
      of: find.byKey(ValueKey('player-$index')),
      matching: field(hint),
    );
    await enter(field('Nama Pasukan'), 'Pasukan A');
    await enter(field('Telefon untuk dihubungi'), '0123456789');
    for (var i = 0; i < 2; i++) {
      await enter(playerField(i, 'Nama Penuh'), 'Pemain $i');
      await enter(playerField(i, 'No. IC / ID'), '900101-13-567$i');
    }
    final button = find.byType(RedButton);
    await tester.scrollUntilVisible(button, 120, scrollable: formScroll());
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(repo.calls, 1);
    final player = tester.widget<Container>(
      find.byKey(const ValueKey('player-1')),
    );
    expect(
      (player.decoration! as BoxDecoration).border,
      Border.all(color: C.red),
    );
  });

  testWidgets(
    'all registration codes and category rules use contract Malay text',
    (tester) async {
      await open(tester, const Scaffold(body: Text('context')));
      final context = tester.element(find.text('context'));
      const messages = <String, String>{
        'not_found': 'Kejohanan tidak dijumpai.',
        'no_category': 'Kejohanan ini belum dibuka untuk pendaftaran.',
        'closed': 'Pendaftaran ditutup.',
        'team_name_required': 'Sila isi nama pasukan.',
        'phone_required': 'Sila isi nombor telefon yang sah.',
        'team_size': 'Kategori ini memerlukan 3 pemain.',
        'name_required': 'Sila isi nama pemain 2.',
        'bad_id': 'No. IC / ID pemain 2 tidak sah.',
        'country_required': 'Sila pilih negara pemain 2.',
        'use_mykad': 'Pemain 2 warganegara Malaysia: sila guna MyKad.',
        'bad_birth_year': 'Tahun lahir pemain 2 tidak sah.',
        'bad_gender': 'Sila pilih jantina pemain 2.',
        'duplicate_player': 'Pemain 2 sudah didaftarkan dalam kejohanan ini.',
        'full': 'Kejohanan penuh.',
        'veteran_age':
            'Semua pemain mesti berumur 45 tahun ke atas pada tahun kejohanan.',
        'veteran_mix': 'Mesti seorang pemain 45 tahun ke atas dan dua pemain bawah 45 tahun.',
        'mix_gender':
            'Pasukan mesti 2 lelaki + 1 wanita atau 2 wanita + 1 lelaki.',
        'wanita_only': 'Kategori ini untuk pemain wanita sahaja.',
      };
      for (final entry in messages.entries) {
        final rule = [
          'veteran_age',
          'veteran_mix',
          'mix_gender',
          'wanita_only',
        ].contains(entry.key);
        expect(
          entryError(
            context,
            EntryResponse(
              code: rule ? 'category_rule' : entry.key,
              rule: rule ? entry.key : null,
              index: 1,
              teamSize: 3,
            ),
          ),
          entry.value,
        );
      }
    },
  );
}

class _Repository implements Repository {
  int calls = 0;

  @override
  Future<Club?> myClub() async => Club.fromJson({
    'club_no': 'BBSA-K001',
    'name': 'Kelab Bintulu',
    'state': 'ditamatkan',
    'contact1_name': 'Ali',
    'contact1_phone': '0123456789',
    'contact2_name': 'Nur',
    'contact2_phone': '0193456789',
    'terminate_reason': 'Yuran belum bayar',
    'expires_on': '2026-12-31',
  });

  @override
  Future<EntryResponse> registerEntry(
    String id,
    String name,
    String phone,
    List<EntryPlayer> players, {
    String? payMethod,
  }) async {
    calls++;
    return const EntryResponse(code: 'use_mykad', index: 1);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
