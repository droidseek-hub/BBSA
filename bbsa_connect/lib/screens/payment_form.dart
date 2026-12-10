import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../widgets/common.dart';
import '../widgets/photo_viewer.dart';

class _PaymentDirections extends StatelessWidget {
  const _PaymentDirections({
    required this.repo,
    required this.info,
    this.memberNo,
    this.expiresOn,
  });

  final Repository repo;
  final PaymentInfo info;
  final String? memberNo;
  final DateTime? expiresOn;

  Future<void> _copy(BuildContext context, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (context.mounted) showSnack(context, context.tr('payment_copied'));
  }

  @override
  Widget build(BuildContext context) {
    final malaysiaNow = DateTime.now().toUtc().add(const Duration(hours: 8));
    final year = renewalUntil(expiresOn, today: malaysiaNow).year;
    final qrPath = info.qrPath?.trim() ?? '';
    final directions = <Widget>[
      if (info.hasAccount)
        SurfaceCard(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 7,
              children: [
                Text(
                  context.t('bank_transfer_title'),
                  style: roboto(size: 16, weight: FontWeight.w700),
                ),
                if (info.bankName.isNotEmpty) Text(info.bankName),
                Text(
                  info.accountNo,
                  style: roboto(size: 16, weight: FontWeight.w800),
                ),
                if (info.accountName.isNotEmpty)
                  Text(info.accountName, style: roboto(color: context.c.grey)),
                TextButton.icon(
                  onPressed: () => _copy(context, info.accountNo),
                  icon: const Icon(Icons.copy, size: 16),
                  label: Text(context.t('payment_copy_account')),
                ),
              ],
            ),
          ),
        ),
      if (qrPath.isNotEmpty)
        SurfaceCard(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: _PaymentQr(key: ValueKey(qrPath), repo: repo, path: qrPath),
          ),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (directions.isEmpty)
          Text(context.t('payment_info_empty'))
        else if (directions.length == 1 ||
            MediaQuery.sizeOf(context).width < 360)
          ...directions
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [for (final card in directions) Expanded(child: card)],
          ),
        if (info.hasAccount && memberNo != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(context.t('payment_reference')),
            subtitle: Text(
              context.t('payment_reference_value', {
                'member': memberNo!,
                'year': year,
              }),
            ),
            trailing: IconButton(
              tooltip: context.t('payment_copy_reference'),
              onPressed: () => _copy(
                context,
                context.tr('payment_reference_value', {
                  'member': memberNo!,
                  'year': year,
                }),
              ),
              icon: const Icon(Icons.copy),
            ),
          ),
        Text(context.t('pay_cash_notice'), style: roboto(color: context.c.grey)),
        if (info.instructions.trim().isNotEmpty) Text(info.instructions),
      ],
    );
  }
}

class _PaymentQr extends StatefulWidget {
  const _PaymentQr({super.key, required this.repo, required this.path});

  final Repository repo;
  final String path;

  @override
  State<_PaymentQr> createState() => _PaymentQrState();
}

class _PaymentQrState extends State<_PaymentQr> {
  bool _saving = false;

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final allowed =
          await Gal.hasPermission(toAlbum: true) ||
          await Gal.requestPermission(toAlbum: true);
      if (!mounted) return;
      if (!allowed) {
        showSnack(context, context.tr('gallery_access_denied'));
        return;
      }
      final bytes = await widget.repo.downloadPaymentQr(widget.path);
      await Gal.putImageBytes(bytes, album: 'BBSA', name: 'BBSA-DuitNow');
      if (mounted) showSnack(context, context.tr('payment_qr_saved'));
    } catch (_) {
      if (mounted) showSnack(context, context.tr('photo_download_failed'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      AsyncView<String>(
        load: () => widget.repo.paymentQrUrl(widget.path),
        builder: (context, url, _) => Material(
          color: C.white,
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => showFullScreenPhoto(context, url),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: SizedBox.square(
                dimension: 114,
                child: BbsaImage(url, fit: BoxFit.contain),
              ),
            ),
          ),
        ),
      ),
      OutlinedButton(
        onPressed: _saving ? null : _save,
        child: Text(context.t('payment_save_qr')),
      ),
      Text(
        context.t('scan_duitnow'),
        textAlign: TextAlign.center,
        style: roboto(color: context.c.grey),
      ),
    ],
  );
}

class PaymentForm extends StatefulWidget {
  const PaymentForm({
    super.key,
    required this.repo,
    this.amount,
    this.memberNo,
    this.expiresOn,
    this.record = false,
  });

  final Repository repo;
  final double? amount;
  final String? memberNo;
  final DateTime? expiresOn;
  final bool record;

  @override
  State<PaymentForm> createState() => _PaymentFormState();
}

class _PaymentFormState extends State<PaymentForm> {
  final _member = TextEditingController();
  final _note = TextEditingController();
  String _method = 'cash';
  XFile? _receipt;
  String? _path;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _member.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource? source) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = source != null
          ? await ImagePicker().pickImage(
              source: source,
              imageQuality: 85,
              maxWidth: 2000,
            )
          : (await FilePicker.pickFiles(
              type: FileType.custom,
              allowedExtensions: const [
                'jpg',
                'jpeg',
                'png',
                'webp',
                'heic',
                'pdf',
              ],
            )).singleOrNull?.xFile;
      if (file == null || !mounted) return;
      if (await file.length() > 5 * 1024 * 1024) {
        if (mounted) setState(() => _error = 'receipt_too_large');
        return;
      }
      if (mounted) {
        setState(() {
          _receipt = file;
          _path = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'error_generic');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    final memberNo = _member.text.trim().toUpperCase();
    final note = _note.text.trim();
    if (widget.record && memberNo.isEmpty) {
      setState(() => _error = 'invalid_input');
      return;
    }
    if (!widget.record && _receipt == null) {
      setState(() => _error = 'receipt_required');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_receipt case final file?) {
        _path ??= await widget.repo.uploadReceipt(
          await file.readAsBytes(),
          file.name.split('.').last.toLowerCase(),
        );
      }
      final PaymentStatus status;
      if (widget.record) {
        status = await widget.repo.recordPayment(
          memberNo,
          _method,
          _path,
          note.isEmpty ? null : note,
        );
      } else {
        await widget.repo.submitFeePayment(_path!, note.isEmpty ? null : note);
        status = PaymentStatus.pending;
      }
      if (mounted) Navigator.pop(context, status);
    } on AppException catch (e) {
      if (mounted) {
        setState(
          () => _error = e.code == 'already_pending'
              ? 'payment_already_pending'
              : e.code,
        );
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'error_generic');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            20 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                widget.record
                    ? context.t('record_payment')
                    : widget.amount == null
                    ? context.t('pay_transfer')
                    : context.t('pay_annual_heading', {
                        'fee': fmtMoney(widget.amount!),
                      }),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (widget.record) ...[
                TextField(
                  controller: _member,
                  enabled: !_busy,
                  decoration: InputDecoration(
                    labelText: context.t('club_number'),
                  ),
                ),
                DropdownButtonFormField<String>(
                  initialValue: _method,
                  decoration: filledFieldDecoration(context),
                  isExpanded: true,
                  items: [
                    for (final method in ['cash', 'transfer'])
                      DropdownMenuItem(
                        value: method,
                        child: Text(context.t('method_$method')),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _method = value!),
                ),
              ] else ...[
                SurfaceCard(
                  color: Color.alphaBlend(C.amber.withValues(alpha: .15), context.c.bg),
                  border: C.amber,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      spacing: 10,
                      children: [
                        const Icon(Icons.info_outline, color: C.amber),
                        Expanded(child: Text(context.t('pay_receipt_notice'))),
                      ],
                    ),
                  ),
                ),
                AsyncView<PaymentInfo>(
                  load: widget.repo.paymentInfo,
                  builder: (context, info, _) => _PaymentDirections(
                    repo: widget.repo,
                    info: info,
                    memberNo: widget.memberNo,
                    expiresOn: widget.expiresOn,
                  ),
                ),
              ],
              if (!widget.record)
                CustomPaint(
                  foregroundPainter: _DashedOutline(context.c.greyDark),
                  child: Material(
                    color: context.c.surface,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: _busy ? null : () => _pick(null),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          spacing: 6,
                          children: [
                            Icon(
                              Icons.upload_file_outlined,
                              color: context.c.grey,
                              size: 33,
                            ),
                            Text(
                              context.t('upload_receipt'),
                              textAlign: TextAlign.center,
                              style: roboto(weight: FontWeight.w700),
                            ),
                            if (_receipt case final receipt?)
                              Text(
                                receipt.name,
                                textAlign: TextAlign.center,
                                style: roboto(color: context.c.grey),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  OutlinedButton(
                    onPressed: _busy ? null : () => _pick(ImageSource.gallery),
                    child: Text(context.t('receipt_photo')),
                  ),
                  if (widget.record)
                    OutlinedButton(
                      onPressed: _busy ? null : () => _pick(null),
                      child: Text(context.t('receipt_file')),
                    ),
                  if (!widget.record)
                    OutlinedButton(
                      onPressed: _busy ? null : () => _pick(ImageSource.camera),
                      child: Text(context.t('take_receipt_photo')),
                    ),
                ],
              ),
              if (_receipt case final receipt?)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: widget.record
                      ? Text(receipt.name)
                      : Text(context.t('clear_receipt')),
                  trailing: IconButton(
                    tooltip: context.t('clear_receipt'),
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _receipt = null;
                            _path = null;
                          }),
                    icon: const Icon(Icons.close),
                  ),
                ),
              TextField(
                controller: _note,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: context.t('optional_note'),
                ),
              ),
              if (_error case final error?)
                Text(
                  context.t(error),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              RedButton(
                onPressed: _busy ? null : _submit,
                loading: _busy,
                label: context.t(widget.record ? 'save' : 'submit_receipt'),
                fontSize: 15,
              ),
              TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: Text(context.t('cancel')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedOutline extends CustomPainter {
  const _DashedOutline(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14)),
      );
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    for (final metric in path.computeMetrics()) {
      for (double offset = 0; offset < metric.length; offset += 11) {
        canvas.drawPath(metric.extractPath(offset, offset + 6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedOutline oldDelegate) => oldDelegate.color != color;
}
