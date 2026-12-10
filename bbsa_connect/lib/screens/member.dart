import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../data/clubs_api.dart';
import 'clubs.dart';
import '../data/repository.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import 'payment_form.dart';
import 'profile.dart';

class CardScreen extends StatelessWidget {
  const CardScreen({super.key});

  @override
  Widget build(BuildContext context) => InnerScaffold(
    title: context.t('digital_card'),
    body: AsyncView<Club?>(
      load: context.read<Session>().repo.myClub,
      skeleton: true,
      refreshable: true,
      builder: (context, club, _) => ListView(
        physics: alwaysScrollablePhysics(context),
        padding: const EdgeInsets.all(16),
        children: [
          if (club == null)
            MessageView(
              icon: Icons.inbox_outlined,
              text: context.t('club_not_found'),
            )
          else
            ClubIdentityCard(club: club, digital: true),
        ],
      ),
    ),
  );
}

class FeesScreen extends StatefulWidget {
  const FeesScreen({super.key});
  @override
  State<FeesScreen> createState() => _FeesScreenState();
}

class _FeesScreenState extends State<FeesScreen> {
  int _version = 0;

  @override
  Widget build(BuildContext context) {
    final session = context.read<Session>();
    return InnerScaffold(
      title: context.t('yuran_title'),
      body: AsyncView<(Club?, double, List<Payment>)>(
        key: ValueKey(_version),
        skeleton: true,
        refreshable: true,
        load: () async => (
          await session.repo.myClub(),
          await session.repo.annualFee(),
          await session.repo.payments(),
        ),
        builder: (context, data, reload) {
          final (member, fee, history) = data;
          if (member == null) {
            return ListView(
              physics: alwaysScrollablePhysics(context),
              children: [
                MessageView(
                  icon: Icons.inbox_outlined,
                  text: context.t('club_not_found'),
                ),
              ],
            );
          }
          final pending = history.any(
            (payment) => payment.status == PaymentStatus.pending,
          );
          final header = [
            _Panel(
              children: [
                Text(context.t('status_yuran')),
                Text(
                  context.t('club_${member.state}'),
                  style: roboto(
                    size: 24,
                    weight: FontWeight.w700,
                    color: C.ink,
                  ),
                ),
                if (member.expiresOn case final expiry?)
                  Text(
                    "${context.t('sah_sehingga')} ${fmtDate(context.lang, expiry)}",
                  ),
                Text(
                  context.t('annual_fee_instruction', {
                    'amount': fmtMoney(fee),
                  }),
                ),
                const SizedBox(height: 16),
                if (member.state == 'ditamatkan')
                  Text(context.t('club_terminated'))
                else if (pending)
                  Text(context.t('payment_waiting'))
                else
                  RedButton(
                    label: context.t('pembayaran'),
                    onPressed: () async {
                      final result =
                          await Navigator.of(
                            context,
                            rootNavigator: true,
                          ).push<PaymentStatus>(
                            MaterialPageRoute(
                              builder: (_) => InnerScaffold(
                                title: context.t('payment_screen_title'),
                                body: PaymentForm(
                                  repo: session.repo,
                                  amount: fee,
                                  memberNo: member.number,
                                  expiresOn: member.expiresOn,
                                ),
                              ),
                            ),
                          );
                      if (result != null && mounted) {
                        setState(() => _version++);
                        showSnack(
                          this.context,
                          this.context.tr('receipt_submitted'),
                        );
                      }
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              context.t('rekod'),
              style: roboto(size: 20, weight: FontWeight.w700),
            ),
            if (history.isEmpty) ListTile(title: Text(context.t('empty'))),
          ];
          return ListView.builder(
            physics: alwaysScrollablePhysics(context),
            padding: const EdgeInsets.all(16),
            itemCount: header.length + history.length,
            itemBuilder: (context, index) {
              if (index < header.length) return header[index];
              final payment = history[index - header.length];
              return ListTile(
                title: Text(fmtMoney(payment.amount)),
                subtitle: Text(
                  [
                    fmtDate(context.lang, payment.date),
                    context.t('payment_${payment.status.name}'),
                    if (payment.method case final method?)
                      context.t('method_$method'),
                    ?payment.reviewNote,
                  ].join(' · '),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: C.panel,
      borderRadius: BorderRadius.circular(15),
    ),
    child: DefaultTextStyle.merge(
      style: const TextStyle(color: C.ink),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    ),
  );
}

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _manual = TextEditingController();
  final _scanner = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _busy = false;
  Club? _result;
  String? _error;

  @override
  void dispose() {
    _manual.dispose();
    _scanner.dispose();
    super.dispose();
  }

  Future<void> _verify(String memberNo) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
    });
    try {
      final r = await context.read<Session>().repo.verifyClub(
        memberNo.trim().toUpperCase(),
      );
      if (!mounted) return;
      setState(() {
        _result = r;
        if (r == null) _error = context.tr('club_not_found');
      });
    } on AppException catch (e) {
      if (mounted) setState(() => _error = context.tr(e.code));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return InnerScaffold(
      title: context.t('scan_title'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
        children: [
          if (_result == null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 280,
                child: MobileScanner(
                  controller: _scanner,
                  onDetect: (capture) {
                    final raw = capture.barcodes.firstOrNull?.rawValue;
                    final no = raw == null
                        ? null
                        : RegExp(
                            r'^BBSA-K\d+$',
                            caseSensitive: false,
                          ).firstMatch(raw.trim())?.group(0);
                    if (no != null) _verify(no);
                  },
                  errorBuilder: (context, error) => Container(
                    color: context.c.surface,
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.no_photography_outlined,
                      color: context.c.grey,
                      size: 40,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              context.t('scan_club_hint'),
              textAlign: TextAlign.center,
              style: roboto(size: 14, color: context.c.grey),
            ),
            const SizedBox(height: 22),
            Text(
              context.t('scan_club_manual'),
              style: roboto(size: 15, weight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            DarkField(
              controller: _manual,
              hint: 'BBSA-K001',
              icon: Icons.badge_outlined,
              onSubmitted: _verify,
            ),
            const SizedBox(height: 12),
            RedButton(
              label: context.t('verify'),
              loading: _busy,
              onPressed: () => _verify(_manual.text),
              height: 50,
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: roboto(size: 15, color: context.errorTextColor),
            ),
          ],
          if (_result != null) ...[
            const SizedBox(height: 8),
            ClubCard(club: _result!),
            const SizedBox(height: 12),
            RedButton(
              label: context.t('scan_again'),
              height: 50,
              onPressed: () => setState(() => _result = null),
            ),
          ],
        ],
      ),
    );
  }
}
