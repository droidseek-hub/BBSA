import 'dart:typed_data';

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
import '../widgets/app_update.dart';
import '../widgets/common.dart';
import '../widgets/photo_crop.dart';
import 'payment_form.dart';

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
    eyeStyle: const QrEyeStyle(
      eyeShape: QrEyeShape.square,
      color: Colors.black,
    ),
    dataModuleStyle: const QrDataModuleStyle(
      dataModuleShape: QrDataModuleShape.square,
      color: Colors.black,
    ),
    errorCorrectionLevel: QrErrorCorrectLevel.M,
  );
}

// ------------------------------------------------------------- Profil Ahli
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  Future<void> _pickPhoto(BuildContext context) async {
    final session = context.read<Session>();
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null || !context.mounted) return;
      if (await file.length() > 5 * 1024 * 1024) {
        if (context.mounted) {
          showSnack(context, context.tr('profile_photo_too_large'));
        }
        return;
      }
      final bytes = await file.readAsBytes();
      final ext = _profilePhotoExtension(bytes);
      if (!context.mounted) return;
      if (ext == null) {
        showSnack(context, context.tr('profile_photo_invalid_type'));
        return;
      }
      final cropped = await cropPhoto(context, bytes, profile: true);
      if (cropped == null || !context.mounted) return;
      await session.uploadPhoto(cropped, 'jpeg');
      if (context.mounted) showSnack(context, context.tr('photo_updated'));
    } catch (_) {
      if (context.mounted) {
        showSnack(context, context.tr('profile_photo_upload_failed'));
      }
    }
  }

  // The picker can re-encode a resized photo and keep the original extension.
  String? _profilePhotoExtension(Uint8List bytes) {
    if (bytes case [0xff, 0xd8, 0xff, ...]) return 'jpeg';
    if (bytes case [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, ...]) {
      return 'png';
    }
    if (bytes.length < 12) return null;
    String tag(int offset) => String.fromCharCodes(bytes, offset, offset + 4);
    if (tag(0) == 'RIFF' && tag(8) == 'WEBP') return 'webp';
    if (tag(4) != 'ftyp' || bytes.length < 16) return null;
    const heicBrands = {'heic', 'heix', 'hevc', 'hevx'};
    if (heicBrands.contains(tag(8))) return 'heic';
    final boxSize = ByteData.sublistView(bytes).getUint32(0);
    for (
      var offset = 16;
      offset + 4 <= boxSize && offset + 4 <= bytes.length;
      offset += 4
    ) {
      if (heicBrands.contains(tag(offset))) return 'heic';
    }
    return null;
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
      (
        Icons.event,
        context.t('f_expires'),
        m.expiresOn == null ? '-' : fmtDate(lang, m.expiresOn!),
      ),
      (Icons.badge, context.t('f_category'), m.category),
    ];
    return Scaffold(
      backgroundColor: C.black,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: context.read<Session>().refresh,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              BbsaHeader(title: context.t('profil_title')),
              const AppUpdateTile(),
              const SizedBox(height: 13),
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 10),
                padding: const EdgeInsets.fromLTRB(19, 19, 18, 30),
                decoration: BoxDecoration(
                  color: C.panel,
                  borderRadius: BorderRadius.circular(Ui.radius),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: SizedBox(
                        width: 155,
                        height: 155,
                        child: Stack(
                          children: [
                            ClipOval(
                              child: SizedBox.expand(
                                child: BbsaImage(m.photoUrl),
                              ),
                            ),
                            Positioned(
                              right: 2,
                              bottom: 6,
                              child: Material(
                                color: C.red,
                                shape: const CircleBorder(
                                  side: BorderSide(color: C.panel, width: 2),
                                ),
                                child: IconButton(
                                  tooltip: context.t('change_profile_photo'),
                                  style: IconButton.styleFrom(
                                    minimumSize: const Size.square(Ui.target),
                                  ),
                                  onPressed: () => _pickPhoto(context),
                                  icon: const Icon(
                                    Icons.photo_camera_rounded,
                                    color: C.white,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 17),
                    Text(
                      m.fullName,
                      style: roboto(
                        size: 25.5,
                        weight: FontWeight.w700,
                        color: C.ink,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      m.memberNo,
                      style: roboto(
                        size: 20,
                        weight: FontWeight.w700,
                        color: C.ink,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(
                          status == MemberStatus.aktif
                              ? Icons.check_circle
                              : Icons.error,
                          color: status == MemberStatus.aktif
                              ? C.greenOnPanel
                              : C.red,
                          size: 22,
                        ),
                        const SizedBox(width: 16),
                        Text(
                          context.t(switch (status) {
                            MemberStatus.aktif => 'status_aktif',
                            MemberStatus.tamat => 'status_tamat',
                            MemberStatus.tidakAktif => 'status_tidak_aktif',
                          }),
                          style: roboto(
                            size: 18,
                            weight: FontWeight.w700,
                            color: C.ink,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 25),
                    for (var i = 0; i < rows.length; i++) ...[
                      SizedBox(
                        height: 46,
                        child: Row(
                          children: [
                            SizedBox(
                              width: 22,
                              child: Icon(rows[i].$1, size: 19, color: C.ink),
                            ),
                            const SizedBox(width: 16),
                            Text(
                              rows[i].$2,
                              style: roboto(size: 16.5, color: C.inkSoft),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                rows[i].$3,
                                textAlign: TextAlign.right,
                                overflow: TextOverflow.ellipsis,
                                style: roboto(
                                  size: 16.5,
                                  weight: FontWeight.w500,
                                  color: i == 1 ? C.inkSoft : C.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (i < rows.length - 1)
                        const Padding(
                          padding: EdgeInsets.only(left: 38),
                          child: Divider(
                            height: 1,
                            thickness: 1,
                            color: C.divider,
                          ),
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
                              Text(
                                m.memberNo,
                                style: roboto(size: 16, color: C.inkSoft),
                              ),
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
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            BbsaHeader(title: context.t('card_title')),
            const SizedBox(height: 13),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 12),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: C.panel,
                borderRadius: BorderRadius.circular(Ui.radius),
              ),
              child: Column(
                children: [
                  SizedBox(
                    height: 246,
                    child: Stack(
                      alignment: Alignment.topCenter,
                      children: [
                        const Positioned.fill(
                          child: BbsaImage('asset:card_header'),
                        ),
                        const Positioned(
                          top: 34,
                          child: SizedBox(
                            width: 132,
                            height: 132,
                            child: BbsaImage('asset:logo', fit: BoxFit.contain),
                          ),
                        ),
                        Positioned(
                          top: 171,
                          child: Text(
                            'BINTULU BOULES SPORT ASSOCIATION',
                            style: roboto(
                              size: 8.5,
                              weight: FontWeight.w700,
                              spacing: 0.6,
                            ),
                          ),
                        ),
                        Positioned(
                          top: 183,
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '${context.t('card_word1')} ',
                                  style: roboto(
                                    size: 41,
                                    weight: FontWeight.w900,
                                    color: C.red,
                                    height: 1,
                                  ),
                                ),
                                TextSpan(
                                  text: context.t('card_word2'),
                                  style: roboto(
                                    size: 41,
                                    weight: FontWeight.w900,
                                    height: 1,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 226,
                          child: Text(
                            'BINTULU BOULES SPORT ASSOCIATION',
                            style: roboto(
                              size: 7,
                              weight: FontWeight.w500,
                              spacing: 0.8,
                              color: const Color(0xFFBBBBBB),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: 154,
                    height: 154,
                    child: ClipOval(child: BbsaImage(m.photoUrl)),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    m.fullName,
                    textAlign: TextAlign.center,
                    style: roboto(
                      size: 24,
                      weight: FontWeight.w700,
                      color: C.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    m.memberNo,
                    style: roboto(
                      size: 20,
                      weight: FontWeight.w700,
                      color: C.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    m.category,
                    style: roboto(
                      size: 17,
                      weight: FontWeight.w500,
                      color: C.ink,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    constraints: const BoxConstraints(minWidth: 116),
                    height: 33,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    decoration: BoxDecoration(
                      color: status == MemberStatus.aktif ? C.red : C.greyDark,
                      borderRadius: BorderRadius.circular(17),
                    ),
                    child: Align(
                      widthFactor: 1,
                      child: Text(
                        badge,
                        style: roboto(
                          size: 16.5,
                          weight: FontWeight.w700,
                          height: 1,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  _Qr(data: memberQr(m.memberNo), size: 138),
                  const SizedBox(height: 14),
                  Text(
                    context.t('valid_until_card', {
                      'date': m.expiresOn == null
                          ? '-'
                          : fmtDate(context.lang, m.expiresOn!),
                    }),
                    style: roboto(size: 16.5, color: const Color(0xFF4A4A4A)),
                  ),
                  const SizedBox(height: 22),
                ],
              ),
            ),
          ],
        ),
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
    final member = session.member;
    if (member == null) return const SizedBox.shrink();
    return InnerScaffold(
      title: context.t('yuran_title'),
      body: AsyncView<(double, List<Payment>)>(
        key: ValueKey(_version),
        load: () async => (await session.repo.annualFee(), await session.repo.payments()),
        builder: (context, data, reload) {
          final (fee, history) = data;
          final pending = history.any((payment) => payment.status == PaymentStatus.pending);
          return RefreshIndicator(
            onRefresh: () async {
              reload();
              try {
                await session.refresh();
              } on AppException catch (error) {
                if (context.mounted) showSnack(context, context.tr(error.code));
              }
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                _Panel(children: [
                  Text(context.t('status_yuran')),
                  Text(context.t(switch (member.status) {
                    MemberStatus.aktif => 'aktif',
                    MemberStatus.tamat => 'tamat',
                    MemberStatus.tidakAktif => 'tidak_aktif',
                  }), style: roboto(
                    size: 28,
                    weight: FontWeight.w700,
                    color: switch (member.status) {
                      MemberStatus.aktif => const Color(0xFF17652F),
                      MemberStatus.tamat => const Color(0xFFB51D26),
                      MemberStatus.tidakAktif => C.ink,
                    },
                  )),
                  if (member.expiresOn case final expiry?)
                    Text("${context.t('sah_sehingga')} ${fmtDate(context.lang, expiry)}"),
                  Text(context.t('annual_fee_instruction', {'amount': fmtMoney(fee)})),
                  const SizedBox(height: 16),
                  if (pending)
                    Text(context.t('payment_waiting'))
                  else
                    RedButton(
                      label: context.t('pembayaran'),
                      onPressed: () async {
                        final result = await showModalBottomSheet<PaymentStatus>(
                          context: context,
                          isScrollControlled: true,
                          isDismissible: false,
                          enableDrag: false,
                          builder: (_) => PaymentForm(
                            repo: session.repo,
                            amount: fee,
                            memberNo: member.memberNo,
                            expiresOn: member.expiresOn,
                          ),
                        );
                        if (result != null && mounted) {
                          setState(() => _version++);
                          showSnack(this.context, this.context.t('receipt_submitted'));
                        }
                      },
                    ),
                ]),
                const SizedBox(height: 16),
                Text(context.t('rekod'), style: roboto(size: 20, weight: FontWeight.w700)),
                if (history.isEmpty) ListTile(title: Text(context.t('empty'))),
                for (final payment in history)
                  ListTile(
                    title: Text(fmtMoney(payment.amount)),
                    subtitle: Text([
                      fmtDate(context.lang, payment.date),
                      context.t('payment_${payment.status.name}'),
                      if (payment.method case final method?) context.t('method_$method'),
                      ?payment.reviewNote,
                    ].join(' · ')),
                  ),
              ],
            ),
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
        decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(Ui.radius)),
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: C.ink),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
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
