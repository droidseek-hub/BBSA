import 'package:bbsa_connect/core/l10n.dart';
import 'package:bbsa_connect/core/theme.dart';
import 'package:bbsa_connect/data/models.dart';
import 'package:bbsa_connect/data/repository.dart';
import 'package:bbsa_connect/screens/admin.dart';
import 'package:bbsa_connect/screens/auth.dart';
import 'package:bbsa_connect/screens/home.dart';
import 'package:bbsa_connect/screens/member.dart';
import 'package:bbsa_connect/state/session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppSettings settings;
  late _RegistrationRepository repo;
  late Session session;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'lang': 'en'});
    settings = AppSettings(await SharedPreferences.getInstance());
    repo = _RegistrationRepository();
    session = Session(repo);
  });

  tearDown(() {
    session.dispose();
    settings.dispose();
  });

  Future<void> openScreen(
    WidgetTester tester, {
    Widget screen = const ApplyScreen(),
    double statusBarHeight = 0,
  }) async {
    // Use a bundled font for these behavior tests so they can run offline.
    final font = await tester.runAsync(
      () => rootBundle.load('fonts/MaterialIcons-Regular.otf'),
    );
    const codec = StandardMessageCodec();
    final manifest = codec.encodeMessage({
      for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold'])
        'Roboto-$weight.ttf': [
          {'asset': 'Roboto-$weight.ttf'},
        ],
    });
    tester.binding.defaultBinaryMessenger.setMockMessageHandler(
      'flutter/assets',
      (message) async =>
          String.fromCharCodes(message!.buffer.asUint8List()) ==
              'AssetManifest.bin'
          ? manifest
          : font,
    );
    await tester.runAsync(() async {
      for (final weight in [
        FontWeight.w400,
        FontWeight.w500,
        FontWeight.w600,
        FontWeight.w700,
      ]) {
        GoogleFonts.roboto(fontWeight: weight);
      }
      await GoogleFonts.pendingFonts();
    });
    await tester.binding.setSurfaceSize(const Size(500, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: session),
        ],
        child: MaterialApp(
          home: screen,
          theme: ThemeData.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: EdgeInsets.only(top: statusBarHeight),
              viewPadding: EdgeInsets.only(top: statusBarHeight),
            ),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('home shows renewal and retries tournament loading', (
    tester,
  ) async {
    repo.expiry = DateTime(2024, 12, 31);
    await session.signIn('BBSA-0001', 'test-password');
    await openScreen(tester, screen: const HomeScreen());

    expect(find.text('Membership Expired'), findsOneWidget);
    expect(find.text('Renew Membership').hitTestable(), findsOneWidget);
    expect(
      find.text('No internet connection. Please try again.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.text('No upcoming tournaments.'), findsOneWidget);
    expect(repo.tournamentLoads, 2);
  });

  testWidgets('profile header clears the status bar', (tester) async {
    await session.signIn('BBSA-0001', 'test-password');
    await openScreen(
      tester,
      screen: const ProfileScreen(),
      statusBarHeight: 44,
    );

    final title = find.text('Member Profile');
    expect(title, findsOneWidget);
    expect(tester.getTopLeft(title).dy, greaterThanOrEqualTo(44));
    final photoAction = find.byTooltip('Change profile photo');
    expect(tester.getSize(photoAction).shortestSide, greaterThanOrEqualTo(48));
  });

  testWidgets('shows the position conflict and current holder in Malay', (
    tester,
  ) async {
    await settings.setLang(Lang.ms);
    await session.signIn('BBSA-0001', 'test-password');
    await openScreen(tester, screen: const NewMemberScreen());
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Test Member');
    await tester.enterText(fields.at(1), '0123456789');
    await tester.enterText(fields.at(2), 'test@example.com');

    final position = find.byType(DropdownButtonFormField<String>);
    expect(find.text('Ahli biasa (tiada jawatan)'), findsOneWidget);
    expect(find.text('Lanjutan'), findsNothing);
    await tester.tap(position);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pengerusi').last);
    await tester.pumpAndSettle();
    final submit = find.text('Cipta Akaun Ahli');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(repo.createdMember?.position, 'pengerusi');
    expect(repo.createdMember?.role, 'member');
    expect(
      find.text('Jawatan ini dipegang oleh BBSA-0005. Tukar di skrin Jawatan.'),
      findsOneWidget,
    );
  });

  testWidgets('shows server errors on the field and copies the reference', (
    tester,
  ) async {
    await openScreen(tester);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Test Applicant');
    await tester.enterText(fields.at(1), '900101-13-5678');
    await tester.enterText(fields.at(2), '+60 11-2233 4455');
    await tester.enterText(fields.at(3), 'used@example.com');

    final submit = find.text('Submit Application');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    final email = tester.widget<TextFormField>(fields.at(3));
    expect(email.forceErrorText, contains('You are already a member'));
    expect(tester.widget<TextFormField>(fields.at(2)).forceErrorText, isNull);

    await tester.enterText(fields.at(3), 'new@example.com');
    await tester.pump();
    expect(tester.widget<TextFormField>(fields.at(3)).forceErrorText, isNull);

    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Application Submitted'), findsOneWidget);

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await tester.tap(find.byTooltip('Copy Reference Number'));
    await tester.pumpAndSettle();
    expect(copied, _RegistrationRepository.reference);
    expect(find.text('Reference number copied.'), findsOneWidget);
  });

  testWidgets(
    'shows review details and clears them for a malformed reference',
    (tester) async {
      await openScreen(tester);
      await tester.tap(find.text('Check Status'));
      await tester.pumpAndSettle();

      final field = find.byType(TextFormField);
      final check = find.widgetWithText(OutlinedButton, 'Check Status');
      await tester.enterText(field, _RegistrationRepository.reference);
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(find.text('Member number BBSA-0002'), findsOneWidget);
      expect(find.textContaining('Reviewed on'), findsOneWidget);
      expect(find.textContaining('link to set your password'), findsOneWidget);

      repo.status = ApplicationStatusResult(
        status: ApplicationStatus.rejected,
        reviewedAt: DateTime(2026, 12, 7),
        reviewNote: 'Please complete the application.',
      );
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(find.text('Please complete the application.'), findsOneWidget);
      expect(find.textContaining('Reviewed on'), findsOneWidget);

      await tester.enterText(field, 'malformed');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('Reference number not found.'), findsOneWidget);
      expect(find.text('Please complete the application.'), findsNothing);
      expect(repo.statusCalls, 2);
    },
  );
  testWidgets('fee card text meets contrast on its light panel', (
    tester,
  ) async {
    repo.expiry = DateTime(DateTime.now().year + 1, 12, 31);
    await session.signIn('BBSA-9999', 'test');
    await openScreen(tester, screen: const FeesScreen());

    final background = C.panel.computeLuminance();
    for (final label in [
      find.text('Fee Status'),
      find.text('Active'),
      find.textContaining('Valid until'),
      find.text('The membership fee is RM50.00 per year.'),
    ]) {
      final foreground = tester
          .widget<RichText>(
            find.descendant(of: label, matching: find.byType(RichText)),
          )
          .text
          .style!
          .color!
          .computeLuminance();
      expect(
        (background + .05) / (foreground + .05),
        greaterThanOrEqualTo(4.5),
      );
    }
  });
}

class _RegistrationRepository extends Fake implements Repository {
  @override
  Future<double> annualFee() async => 50;

  @override
  Future<List<Payment>> payments() async => [];

  DateTime? expiry;
  NewMemberInput? createdMember;

  @override
  Future<Member> signIn(String identifier, String password) async => Member(
    id: 'member-id',
    memberNo: identifier,
    fullName: 'Test Chairperson',
    phone: '0123456789',
    email: null,
    gender: 'L',
    category: 'Ahli Biasa',
    photoUrl: null,
    role: 'member',
    joinedOn: DateTime(2026),
    expiresOn: expiry,
  );

  @override
  Future<MemberAccess> myAccess() async =>
      const MemberAccess(perms: {'positions.assign'}, position: 'pengerusi');

  @override
  Future<StaffMember> createMember(NewMemberInput input) async {
    createdMember = input;
    throw const AppException('position_taken', 'BBSA-0005');
  }

  int tournamentLoads = 0;

  @override
  Future<List<Tournament>> tournaments({
    required bool completed,
    DateTime? from,
    DateTime? to,
  }) async {
    if (++tournamentLoads == 1) throw const AppException('error_network');
    return [];
  }

  @override
  Future<List<Announcement>> announcements() async => [];

  @override
  Future<List<AppNotification>> notifications() async => [];

  static const reference = '12345678-1234-1234-1234-123456789abc';

  int statusCalls = 0;
  ApplicationStatusResult status = ApplicationStatusResult(
    status: ApplicationStatus.approved,
    memberNo: 'BBSA-0002',
    reviewedAt: DateTime(2026, 12, 7),
  );

  @override
  Future<String> submitApplication(ApplicationInput input) async {
    if (input.email == 'used@example.com') {
      throw const AppException('already_member', 'email');
    }
    return reference;
  }

  @override
  Future<ApplicationStatusResult> applicationStatus(String reference) async {
    statusCalls++;
    return status;
  }
}
