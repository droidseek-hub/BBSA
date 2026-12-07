import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../widgets/common.dart';
import '../widgets/photo_crop.dart';

class PaymentInfoEditor extends StatelessWidget {
  const PaymentInfoEditor({
    super.key,
    required this.repo,
    required this.canViewMembers,
  });

  final Repository repo;
  final bool canViewMembers;

  Future<(PaymentInfo, String?)> _load() async {
    final info = await repo.paymentInfo();
    String? editor;
    if (info.updatedBy case final memberId? when canViewMembers) {
      try {
        editor = await repo.paymentInfoEditorName(memberId);
      } on AppException {
        // The date is still available when the member record cannot be read.
      }
    }
    return (info, editor);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: AsyncView<(PaymentInfo, String?)>(
      load: _load,
      builder: (context, data, reload) => _PaymentInfoForm(
        repo: repo,
        info: data.$1,
        editor: data.$2,
        reload: reload,
      ),
    ),
  );
}

class _PaymentInfoForm extends StatefulWidget {
  const _PaymentInfoForm({
    required this.repo,
    required this.info,
    required this.editor,
    required this.reload,
  });

  final Repository repo;
  final PaymentInfo info;
  final String? editor;
  final VoidCallback reload;

  @override
  State<_PaymentInfoForm> createState() => _PaymentInfoFormState();
}

class _PaymentInfoFormState extends State<_PaymentInfoForm> {
  final _form = GlobalKey<FormState>();
  late final _bank = TextEditingController(text: widget.info.bankName);
  late final _account = TextEditingController(text: widget.info.accountName);
  late final _number = TextEditingController(text: widget.info.accountNo);
  late final _instructions = TextEditingController(
    text: widget.info.instructions,
  );
  Uint8List? _qr;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _bank.dispose();
    _account.dispose();
    _number.dispose();
    _instructions.dispose();
    super.dispose();
  }

  Future<void> _pickQr() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null || !mounted) return;
      final input = await file.readAsBytes();
      if (!mounted) return;
      final cropped = await cropPhoto(context, input, lossless: true);
      if (cropped == null || !mounted) return;
      final codec = await ui.instantiateImageCodec(cropped);
      try {
        final frame = await codec.getNextFrame();
        try {
          final png = await frame.image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (png == null) throw const FormatException();
          if (png.lengthInBytes > 2 * 1024 * 1024) {
            throw const AppException('payment_qr_too_large');
          }
          if (mounted) {
            setState(
              () => _qr = png.buffer.asUint8List(
                png.offsetInBytes,
                png.lengthInBytes,
              ),
            );
          }
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e.code);
    } catch (_) {
      if (mounted) setState(() => _error = 'crop_error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final cleanedUp = await widget.repo.updatePaymentInfo(
        PaymentInfo(
          bankName: _bank.text.trim(),
          accountName: _account.text.trim(),
          accountNo: _number.text.trim(),
          instructions: _instructions.text.trim(),
          qrPath: widget.info.qrPath,
          updatedAt: widget.info.updatedAt,
        ),
        qrPng: _qr,
      );
      if (mounted) Navigator.pop(context, cleanedUp);
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e.code);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final updatedAt = widget.info.updatedAt;
    final editor = widget.editor;
    final qr = _qr;
    return PopScope(
      canPop: !_busy,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: _form,
          child: FormLayout(
            fields: SingleChildScrollView(
              padding: Ui.pagePadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    context.t('payment_info'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (updatedAt != null)
                    Text(
                      context.t(
                        editor != null
                            ? 'payment_updated_by'
                            : 'payment_updated_at',
                        {
                          'date': fmtDate(
                            context.lang,
                            updatedAt.toUtc().add(const Duration(hours: 8)),
                          ),
                          'name': ?editor,
                        },
                      ),
                    ),
                  TextFormField(
                    controller: _bank,
                    enabled: !_busy,
                    decoration: InputDecoration(
                      labelText: context.t('payment_bank_name'),
                    ),
                  ),
                  TextFormField(
                    controller: _account,
                    enabled: !_busy,
                    decoration: InputDecoration(
                      labelText: context.t('payment_account_name'),
                    ),
                  ),
                  TextFormField(
                    controller: _number,
                    keyboardType: TextInputType.phone,
                    enabled: !_busy,
                    decoration: InputDecoration(
                      labelText: context.t('payment_account_no'),
                    ),
                    validator: (value) {
                      final number = value!.trim();
                      if (number.isEmpty &&
                          _bank.text.trim().isEmpty &&
                          _account.text.trim().isEmpty) {
                        return null;
                      }
                      return RegExp(r'^[0-9 -]{6,25}$').hasMatch(number) &&
                              RegExp(r'[0-9]').hasMatch(number)
                          ? null
                          : context.t('payment_account_invalid');
                    },
                  ),
                  TextFormField(
                    controller: _instructions,
                    enabled: !_busy,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: context.t('payment_instructions'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (qr != null)
                    Image.memory(qr, height: 140)
                  else if (widget.info.qrPath case final path?)
                    AsyncView<String>(
                      load: () => widget.repo.paymentQrUrl(path),
                      builder: (context, url, _) => Image.network(
                        url,
                        height: 140,
                        errorBuilder: (_, _, _) =>
                            Text(context.t('photo_download_failed')),
                      ),
                    ),
                  OutlinedButton(
                    onPressed: _busy ? null : _pickQr,
                    child: Text(context.t('payment_change_qr')),
                  ),
                  if (_error case final error?)
                    Text(
                      context.t(error),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  if (_error == 'payment_info_changed')
                    TextButton(
                      onPressed: widget.reload,
                      child: Text(context.t('retry')),
                    ),
                ],
              ),
            ),
            actions: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RedButton(
                  label: context.t('save'),
                  onPressed: _error == 'payment_info_changed' ? null : _save,
                  loading: _busy,
                ),
                TextButton(
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  child: Text(context.t('cancel')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
