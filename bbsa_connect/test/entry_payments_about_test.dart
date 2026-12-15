import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bbsa_connect/core/l10n.dart';
import 'package:bbsa_connect/core/theme.dart';
import 'package:bbsa_connect/data/clubs_api.dart';
import 'package:bbsa_connect/data/models.dart';
import 'package:bbsa_connect/data/repository.dart';
import 'package:bbsa_connect/screens/about_editor.dart';
import 'package:bbsa_connect/screens/admin.dart';
import 'package:bbsa_connect/screens/entry_payment.dart';
import 'package:bbsa_connect/screens/events.dart';
import 'package:bbsa_connect/screens/info.dart';
import 'package:bbsa_connect/screens/public_registration.dart';
import 'package:bbsa_connect/state/session.dart';
import 'package:bbsa_connect/widgets/common.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _saved = SavedEntry(
  'entry',
  '0123456789abcdef0123456789abcdef',
  'event',
  'Bintulu Open',
  'Team A',
  '2026-12-10',
);

Future<void> _open(
  WidgetTester tester,
  _Repo repo,
  Widget screen, {
  Size size = const Size(343, 740),
  Brightness brightness = Brightness.light,
  String lang = 'ms',
  int? savedCount,
  bool officer = false,
  String? route,
  Widget? destination,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({
    'lang': lang,
    'my_entries': jsonEncode([
      if (savedCount == null) _saved.toJson() else
        for (var i = 0; i < savedCount; i++)
          {..._saved.toJson(), 'entry_id': '$i', 'team_name': 'Team $i'},
    ]),
  });
  final prefs = await SharedPreferences.getInstance();
  final session = Session(repo);
  if (officer) await session.signIn('officer', 'password');
  final theme = buildTheme(brightness: brightness);
  Widget scale(BuildContext context, Widget? child) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: const TextScaler.linear(1.3)),
    child: child!,
  );
  final router = route == null
      ? null
      : GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, _) => screen),
            GoRoute(path: route, builder: (_, _) => destination!),
          ],
        );
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppSettings(prefs)),
        ChangeNotifierProvider(create: (_) => session),
      ],
      child: router == null
          ? MaterialApp(theme: theme, builder: scale, home: screen)
          : MaterialApp.router(
              theme: theme,
              builder: scale,
              routerConfig: router,
            ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(
  WidgetTester tester,
  Finder finder, {
  double delta = 100,
}) async {
  await tester.pumpAndSettle();
  if (finder.evaluate().isEmpty) {
    final scroll = find
        .byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        )
        .first;
    await tester.scrollUntilVisible(finder, delta, scrollable: scroll);
  }
  await Scrollable.ensureVisible(tester.element(finder), alignment: .5);
  await tester.pumpAndSettle();
}

Future<void> _fillRegistration(WidgetTester tester) async {
  for (final (finder, value) in [
    (find.widgetWithText(TextField, 'Nama Pasukan'), 'New Team'),
    (find.widgetWithText(TextField, 'Telefon untuk dihubungi'), '0123456789'),
    for (final index in [0, 1]) ...[
      (
        find
            .descendant(
              of: find.byKey(ValueKey('player-$index')),
              matching: find.byType(EditableText),
            )
            .first,
        'Player $index',
      ),
      (
        find
            .descendant(
              of: find.byKey(ValueKey('player-$index')),
              matching: find.byType(EditableText),
            )
            .last,
        '90010113567${index + 1}',
      ),
    ],
  ]) {
    await _scrollTo(tester, finder);
    await tester.enterText(finder, value);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }
}

void main() {
  for (final lang in ['ms', 'en']) {
    for (final brightness in Brightness.values) {
      for (final public in [true, false]) {
        testWidgets('190 teams search public=$public $lang $brightness', (tester) async {
          final repo = _SearchRepo();
          final ms = lang == 'ms';
          await _open(tester, repo, public
              ? const EventDetailScreen(id: 'event')
              : const TournamentEntriesScreen(id: 'event'),
              size: const Size(320, 800), savedCount: 0, officer: !public,
              lang: lang, brightness: brightness);
          final field = find.byType(EditableText);
          await _scrollTo(tester, field);
          final none = find.text(ms ? 'Tiada pasukan sepadan' : 'No matching teams');
          Future<void> search(String text) async {
            await tester.enterText(field, text);
            await tester.pumpAndSettle();
            expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
          }
          for (final term in ['AZURE', 'lumi', '  luMi   azure  ',
            if (!public) ...['0123456789', '6012-3456789', '+60 12 345 6789', 'abCD9876']]) {
            await search(term);
            expect(find.text('Azure'), findsOneWidget);
            expect(find.text('12.'), findsOneWidget);
            expect(find.text(ms ? '1 pasukan' : '1 team'), findsOneWidget);
          }
          if (!public) {
            final paid = find.widgetWithText(ChoiceChip, ms ? 'Sudah bayar' : 'Paid');
            await _scrollTo(tester, paid);
            await tester.tap(paid);
            await tester.pumpAndSettle();
            expect(none, findsOneWidget);
            await search('Orbit');
            expect(find.text('5.'), findsOneWidget);
          }
          await search(public ? '0123456789' : 'hidden');
          expect(none, findsOneWidget);
          await tester.tap(find.byTooltip(ms ? 'Kosongkan carian' : 'Clear search'));
          await tester.pumpAndSettle();
          expect(none, findsNothing);
          expect(tester.widget<EditableText>(field).controller.text, isEmpty);
          expect(repo.loads, 1);
          expect(repo.paymentReads, public ? 0 : 1);
        });
      }
    }
  }

  testWidgets('host keeps the 190-team search through pull to refresh', (tester) async {
    final repo = _SearchRepo();
    await _open(tester, repo, const TournamentEntriesScreen(id: 'event', host: true));
    final field = find.byType(EditableText);
    const query = '012 - 345 6789 abcd';
    await tester.enterText(field, query);
    await tester.pumpAndSettle();
    expect(find.text('12.'), findsOneWidget);
    expect(repo.loads, 1);
    await tester.drag(find.byType(ListView), const Offset(0, 450));
    await tester.pumpAndSettle();
    expect(repo.loads, 2);
    expect(repo.paymentReads, 0);
    expect(tester.widget<EditableText>(field).controller.text, query);
    expect(find.text('12.'), findsOneWidget);
    expect(find.text('Orbit 1'), findsNothing);
  });

  testWidgets('ten public teams need no search field', (tester) async {
    await _open(tester, _SearchRepo(10), const EventDetailScreen(id: 'event'));
    await _scrollTo(tester, find.text('Orbit 1'));
    expect(find.byType(EditableText), findsNothing);
  });

  test(
    'saved registrations retain the first pay code after twenty more',
    () async {
      SharedPreferences.setMockInitialValues({});
      await _saved.save();
      for (var i = 0; i < 20; i++) {
        await SavedEntry(
          'id$i',
          'code$i',
          'event',
          'Event',
          'Team $i',
          '2026-12-10',
        ).save();
      }
      final rows = await SavedEntry.forTournament('event');
      expect(rows.last.code, _saved.code);
      expect(rows, hasLength(21));
    },
  );

  for (final lang in ['ms', 'en']) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'Four presidents fit at 320 with large text $lang $brightness',
        (tester) async {
          final repo = _Repo()
            ..malayAbout = 'Tentang persatuan kami.\n\nAktiviti kami.';
          for (final i in [3, 1, 4, 2]) {
            repo.people.add({
              'id': '$i',
              'sort': i ~/ 3,
              'name': 'Presiden Ujian Cawangan Nombor $i',
              'club_name': 'Kelab Ujian Sukan Cawangan Bahagian Utara $i',
            });
          }
          await _open(
            tester,
            repo,
            const CommitteeScreen(),
            lang: lang,
            brightness: brightness,
            size: const Size(320, 700),
          );
          double y(String text) => tester.getTopLeft(find.text(text)).dy;
          final heading = lang == 'ms'
              ? 'Presiden Kelab Gabungan'
              : 'Affiliated Club Presidents';
          final items = [
            lang == 'ms' ? 'Presiden' : 'President',
            'Tentang persatuan kami.',
            'Aktiviti kami.',
            heading,
            for (var i = 1; i <= 4; i++) ...[
              'Presiden Ujian Cawangan Nombor $i',
              'Kelab Ujian Sukan Cawangan Bahagian Utara $i',
            ],
          ];
          for (var i = 1; i < items.length; i++) {
            expect(y(items[i]), greaterThan(y(items[i - 1])));
          }
          expect(
            find.text(lang == 'ms' ? 'Pengerusi' : 'Chairperson'),
            findsNWidgets(4),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  for (final fails in [false, true]) {
    testWidgets('About hides missing presidents, failure=$fails', (
      tester,
    ) async {
      final repo = _Repo()..failPeople = fails;
      await _open(tester, repo, const CommitteeScreen());
      expect(find.text('Presiden Kelab Gabungan'), findsNothing);
      expect(find.text('Tentang persatuan kami.'), findsOneWidget);
      repo.failPeople = false;
      repo.people.add({
        'name': 'Presiden Ujian',
        'club_name': 'Kelab Ujian',
        'sort': 0,
      });
      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(find.text('Presiden Ujian'), findsOneWidget);
      expect(repo.aboutLoads, 2);
    });
  }
  testWidgets('Officer manages presidents without losing the About draft', (
    tester,
  ) async {
    final repo = _Repo();
    repo.people.add({
      'id': 'one',
      'name': 'Presiden Ujian Satu',
      'club_name': 'Kelab Ujian Satu',
      'sort': 8,
    });
    await _open(
      tester,
      repo,
      const CommitteeScreen(),
      officer: true,
      route: '/admin/tentang',
      destination: const AboutEditorScreen(),
      size: const Size(390, 850),
    );
    Future<void> tap(Finder f) async {
      await _scrollTo(tester, f);
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('Urus Tentang Kami'));
    await tester.enterText(find.byType(TextFormField).first, 'Draf Ujian');
    await tap(find.text('Presiden Kelab Gabungan'));
    await tap(find.text('Tambah'));
    await tap(find.text('Simpan'));
    expect(find.text('Nama mesti 2 hingga 120 aksara.'), findsOneWidget);
    await tester.enterText(
      find.byType(TextFormField).first,
      'Presiden Ujian Dua',
    );
    await tester.enterText(find.byType(TextFormField).last, 'Kelab Ujian Dua');
    await tap(find.text('Simpan'));
    expect(repo.people.last['sort'], 9);
    await tap(find.byTooltip('Naik').last);
    expect(repo.people.first['name'], 'Presiden Ujian Dua');
    await tap(find.byTooltip('Sunting').first);
    await tester.enterText(
      find.byType(TextFormField).first,
      'Presiden Ujian Tiga',
    );
    await tap(find.text('Simpan'));
    await tap(find.byTooltip('Padam').last);
    expect(repo.people, hasLength(2));
    await tap(find.widgetWithText(TextButton, 'Padam'));
    expect(repo.people.single['name'], 'Presiden Ujian Tiga');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(find.text('Simpan'));
    expect(repo.savedAbout?['leader_name'], 'Draf Ujian');
    expect(find.text('Presiden Ujian Tiga'), findsOneWidget);
  });

  testWidgets('album grid prefers thumbnails and supports legacy photos', (
    tester,
  ) async {
    await _open(
      tester,
      _Repo(),
      const AlbumScreen(id: 'album', title: 'Album'),
    );
    final images = tester.widgetList<BbsaImage>(find.byType(BbsaImage));
    expect(images.map((image) => image.src), [
      'asset:logo_small',
      'asset:logo',
    ]);
  });
  test(
    'receipt retry attaches the same upload without uploading again',
    () async {
      final repo = _Repo()..failAttach = true;
      final retry = EntryReceiptRetry();
      await expectLater(
        submitEntryReceipt(repo, _saved, Uint8List(12), 'pdf', retry: retry),
        throwsA(isA<AppException>()),
      );
      final path = repo.uploadPath;
      expect(await retry.attach(repo, _saved), isTrue);
      expect(repo.attachedPath, path);
      expect(repo.operations, [
        'application/pdf',
        'attach_entry_receipt',
        'attach_entry_receipt',
      ]);
      expect(await retry.attach(repo, _saved), isFalse);
    },
  );

  test('missing receipt clears retry so another file can be picked', () async {
    final repo = _Repo()..missingReceipt = true;
    final retry = EntryReceiptRetry();
    await expectLater(submitEntryReceipt(repo, _saved, Uint8List(12), 'pdf', retry: retry),
        throwsA(isA<AppException>()));
    expect(await retry.attach(repo, _saved), isFalse);
  });

  testWidgets('190 saved teams load only nearby payment details', (tester) async {
    final repo = _Repo();
    await _open(tester, repo, const EventDetailScreen(id: 'event'), savedCount: 190);
    expect((await SavedEntry.forTournament('event')), hasLength(190));
    await _scrollTo(tester, find.text('Team 0'));
    expect(repo.detailLoads, inInclusiveRange(1, 20));
    expect(find.text('Team 189'), findsNothing);
  });

  testWidgets('officer sees matching reference on card and sheet', (tester) async {
    final repo = _Repo()..firstId = 'abcd4321-0000';
    await _open(tester, repo, const TournamentEntriesScreen(id: 'event'), officer: true);
    final ref = find.text('Rujukan: ABCD4321');
    await _scrollTo(tester, ref);
    expect(ref, findsOneWidget);
    await tester.tap(find.text('Team 1'));
    await tester.pumpAndSettle();
    expect(ref, findsNWidgets(2));
  });

  testWidgets('busy officer entry cannot reopen until its refresh completes', (
    tester,
  ) async {
    final repo = _Repo()
      ..markGate = Completer<void>()
      ..refreshGate = Completer<void>();
    await _open(
      tester,
      repo,
      const TournamentEntriesScreen(id: 'event'),
      officer: true,
    );
    final status = find.text('Sudah bayar · QR');
    await _scrollTo(tester, status);
    final row = find.ancestor(of: status, matching: find.byType(ListTile));
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tandakan sudah bayar (Tunai)'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Sahkan').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<ListTile>(row).onTap, isNull);
    expect(
      find.descendant(
        of: row,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    repo.markGate!.complete();
    await tester.pump();
    expect(tester.widget<ListTile>(row).onTap, isNull);
    repo.refreshGate!.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(row).onTap, isNotNull);
  });
  testWidgets('cancelled registration hides payment actions', (tester) async {
    final repo = _Repo()..payment = {'cancelled': true};
    await _open(
      tester,
      repo,
      const EntryPaymentScreen(tournamentId: 'event', entryId: 'entry'),
    );
    expect(find.text('Pendaftaran ini telah dibatalkan.'), findsOneWidget);
    expect(find.text('Muat Naik Resit'), findsNothing);
    expect(find.text('Tukar ke Tunai'), findsNothing);
    expect(find.text('DuitNow QR'), findsNothing);
  });

  testWidgets('missing payment removes the saved registration', (tester) async {
    final repo = _Repo()..detailsMissing = true;
    await _open(
      tester,
      repo,
      const EntryPaymentScreen(tournamentId: 'event', entryId: 'entry'),
    );
    expect(await SavedEntry.forTournament('event'), isEmpty);
  });

  testWidgets('stale zero contribution preserves registration input', (
    tester,
  ) async {
    final repo = _Repo()..requiresMethod = true;
    await _open(
      tester,
      repo,
      const Scaffold(
        body: RegistrationForm(id: 'event', category: 'beregu', entryFee: 0),
      ),
    );
    await _fillRegistration(tester);
    final submit = find.byType(RedButton);
    await _scrollTo(tester, submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Sila pilih cara bayar.'), findsOneWidget);
    expect(find.text('Tunai kepada BBSA'), findsOneWidget);
    await _scrollTo(
      tester,
      find.widgetWithText(TextField, 'Nama Pasukan'),
      delta: -100,
    );
    expect(find.text('New Team'), findsOneWidget);
  });

  testWidgets('a paid entry with unknown amount is excluded from the total', (
    tester,
  ) async {
    final repo = _Repo()..paidAmount = null;
    await _open(
      tester,
      repo,
      const TournamentEntriesScreen(id: 'event'),
      officer: true,
    );
    expect(
      find.text('5 pasukan · 1 sudah bayar · RM0.00 dikutip'),
      findsOneWidget,
    );
    expect(find.text('1 resit menunggu'), findsOneWidget);
    final paid = find.text('Sudah bayar · QR');
    await _scrollTo(tester, paid);
    expect(
      find.descendant(
        of: find.ancestor(of: paid, matching: find.byType(Chip)),
        matching: find.text('—'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('no contribution uses the localized payment error', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'lang': 'ms'});
    final prefs = await SharedPreferences.getInstance();
    late String message;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return ChangeNotifierProvider<AppSettings>(
              create: (_) => AppSettings(prefs),
              child: Builder(
                builder: (context) {
                  message = paymentError(
                    context,
                    const AppException('no_contribution'),
                  );
                  return const SizedBox();
                },
              ),
            );
          },
        ),
      ),
    );
    expect(message, 'Kejohanan ini tiada sumbangan.');
  });
  testWidgets('contribution requires a choice and QR saves the registration', (
    tester,
  ) async {
    final repo = _Repo();
    await _open(
      tester,
      repo,
      const Scaffold(
        body: RegistrationForm(
          id: 'event',
          category: 'beregu',
          entryFee: 20,
          tournamentTitle: 'Bintulu Open',
        ),
      ),
      route: '/events/event/bayar/new',
      destination: const Scaffold(body: Text('Payment destination')),
    );
    await _fillRegistration(tester);
    final submit = find.byType(RedButton);
    await _scrollTo(tester, submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Sila pilih cara bayar.'), findsOneWidget);
    expect(repo.registrationCalls, 0);
    expect(find.text('Tunai kepada BBSA'), findsOneWidget);
    final qr = find.text('QR DuitNow / Pindahan Bank');
    await tester.ensureVisible(qr);
    await tester.tap(qr);
    await _scrollTo(tester, submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(repo.method, 'qr');
    expect(find.text('Payment destination'), findsOneWidget);
    expect((await SavedEntry.forTournament('event')).first.team, 'New Team');
  });

  for (final fee in <double?>[null, 0]) {
    testWidgets('contribution $fee requires no payment method', (tester) async {
      final repo = _Repo();
      await _open(
        tester,
        repo,
        Scaffold(
          body: RegistrationForm(
            id: 'event',
            category: 'beregu',
            entryFee: fee,
          ),
        ),
      );
      await _fillRegistration(tester);
      final submit = find.byType(RedButton);
      await _scrollTo(tester, submit);
      expect(find.byType(RadioListTile<String>), findsNothing);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(repo.registrationCalls, 1);
      expect(repo.method, isNull);
    });
  }

  test('receipt validates size and uploads before attaching', () async {
    final repo = _Repo();
    await expectLater(
      submitEntryReceipt(
        repo,
        _saved,
        Uint8List(maxEntryReceiptSize + 1),
        'pdf',
      ),
      throwsA(
        isA<AppException>().having(
          (error) => error.code,
          'code',
          'file_too_large',
        ),
      ),
    );
    expect(repo.operations, isEmpty);
    await submitEntryReceipt(repo, _saved, Uint8List(12), 'pdf');
    expect(
      repo.uploadPath,
      matches(
        RegExp(r'^entry/0123456789abcdef0123456789abcdef-resit_\d+\.pdf$'),
      ),
    );
    expect(repo.operations, ['application/pdf', 'attach_entry_receipt']);
    expect(repo.attachedPath, repo.uploadPath);
  });

  for (final brightness in Brightness.values) {
    for (final size in [const Size(343, 740), const Size(360, 690)]) {
      for (final (method, paid, bank, expected) in [
        ('qr', false, true, '12345678'),
        (
          'qr',
          false,
          false,
          'Maklumat bayaran belum ditetapkan. Sila pilih Tunai atau hubungi BBSA.',
        ),
        (
          'cash',
          false,
          false,
          'Bayar RM20.00 secara tunai kepada pegawai BBSA (sebelum atau pada hari kejohanan). Sebut nama pasukan dan rujukan ABC123.',
        ),
        ('cash', true, false, 'Sudah dibayar'),
      ]) {
        testWidgets(
          'payment $method paid=$paid bank=$bank fits $size $brightness',
          (tester) async {
            final repo = _Repo()
              ..payment = {
                'method': method,
                'paid': paid,
                'amount': 20,
                'reference': 'ABC123',
                if (bank)
                  'bank': {
                    'bank_name': 'Bank',
                    'account_no': '12345678',
                    'account_name': 'BBSA',
                  },
              };
            await _open(
              tester,
              repo,
              const EntryPaymentScreen(tournamentId: 'event', entryId: 'entry'),
              size: size,
              brightness: brightness,
            );
            expect(find.text('Rujukan: ABC123'), findsOneWidget);
            expect(find.text(expected), findsOneWidget);
            expect(tester.takeException(), isNull);
          },
        );
      }

      testWidgets(
        'officer list, payment sheet and action fit $size $brightness',
        (tester) async {
          final repo = _Repo();
          await _open(
            tester,
            repo,
            const TournamentEntriesScreen(id: 'event'),
            size: size,
            brightness: brightness,
            officer: true,
          );
          expect(
            find.text('5 pasukan · 1 sudah bayar · RM20.00 dikutip'),
            findsOneWidget,
          );
          expect(find.text('1 resit menunggu'), findsOneWidget);
          for (final status in [
            'Belum pilih',
            'Tunai · Belum bayar',
            'QR · Belum bayar',
            'QR · Resit dihantar',
            'Sudah bayar · QR',
          ]) {
            final finder = find.text(status);
            await _scrollTo(tester, finder);
            expect(finder, findsOneWidget);
          }
          await tester.tap(find.widgetWithText(ListTile, 'Sudah bayar · QR'));
          await tester.pumpAndSettle();
          expect(find.text('Batal tanda bayar'), findsOneWidget);
          await tester.tap(find.text('Tandakan sudah bayar (Tunai)'));
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(TextButton, 'Sahkan').last);
          await tester.pumpAndSettle();
          expect(repo.marked, ('5', true, 'cash'));
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('About and editor fit $size $brightness', (tester) async {
        final repo = _Repo();
        await _open(
          tester,
          repo,
          const CommitteeScreen(),
          size: size,
          brightness: brightness,
        );
        expect(find.text('Ali'), findsOneWidget);
        expect(find.text('Presiden'), findsOneWidget);
        expect(find.text('Tentang persatuan kami.'), findsOneWidget);
        expect(find.text('Barisan Pegawai'), findsNothing);
        expect(find.text('Committee officer'), findsNothing);
        expect(repo.committeeCalls, 0);
        expect(find.byTooltip('Urus Tentang Kami'), findsNothing);
        expect(tester.takeException(), isNull);
        await _open(
          tester,
          repo,
          const AboutEditorScreen(),
          size: size,
          brightness: brightness,
        );
        final field = find.widgetWithText(TextFormField, 'Nama pemimpin');
        await _scrollTo(tester, field);
        await tester.enterText(field, 'New leader');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        final save = find.byType(RedButton);
        await _scrollTo(tester, save);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(repo.savedAbout?['leader_name'], 'New leader');
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('About editor refuses over-length text', (tester) async {
    final repo = _Repo();
    await _open(tester, repo, const AboutEditorScreen());
    final field = find.widgetWithText(TextFormField, 'Nama pemimpin');
    await tester.enterText(field, 'a' * 121);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    final save = find.byType(RedButton);
    await _scrollTo(tester, save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repo.savedAbout, isNull);
    expect(find.text('Teks terlalu panjang.'), findsWidgets);
  });

  testWidgets('About uses the English text when available', (tester) async {
    final repo = _Repo()..englishAbout = 'About our association.';
    await _open(tester, repo, const CommitteeScreen(), lang: 'en');
    expect(find.text('About our association.'), findsOneWidget);
    expect(find.text('Officers'), findsNothing);
    expect(find.text('Committee officer'), findsNothing);
    expect(repo.committeeCalls, 0);
  });

  testWidgets('host entries omit all payment data', (tester) async {
    final repo = _Repo();
    await _open(
      tester,
      repo,
      const TournamentEntriesScreen(id: 'event', host: true),
    );
    expect(repo.paymentReads, 0);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('Tunai · Belum bayar'), findsNothing);
  });

  testWidgets(
    'About falls back to Malay text in English and shows the officer edit action',
    (tester) async {
      await _open(
        tester,
        _Repo(),
        const CommitteeScreen(),
        lang: 'en',
        officer: true,
      );
      expect(find.text('President'), findsOneWidget);
      expect(find.text('Tentang persatuan kami.'), findsOneWidget);
      expect(find.byTooltip('Manage About Us'), findsOneWidget);
    },
  );

  testWidgets(
    'entries notification routes officers to the officer entries page',
    (tester) async {
      await _open(
        tester,
        _Repo(),
        const NotificationsScreen(),
        officer: true,
        route: '/admin/kejohanan/event/penyertaan',
        destination: const Scaffold(body: Text('Entries destination')),
      );
      await tester.tap(find.text('New receipt'));
      await tester.pumpAndSettle();
      expect(find.text('Entries destination'), findsOneWidget);
    },
  );
}

class _SearchRepo extends _Repo {
  _SearchRepo([this.count = 190]);
  final int count;
  int loads = 0;

  @override
  Future<List<EntryRow>> tournamentEntries(String id) async {
    loads++;
    return [
      for (var i = 1; i <= count; i++)
        EntryRow.fromJson({
          'entry_id': i == 12 ? 'abcd9876-hidden' : '$i',
          'team_name': i == 12 ? 'Azure' : 'Orbit $i',
          'contact_phone': i == 12 ? '+60 12-345 6789' : null,
          'status': 'confirmed',
          'players': [
            {'full_name': i == 12 ? 'Lumi' : 'Nova', 'id_type': 'passport'},
          ],
        }),
    ];
  }

  @override
  Future<List<PublicEntry>> publicEntries(String id) async => [
    for (final team in await tournamentEntries(id))
      PublicEntry.fromJson({
        'team_name': team.teamName,
        'players': [for (final player in team.players) player.name],
      }),
  ];
}

class _Repo implements Repository {
  int registrationCalls = 0, paymentReads = 0;
  int committeeCalls = 0;
  bool detailsMissing = false, requiresMethod = false;
  num? paidAmount = 20;
  bool missingReceipt = false;
  int detailLoads = 0;
  String firstId = '1';
  @override
  Future<List<PublicEntry>> publicEntries(String id) async => [];
  bool failAttach = false;
  Completer<void>? markGate, refreshGate;
  String malayAbout = 'Tentang persatuan kami.';
  String? method, uploadPath, attachedPath, englishAbout;
  (String, bool, String?)? marked;
  Map<String, dynamic>? savedAbout;
  Map<String, dynamic> payment = {};
  final operations = <String>[];

  @override
  Future<void> signIn(String identifier, String password) async {}
  @override
  Future<MemberAccess?> myAccess() async => const MemberAccess(
    kind: 'officer',
    perms: {'association.manage', 'tournaments.manage'},
  );

  @override
  Future<EntryResponse> registerEntry(
    String id,
    String name,
    String phone,
    List<EntryPlayer> players, {
    String? payMethod,
  }) async {
    registrationCalls++;
    method = payMethod;
    if (requiresMethod && payMethod == null) {
      return const EntryResponse(code: 'pay_method_required');
    }
    return payMethod == null
        ? const EntryResponse(code: 'duplicate_team')
        : const EntryResponse(
            entryId: 'new',
            payment: {'pay_code': 'new-code'},
          );
  }

  @override
  Future<Map<String, dynamic>> entryPayment(
    String call,
    String id,
    String code, [
    Map<String, dynamic> fields = const {},
  ]) async {
    if (call == 'entry_payment_details') detailLoads++;
    if (call == 'attach_entry_receipt' && missingReceipt) throw const AppException('no_file');
    if (call == 'entry_payment_details' && detailsMissing) {
      throw const AppException('not_found');
    }
    if (call == 'attach_entry_receipt') {
      operations.add(call);
      attachedPath = fields['p_path'] as String;
      if (failAttach) {
        failAttach = false;
        throw const AppException('error_network');
      }
    }
    return payment;
  }

  @override
  Future<void> uploadEntryReceipt(
    String path,
    Uint8List bytes,
    String type,
  ) async {
    operations.add(type);
    uploadPath = path;
  }

  @override
  Future<Tournament> tournament(String id) async => Tournament.fromJson({
    'id': id,
    'title': 'Bintulu Open',
    'starts_on': '2099-01-01',
    'ends_on': '2099-01-02',
    'venue': 'Bintulu',
    'venue_short': 'Bintulu',
    'format': 'beregu',
    'team_size': 2,
    'gender': 'any',
    'active_member_only': false,
    'results_published': false,
    'entry_fee': 20,
  });

  @override
  Future<List<EntryRow>> tournamentEntries(String id) async => [
    for (var i = 1; i <= 5; i++)
      EntryRow.fromJson({
        'entry_id': i == 1 ? firstId : '$i',
        'team_name': 'Team $i',
        'status': 'confirmed',
        'players': [],
      }),
  ];

  @override
  Future<List<Map<String, dynamic>>> entryPayments(String id) async {
    paymentReads++;
    if (paymentReads > 1) await refreshGate?.future;
    return [
      {'entry_id': '2', 'method': 'cash', 'amount': 20},
      {'entry_id': '3', 'method': 'qr', 'amount': 20},
      {
        'entry_id': '4',
        'method': 'qr',
        'amount': 20,
        'receipt_path': 'entry/resit.pdf',
      },
      {
        'entry_id': '5',
        'method': 'qr',
        'amount': paidAmount,
        'paid_at': '2026-12-10',
      },
    ];
  }

  @override
  Future<void> markEntryPaid(String id, bool paid, String? method) async {
    marked = (id, paid, method);
    await markGate?.future;
  }

  @override
  Future<List<Map<String, dynamic>>> clubPresidents() async {
    if (failPeople) throw const AppException('error_generic');
    people.sort((a, b) {
      final order = (a['sort'] as int).compareTo(b['sort'] as int);
      return order != 0
          ? order
          : (a['name'] as String).compareTo(b['name'] as String);
    });
    return [
      for (final row in people) {...row},
    ];
  }

  final people = <Map<String, dynamic>>[];
  bool failPeople = false;
  int aboutLoads = 0;
  @override
  Future<void> saveClubPresident(
    String? id,
    Map<String, dynamic> fields,
    Uint8List? photo,
    String? oldPhoto,
  ) async {
    if (id == null) {
      people.add({'id': 'new', ...fields});
    } else {
      people.singleWhere((r) => r['id'] == id).addAll(fields);
    }
  }

  @override
  Future<void> orderClubPresidents(List<String> ids) async {
    for (final row in people) {
      row['sort'] = ids.indexOf(row['id'] as String);
    }
  }

  @override
  Future<void> deleteClubPresident(String id, String? oldPhoto) async {
    people.removeWhere((r) => r['id'] == id);
  }

  @override
  Future<Map<String, dynamic>> aboutPage() async => {
    'load': ++aboutLoads,
    'leader_name': 'Ali',
    'leader_title_ms': 'Presiden',
    'leader_title_en': 'President',
    'body_ms': malayAbout,
    'body_en': englishAbout,
  };

  @override
  Future<List<CommitteeMember>> committee() async {
    committeeCalls++;
    return const [CommitteeMember(name: 'Committee officer', role: 'pengerusi')];
  }

  @override
  Future<List<Photo>> photos(String id) async => const [
    Photo(
      path: 'album/new.jpg',
      url: 'asset:logo',
      thumbUrl: 'asset:logo_small',
    ),
    Photo(path: 'album/old.jpg', url: 'asset:logo'),
  ];

  @override
  Future<void> saveAbout(
    Map<String, dynamic> fields,
    Uint8List? photo,
    String? oldPhoto,
  ) async {
    savedAbout = fields;
  }

  @override
  Future<List<AppNotification>> notifications() async => [
    AppNotification(
      id: 'notice',
      title: 'New receipt',
      body: 'Team · Event',
      linkType: 'entries',
      linkId: 'event',
      createdAt: DateTime(2026),
      read: true,
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
