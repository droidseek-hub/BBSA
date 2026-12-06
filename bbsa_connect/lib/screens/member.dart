import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/session.dart';
import '../widgets/common.dart';

/// QR payload on the profile and card. Officials scan it and the app looks up
/// the member's live status, so the code itself carries no status.
String memberQr(String memberNo) => 'BBSA:$memberNo';

String? memberNoFromQr(String raw) {
  final s = raw.trim();
  if (s.startsWith('BBSA:')) return s.substring(5);
  if (RegExp(r'^BBSA-\d+$', caseSensitive: false).hasMatch(s)) return s;
  return null;
}

class _Qr extends StatelessWidget {
  const _Qr({required this.data, required this.size});
  final String data;
  final double size;

  @override
  Widget build(BuildContext context) => QrImageView(
        data: data,
        size: size,
        padding: EdgeInsets.zero,
        backgroundColor: Colors.transparent,
        eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black),
        dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black),
        errorCorrectionLevel: QrErrorCorrectLevel.M,
      );
}

// ------------------------------------------------------------- Profil Ahli
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  Future<void> _pickPhoto(BuildContext context) async {
    final session = context.read<Session>();
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 800, imageQuality: 85);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final ext = file.name.toLowerCase().endsWith('.png') ? 'png' : 'jpeg';
    try {
      await session.uploadPhoto(bytes, ext);
      if (context.mounted) showSnack(context, context.tr('photo_updated'));
    } on AppException catch (e) {
      if (context.mounted) showSnack(context, context.tr(e.code));
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = context.watch<Session>().member!;
    final lang = context.lang;
    final status = m.status;
    final rows = <(IconData, String, String)>[
      (Icons.call, context.t('f_phone'), m.phoneDisplay),
      (Icons.mail, context.t('f_email'), m.email ?? '-'),
      (Icons.calendar_month, context.t('f_joined'), fmtDate(lang, m.joinedOn)),
      (Icons.event, context.t('f_expires'), m.expiresOn == null ? '-' : fmtDate(lang, m.expiresOn!)),
      (Icons.badge, context.t('f_category'), m.category),
    ];
    return Scaffold(
      backgroundColor: C.black,
      body: RefreshIndicator(
        onRefresh: context.read<Session>().refresh,
        child: ListView(
          padding: EdgeInsets.only(top: topInset(context), bottom: 24),
          children: [
            BbsaHeader(title: context.t('profil_title')),
            const SizedBox(height: 13),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 10),
              padding: const EdgeInsets.fromLTRB(19, 19, 18, 30),
              decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(15)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: SizedBox(
                      width: 155,
                      height: 155,
                      child: Stack(
                        children: [
                          ClipOval(child: SizedBox.expand(child: BbsaImage(m.photoUrl))),
                          Positioned(
                            right: 2,
                            bottom: 6,
                            child: Material(
                              color: C.red,
                              shape: const CircleBorder(side: BorderSide(color: C.panel, width: 2)),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => _pickPhoto(context),
                                child: const SizedBox(
                                  width: 37,
                                  height: 37,
                                  child: Icon(Icons.photo_camera_rounded, color: C.white, size: 19),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 17),
                  Text(m.fullName, style: roboto(size: 25.5, weight: FontWeight.w700, color: C.ink, height: 1.15)),
                  const SizedBox(height: 10),
                  Text(m.memberNo, style: roboto(size: 20, weight: FontWeight.w700, color: C.ink, height: 1.2)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(
                        status == MemberStatus.aktif ? Icons.check_circle : Icons.error,
                        color: status == MemberStatus.aktif ? C.green : C.red,
                        size: 22,
                      ),
                      const SizedBox(width: 16),
                      Text(
                        context.t(switch (status) {
                          MemberStatus.aktif => 'status_aktif',
                          MemberStatus.tamat => 'status_tamat',
                          MemberStatus.tidakAktif => 'status_tidak_aktif',
                        }),
                        style: roboto(size: 18, weight: FontWeight.w700, color: C.ink),
                      ),
                    ],
                  ),
                  const SizedBox(height: 25),
                  for (var i = 0; i < rows.length; i++) ...[
                    SizedBox(
                      height: 46,
                      child: Row(
                        children: [
                          SizedBox(width: 22, child: Icon(rows[i].$1, size: 19, color: C.ink)),
                          const SizedBox(width: 16),
                          Text(rows[i].$2, style: roboto(size: 16.5, color: C.inkSoft)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              rows[i].$3,
                              textAlign: TextAlign.right,
                              overflow: TextOverflow.ellipsis,
                              style: roboto(size: 16.5, weight: FontWeight.w500, color: i == 1 ? C.inkSoft : C.ink),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (i < rows.length - 1) const Padding(
                      padding: EdgeInsets.only(left: 38),
                      child: Divider(height: 1, thickness: 1, color: C.divider),
                    ),
                  ],
                  const SizedBox(height: 30),
                  Center(
                    child: Tooltip(
                      message: context.t('tap_card'),
                      child: InkWell(
                        onTap: () => context.push('/kad'),
                        child: Column(
                          children: [
                            _Qr(data: memberQr(m.memberNo), size: 142),
                            const SizedBox(height: 22),
                            Text(m.memberNo, style: roboto(size: 16, color: C.inkSoft)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------- Kad Ahli Digital
class CardScreen extends StatelessWidget {
  const CardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final m = context.watch<Session>().member!;
    final status = m.status;
    final badge = context.t(switch (status) {
      MemberStatus.aktif => 'badge_aktif',
      MemberStatus.tamat => 'badge_tamat',
      MemberStatus.tidakAktif => 'badge_tidak_aktif',
    });
    return Scaffold(
      backgroundColor: C.black,
      body: ListView(
        padding: EdgeInsets.only(top: topInset(context), bottom: 24),
        children: [
          BbsaHeader(title: context.t('card_title')),
          const SizedBox(height: 13),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(15)),
            child: Column(
              children: [
                SizedBox(
                  height: 246,
                  child: Stack(
                    alignment: Alignment.topCenter,
                    children: [
                      const Positioned.fill(child: BbsaImage('asset:card_header')),
                      const Positioned(top: 34, child: SizedBox(width: 132, height: 132, child: BbsaImage('asset:logo', fit: BoxFit.contain))),
                      Positioned(
                        top: 171,
                        child: Text('BINTULU BOULES SPORT ASSOCIATION',
                            style: roboto(size: 8.5, weight: FontWeight.w700, spacing: 0.6)),
                      ),
                      Positioned(
                        top: 183,
                        child: Text.rich(
                          TextSpan(children: [
                            TextSpan(text: '${context.t('card_word1')} ', style: roboto(size: 41, weight: FontWeight.w900, color: C.red, height: 1)),
                            TextSpan(text: context.t('card_word2'), style: roboto(size: 41, weight: FontWeight.w900, height: 1)),
                          ]),
                        ),
                      ),
                      Positioned(
                        top: 226,
                        child: Text('BINTULU BOULES SPORT ASSOCIATION',
                            style: roboto(size: 7, weight: FontWeight.w500, spacing: 0.8, color: const Color(0xFFBBBBBB))),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 7),
                SizedBox(width: 154, height: 154, child: ClipOval(child: BbsaImage(m.photoUrl))),
                const SizedBox(height: 12),
                Text(m.fullName, textAlign: TextAlign.center, style: roboto(size: 24, weight: FontWeight.w700, color: C.ink)),
                const SizedBox(height: 6),
                Text(m.memberNo, style: roboto(size: 20, weight: FontWeight.w700, color: C.ink)),
                const SizedBox(height: 6),
                Text(m.category, style: roboto(size: 17, weight: FontWeight.w500, color: C.ink)),
                const SizedBox(height: 10),
                Container(
                  constraints: const BoxConstraints(minWidth: 116),
                  height: 33,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: BoxDecoration(
                    color: status == MemberStatus.aktif ? C.red : C.greyDark,
                    borderRadius: BorderRadius.circular(17),
                  ),
                  child: Align(widthFactor: 1, child: Text(badge, style: roboto(size: 16.5, weight: FontWeight.w700, height: 1))),
                ),
                const SizedBox(height: 24),
                _Qr(data: memberQr(m.memberNo), size: 138),
                const SizedBox(height: 14),
                Text(
                  context.t('valid_until_card', {
                    'date': m.expiresOn == null ? '-' : fmtDate(context.lang, m.expiresOn!),
                  }),
                  style: roboto(size: 16.5, color: const Color(0xFF4A4A4A)),
                ),
                const SizedBox(height: 22),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------- Yuran Keahlian
class FeesScreen extends StatefulWidget {
  const FeesScreen({super.key});
  @override
  State<FeesScreen> createState() => _FeesScreenState();
}

class _FeesScreenState extends State<FeesScreen> {
  int _version = 0;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final m = session.member!;
    final lang = context.lang;
    final status = m.status;
    return InnerScaffold(
      title: context.t('yuran_title'),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const SizedBox(height: 13),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 18),
            padding: const EdgeInsets.fromLTRB(18, 26, 18, 19),
            decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(15)),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 51,
                      height: 51,
                      decoration: BoxDecoration(
                        color: status == MemberStatus.aktif ? C.green : C.red,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(status == MemberStatus.aktif ? Icons.check_rounded : Icons.priority_high_rounded,
                          color: C.white, size: 36),
                    ),
                    const SizedBox(width: 15),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(context.t('status_yuran'), style: roboto(size: 16, color: C.inkSoft)),
                          const SizedBox(height: 2),
                          Text(
                            context.t(switch (status) {
                              MemberStatus.aktif => 'aktif',
                              MemberStatus.tamat => 'tamat',
                              MemberStatus.tidakAktif => 'tidak_aktif',
                            }),
                            style: roboto(size: 32, weight: FontWeight.w700, color: C.ink, height: 1.25),
                          ),
                          const SizedBox(height: 8),
                          Text.rich(
                            TextSpan(children: [
                              TextSpan(text: '${context.t('sah_sehingga')} ', style: roboto(size: 17, color: C.inkSoft)),
                              TextSpan(
                                text: m.expiresOn == null ? '-' : fmtDate(lang, m.expiresOn!),
                                style: roboto(size: 17, weight: FontWeight.w600, color: C.ink),
                              ),
                            ]),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 36),
                RedButton(
                  label: context.t('pembayaran'),
                  height: 52,
                  radius: 12,
                  onPressed: () async {
                    await context.push('/yuran/bayar');
                    if (mounted) setState(() => _version++);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 17),
          Container(
            margin: const EdgeInsets.fromLTRB(10, 0, 16, 0),
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 6),
            decoration: BoxDecoration(color: const Color(0xFF161616), borderRadius: BorderRadius.circular(15)),
            child: AsyncView<List<Payment>>(
              key: ValueKey(_version),
              load: session.repo.payments,
              builder: (context, list, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 11, bottom: 8),
                    child: Text(context.t('rekod'), style: roboto(size: 20, weight: FontWeight.w700)),
                  ),
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(context.t('empty'), style: roboto(size: 15, color: C.grey)),
                    ),
                  for (var i = 0; i < list.length; i++) ...[
                    if (i > 0) const Divider(height: 1, thickness: 1, color: Color(0xFF242424)),
                    SizedBox(
                      height: 57,
                      child: Row(
                        children: [
                          const SizedBox(width: 24),
                          SizedBox(width: 166, child: Text(fmtDate(lang, list[i].date), style: roboto(size: 19, weight: FontWeight.w500))),
                          Expanded(child: Text(fmtMoney(list[i].amount), style: roboto(size: 19, weight: FontWeight.w500))),
                          _PaymentIcon(list[i].status),
                          const SizedBox(width: 7),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentIcon extends StatelessWidget {
  const _PaymentIcon(this.status);
  final PaymentStatus status;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (status) {
      PaymentStatus.success => (C.green, Icons.check_rounded),
      PaymentStatus.pending => (C.amber, Icons.schedule_rounded),
      PaymentStatus.failed => (C.red, Icons.close_rounded),
    };
    return Container(
      width: 33,
      height: 33,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: Icon(icon, color: C.white, size: 23),
    );
  }
}

// ---------------------------------------------------------------- Payment
class PaymentScreen extends StatefulWidget {
  const PaymentScreen({super.key});
  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

enum _PayStage { review, gateway, result }

class _PaymentScreenState extends State<PaymentScreen> {
  _PayStage _stage = _PayStage.review;
  PaymentStart? _start;
  PaymentOutcome? _outcome;
  bool _busy = false;
  String? _error;
  double? _fee;

  @override
  void initState() {
    super.initState();
    context.read<Session>().repo.annualFee().then((v) {
      if (mounted) setState(() => _fee = v);
    }).catchError((_) {});
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await f();
    } on AppException catch (e) {
      setState(() => _error = context.tr(e.code));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pay() => _run(() async {
        final s = await context.read<Session>().repo.startPayment();
        setState(() {
          _start = s;
          _stage = _PayStage.gateway;
        });
      });

  Future<void> _simulate(PaymentStatus outcome) => _run(() async {
        final session = context.read<Session>();
        final o = await session.repo.completeSandboxPayment(_start!.paymentId, outcome);
        if (o.status == PaymentStatus.success) await session.refresh();
        setState(() {
          _outcome = o;
          _stage = _PayStage.result;
        });
      });

  Future<void> _checkStatus() => _run(() async {
        final session = context.read<Session>();
        final o = await session.repo.paymentStatus(_start!.paymentId);
        if (o.status == PaymentStatus.success) await session.refresh();
        setState(() => _outcome = o);
      });

  @override
  Widget build(BuildContext context) {
    final m = context.watch<Session>().member!;
    final lang = context.lang;
    return InnerScaffold(
      title: context.t('pay_title'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 13, 18, 24),
        children: [
          if (_stage == _PayStage.review) ...[
            _Panel(children: [
              _kv(context.t('annual_fee'), _fee == null ? '…' : fmtMoney(_fee!)),
              const Divider(color: C.divider, height: 24),
              _kv(context.t('f_expires'), m.expiresOn == null ? '-' : fmtDate(lang, m.expiresOn!)),
              const SizedBox(height: 10),
              _kv(context.t('new_validity'), fmtDate(lang, renewalUntil(m.expiresOn)), bold: true),
            ]),
            const SizedBox(height: 20),
            RedButton(label: context.t('pay_now'), onPressed: _fee == null ? null : _pay, loading: _busy, height: 54),
          ],
          if (_stage == _PayStage.gateway) ...[
            _Panel(children: [
              Row(children: [
                const Icon(Icons.science_outlined, color: C.ink),
                const SizedBox(width: 10),
                Expanded(child: Text(context.t('sandbox_title'), style: roboto(size: 17, weight: FontWeight.w700, color: C.ink))),
              ]),
              const SizedBox(height: 8),
              Text(context.t('sandbox_note'), style: roboto(size: 14, color: C.inkSoft)),
              const SizedBox(height: 14),
              _kv(context.t('annual_fee'), fmtMoney(_start!.amount), bold: true),
            ]),
            const SizedBox(height: 18),
            RedButton(label: context.t('sim_success'), onPressed: () => _simulate(PaymentStatus.success), loading: _busy, height: 52),
            const SizedBox(height: 10),
            _OutlineBtn(label: context.t('sim_pending'), onPressed: _busy ? null : () => _simulate(PaymentStatus.pending)),
            const SizedBox(height: 10),
            _OutlineBtn(label: context.t('sim_failed'), onPressed: _busy ? null : () => _simulate(PaymentStatus.failed)),
          ],
          if (_stage == _PayStage.result && _outcome != null) ..._result(context, _outcome!),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(_error!, textAlign: TextAlign.center, style: roboto(size: 14, color: const Color(0xFFFF6B6B))),
          ],
        ],
      ),
    );
  }

  List<Widget> _result(BuildContext context, PaymentOutcome o) {
    final lang = context.lang;
    final (icon, color, title, body) = switch (o.status) {
      PaymentStatus.success => (
          Icons.check_circle,
          C.green,
          context.t('pay_success'),
          context.t('pay_success_body', {'date': o.coversUntil == null ? '-' : fmtDate(lang, o.coversUntil!)}),
        ),
      PaymentStatus.pending => (Icons.schedule_rounded, C.amber, context.t('pay_pending'), context.t('pay_pending_body')),
      PaymentStatus.failed => (Icons.cancel, C.red, context.t('pay_failed'), context.t('pay_failed_body')),
    };
    return [
      const SizedBox(height: 24),
      Icon(icon, size: 76, color: color),
      const SizedBox(height: 14),
      Text(title, textAlign: TextAlign.center, style: roboto(size: 22, weight: FontWeight.w700)),
      const SizedBox(height: 8),
      Text(body, textAlign: TextAlign.center, style: roboto(size: 15, color: const Color(0xFFCFCFCF))),
      const SizedBox(height: 28),
      if (o.status == PaymentStatus.failed)
        RedButton(
          label: context.t('retry'),
          loading: _busy,
          height: 54,
          onPressed: () => setState(() {
            _stage = _PayStage.review;
            _outcome = null;
          }),
        ),
      if (o.status == PaymentStatus.pending)
        RedButton(label: context.t('check_status'), onPressed: _checkStatus, loading: _busy, height: 54),
      const SizedBox(height: 10),
      _OutlineBtn(label: context.t('done'), onPressed: () => context.pop()),
    ];
  }

  Widget _kv(String k, String v, {bool bold = false}) => Row(
        children: [
          Expanded(child: Text(k, style: roboto(size: 15.5, color: C.inkSoft))),
          Text(v, style: roboto(size: 16, weight: bold ? FontWeight.w700 : FontWeight.w500, color: C.ink)),
        ],
      );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(15)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );
}

class _OutlineBtn extends StatelessWidget {
  const _OutlineBtn({required this.label, required this.onPressed});
  final String label;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: C.white,
          side: const BorderSide(color: Color(0xFF3A3A3A)),
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Text(label, style: roboto(size: 17, weight: FontWeight.w600)),
      );
}

// ------------------------------------------------- QR scan (officials)
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _manual = TextEditingController();
  final _scanner = MobileScannerController(detectionSpeed: DetectionSpeed.noDuplicates);
  bool _busy = false;
  VerifiedMember? _result;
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
      final r = await context.read<Session>().repo.verifyMember(memberNo);
      setState(() {
        _result = r;
        if (r == null) _error = context.tr('member_not_found');
      });
    } on AppException catch (e) {
      setState(() => _error = context.tr(e.code));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.lang;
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
                    final no = raw == null ? null : memberNoFromQr(raw);
                    if (no != null) _verify(no);
                  },
                  errorBuilder: (context, error) => Container(
                    color: C.surface,
                    alignment: Alignment.center,
                    child: const Icon(Icons.no_photography_outlined, color: C.grey, size: 40),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(context.t('scan_hint'), textAlign: TextAlign.center, style: roboto(size: 14, color: C.grey)),
            const SizedBox(height: 22),
            Text(context.t('scan_manual'), style: roboto(size: 15, weight: FontWeight.w600)),
            const SizedBox(height: 8),
            DarkField(controller: _manual, hint: 'BBSA-0001', icon: Icons.badge_outlined, onSubmitted: _verify),
            const SizedBox(height: 12),
            RedButton(label: context.t('verify'), loading: _busy, onPressed: () => _verify(_manual.text), height: 50),
          ],
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(_error!, textAlign: TextAlign.center, style: roboto(size: 15, color: const Color(0xFFFF6B6B))),
          ],
          if (_result != null) ...[
            const SizedBox(height: 8),
            _Panel(children: [
              Center(child: SizedBox(width: 110, height: 110, child: ClipOval(child: BbsaImage(_result!.photoUrl)))),
              const SizedBox(height: 12),
              Center(child: Text(_result!.fullName, style: roboto(size: 20, weight: FontWeight.w700, color: C.ink))),
              Center(child: Text('${_result!.memberNo} · ${_result!.category}', style: roboto(size: 15, color: C.inkSoft))),
              const SizedBox(height: 14),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: BoxDecoration(
                    color: _result!.status == MemberStatus.aktif ? C.green : C.red,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    context.t(_result!.status == MemberStatus.aktif ? 'badge_aktif' : 'badge_tamat'),
                    style: roboto(size: 15, weight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Center(
                child: Text(
                  context.t('valid_until_card', {
                    'date': _result!.expiresOn == null ? '-' : fmtDate(lang, _result!.expiresOn!),
                  }),
                  style: roboto(size: 15, color: C.inkSoft),
                ),
              ),
            ]),
            const SizedBox(height: 16),
            RedButton(label: context.t('scan_again'), height: 50, onPressed: () => setState(() => _result = null)),
          ],
        ],
      ),
    );
  }
}
