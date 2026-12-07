import 'package:bbsa_connect/core/l10n.dart';
import 'package:bbsa_connect/data/models.dart';
import 'package:bbsa_connect/data/repository.dart';
import 'package:bbsa_connect/screens/payment_form.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppSettings settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'lang': 'ms'});
    settings = AppSettings(await SharedPreferences.getInstance());
  });

  tearDown(() => settings.dispose());

  testWidgets('bank transfer asks for a receipt before submitting', (
    tester,
  ) async {
    final repo = _PaymentRepository();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(
          home: Scaffold(
            body: PaymentForm(repo: repo, amount: 50, memberNo: 'BBSA-9999'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('RM50.00'), findsOneWidget);
    expect(
      find.text('Maklumat bayaran belum ditetapkan. Sila hubungi Bendahari.'),
      findsOneWidget,
    );
    expect(find.text('DuitNow QR'), findsNothing);
    expect(find.text('Butiran bank'), findsNothing);
    // The submit action stays visible while the sheet body can scroll.
    expect(find.text('Simpan').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.text('Sila lampirkan resit yang sah.'), findsOneWidget);
  });

  testWidgets('treasury can record cash without a receipt', (tester) async {
    final repo = _PaymentRepository();
    PaymentStatus? status;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  status = await showModalBottomSheet<PaymentStatus>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => PaymentForm(repo: repo, record: true),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, ' bbsa-1234 ');
    tester.view.viewInsets = const FakeViewPadding(bottom: 180);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    // The submit action stays visible while the sheet body can scroll.
    expect(find.text('Simpan').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(repo.recorded, ('BBSA-1234', 'cash', null, null));
    expect(status, PaymentStatus.pending);
  });
}

class _PaymentRepository implements Repository {
  (String, String, String?, String?)? recorded;

  @override
  Future<PaymentInfo> paymentInfo() async => const PaymentInfo();

  @override
  Future<PaymentStatus> recordPayment(
    String memberNo,
    String method,
    String? path,
    String? note,
  ) async {
    recorded = (memberNo, method, path, note);
    return PaymentStatus.pending;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
