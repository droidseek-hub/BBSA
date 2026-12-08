import 'package:bbsa_connect/core/contact_channels.dart';
import 'package:bbsa_connect/core/l10n.dart';
import 'package:bbsa_connect/core/theme.dart';
import 'package:bbsa_connect/data/models.dart';
import 'package:bbsa_connect/data/repository.dart';
import 'package:bbsa_connect/screens/admin.dart';
import 'package:bbsa_connect/screens/contact_editor.dart';
import 'package:bbsa_connect/screens/info.dart';
import 'package:bbsa_connect/state/session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _pageName = 'Bintulu Boules Sport Association';
const _link = 'https://www.facebook.com/bbsa?ref=app';
const _search =
    'https://www.facebook.com/search/top?q=Bintulu%20Boules%20Sport%20Association';
const _facebook = ContactChannel(
  id: 'fb',
  kind: 'facebook',
  label: 'Facebook rasmi',
  value: _pageName,
);
const _website = ContactChannel(
  id: 'web',
  kind: 'website',
  label: 'Laman rasmi',
  value: 'https://bbsa.example',
  sort: 1,
);

const _validation = [
  ('phone', '+60 12-345 6789', '01234567', 'contact_invalid_phone'),
  ('whatsapp', '012-3456789', '0123456789 ext 1', 'contact_invalid_phone'),
  ('email', 'bbsa.office@example.com', 'bbsa@example', 'contact_invalid_email'),
  (
    'facebook',
    _link,
    'http://www.facebook.com/bbsa',
    'contact_invalid_facebook',
  ),
  ('address', 'BBSA, Bintulu 97000', '   ', 'required'),
  (
    'website',
    'https://bbsa.example/info',
    'https://',
    'contact_invalid_website',
  ),
];

void main() {
  for (final (kind, valid, invalid, error) in _validation) {
    test('$kind validation', () {
      expect(contactValueError(kind, valid), isNull);
      expect(contactValueError(kind, invalid), error);
    });
  }
  test('Facebook accepts a page name', () {
    expect(contactValueError('facebook', _pageName), isNull);
  });

  testWidgets('An open public contact list refreshes after a save', (
    tester,
  ) async {
    final repo = _Contacts();
    final session = await _open(tester, const ContactScreen(), repo: repo);
    expect(find.text(_pageName), findsOneWidget);
    await repo.saveContact(
      const ContactChannel(
        id: 'fb',
        kind: 'facebook',
        label: 'Facebook rasmi',
        value: _link,
      ),
    );
    session.contactsChanged();
    await tester.pumpAndSettle();
    expect(find.text(_pageName), findsNothing);
    expect(find.text(_link), findsOneWidget);
  });

  testWidgets('Public Facebook rows launch the link and page search', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final launches = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      launches.add((call.arguments as Map)['url'] as String);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final repo = _Contacts()
      ..rows.add(
        const ContactChannel(
          id: 'link',
          kind: 'facebook',
          label: 'Facebook',
          value: _link,
          sort: 2,
        ),
      );
    await _open(tester, const ContactScreen(), repo: repo);
    expect(find.byIcon(Icons.facebook), findsNWidgets(2));
    expect(find.byIcon(Icons.public), findsOneWidget);
    await tester.tap(find.text(_link));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_pageName));
    await tester.pumpAndSettle();
    expect(launches, [_link, _search]);
  });

  for (final size in [const Size(343, 740), const Size(360, 690)]) {
    testWidgets('Editor list and form fit ${size.width} × ${size.height}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.view.padding = const FakeViewPadding(top: 24);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetPadding);
      final repo = _Contacts();
      await _open(tester, const ContactEditorScreen(), repo: repo);
      expect(find.text('Urus Hubungi Kami'), findsOneWidget);
      expect(find.text('Facebook rasmi'), findsOneWidget);
      expect(find.text(_pageName), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Tambah'));
      await tester.pumpAndSettle();
      expect(find.text('Jenis'), findsOneWidget);
      expect(find.text('Label'), findsOneWidget);
      expect(find.text('Nilai'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, 'Pejabat BBSA');
      await tester.enterText(find.byType(TextFormField).last, '01234');
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(
        find.text('Masukkan nombor dengan sekurang-kurangnya 9 digit.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.enterText(
        find.byType(TextFormField).last,
        '+60 12-345 6789',
      );
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(find.text('Pejabat BBSA'), findsOneWidget);
      expect(repo.rows.last.sort, 2);
    });
  }

  testWidgets('Editor reorders, edits and confirms deletion', (tester) async {
    final repo = _Contacts();
    final session = await _open(
      tester,
      const ContactEditorScreen(),
      repo: repo,
    );
    Future<void> choose(Finder row, String action) async {
      await tester.tap(
        find.descendant(
          of: row,
          matching: find.byWidgetPredicate(
            (widget) => widget is PopupMenuButton,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }

    final facebookRow = find.ancestor(
      of: find.text('Facebook rasmi'),
      matching: find.byType(ListTile),
    );
    await choose(facebookRow, 'Alih ke bawah');
    expect(repo.rows.map((row) => row.id), ['web', 'fb']);
    expect(repo.rows.map((row) => row.sort), [0, 1]);
    await choose(facebookRow, 'Sunting');
    await tester.enterText(find.byType(TextFormField).last, _link);
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.text(_link), findsOneWidget);
    await choose(facebookRow, 'Padam');
    expect(find.text('Padam saluran ini?'), findsOneWidget);
    expect(repo.rows, hasLength(2));
    await tester.tap(find.text('Padam'));
    await tester.pumpAndSettle();
    expect(find.text(_link), findsNothing);
    expect(repo.rows.single.id, 'web');
    expect(session.contactsVersion, 3);
  });

  testWidgets('Pentadbiran checks association.manage', (tester) async {
    await _open(tester, const AdminHomeScreen(), repo: _Contacts());
    expect(find.text('Urus Hubungi Kami'), findsNothing);
    await _open(
      tester,
      const AdminHomeScreen(),
      repo: _Contacts(),
      manage: true,
    );
    expect(find.text('Urus Hubungi Kami'), findsOneWidget);
  });

  testWidgets('Contact labels are translated in BM and EN', (tester) async {
    const labels = {
      'contact_manage': ['Urus Hubungi Kami', 'Manage Contact Details'],
      'contact_add': ['Tambah', 'Add'],
      'contact_kind': ['Jenis', 'Type'],
      'contact_label': ['Label', 'Label'],
      'contact_value': ['Nilai', 'Value'],
      'edit': ['Sunting', 'Edit'],
      'delete': ['Padam', 'Delete'],
      'contact_move_up': ['Alih ke atas', 'Move up'],
      'contact_move_down': ['Alih ke bawah', 'Move down'],
      'contact_delete_confirm': [
        'Padam saluran ini?',
        'Delete this contact channel?',
      ],
      'contact_phone': ['Telefon', 'Phone'],
      'contact_whatsapp': ['WhatsApp', 'WhatsApp'],
      'contact_email': ['E-mel', 'Email'],
      'contact_facebook': ['Facebook', 'Facebook'],
      'contact_address': ['Alamat', 'Address'],
      'contact_website': ['Laman Web', 'Website'],
      'contact_invalid_phone': [
        'Masukkan nombor dengan sekurang-kurangnya 9 digit.',
        'Enter a number with at least 9 digits.',
      ],
      'contact_invalid_email': [
        'Masukkan alamat e-mel yang sah.',
        'Enter a valid email address.',
      ],
      'contact_invalid_website': [
        'Masukkan pautan https:// yang sah.',
        'Enter a valid https:// link.',
      ],
      'contact_invalid_facebook': [
        'Masukkan pautan https:// atau nama halaman Facebook.',
        'Enter an https:// link or a Facebook page name.',
      ],
    };
    for (final lang in Lang.values) {
      await _open(
        tester,
        Builder(
          builder: (context) {
            for (final entry in labels.entries) {
              expect(context.t(entry.key), entry.value[lang.index]);
            }
            return const SizedBox();
          },
        ),
        repo: _Contacts(),
        lang: lang,
      );
    }
  });
}

Future<Session> _open(
  WidgetTester tester,
  Widget screen, {
  required _Contacts repo,
  Lang lang = Lang.ms,
  bool manage = false,
}) async {
  SharedPreferences.setMockInitialValues({'lang': lang.name});
  final settings = AppSettings(await SharedPreferences.getInstance());
  final session = Session(repo..manage = manage);
  if (manage) await session.signIn('officer', 'test');
  addTearDown(settings.dispose);
  addTearDown(session.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: session),
      ],
      child: MaterialApp(theme: buildTheme(), home: screen),
    ),
  );
  await tester.pumpAndSettle();
  return session;
}

class _Contacts implements Repository {
  bool manage = false;
  List<ContactChannel> rows = [_facebook, _website];

  @override
  Future<void> signIn(String identifier, String password) async {}

  @override
  Future<MemberAccess> myAccess() async =>
      MemberAccess(kind: 'officer', perms: {if (manage) 'association.manage'});

  @override
  Future<List<ContactChannel>> contacts() async => [...rows];

  @override
  Future<void> saveContact(ContactChannel channel) async {
    final index = rows.indexWhere((row) => row.id == channel.id);
    if (index == -1) {
      rows.add(_withSort(channel, channel.sort));
    } else {
      rows[index] = channel;
    }
  }

  @override
  Future<void> deleteContact(String id) async =>
      rows.removeWhere((row) => row.id == id);

  @override
  Future<void> reorderContacts(List<ContactChannel> channels) async {
    rows = [for (final (index, row) in channels.indexed) _withSort(row, index)];
  }

  ContactChannel _withSort(ContactChannel row, int sort) => ContactChannel(
    id: row.id ?? 'new',
    kind: row.kind,
    label: row.label,
    value: row.value,
    sort: sort,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
