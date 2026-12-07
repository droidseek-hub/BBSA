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
    if (context.mounted) showSnack(context, context.t('payment_copied'));
  }

  @override
  Widget build(BuildContext context) {
    final malaysiaNow = DateTime.now().toUtc().add(const Duration(hours: 8));
    final year = renewalUntil(expiresOn, today: malaysiaNow).year;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (info.qrPath case final path?)
          _PaymentQr(key: ValueKey(path), repo: repo, path: path),
        if (info.hasAccount) ...[
          const SizedBox(height: 12),
          Text(
            context.t('payment_bank_details'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (info.bankName.isNotEmpty) Text(info.bankName),
          if (info.accountName.isNotEmpty) Text(info.accountName),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(context.t('payment_account_no')),
            subtitle: Text(info.accountNo),
            trailing: IconButton(
              tooltip: context.t('payment_copy_account'),
              onPressed: () => _copy(context, info.accountNo),
              icon: const Icon(Icons.copy),
            ),
          ),
          if (memberNo case final number?)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(context.t('payment_reference')),
              subtitle: Text(
                context.t('payment_reference_value', {
                  'member': number,
                  'year': year,
                }),
              ),
              trailing: IconButton(
                tooltip: context.t('payment_copy_reference'),
                onPressed: () => _copy(
                  context,
                  context.t('payment_reference_value', {
                    'member': number,
                    'year': year,
                  }),
                ),
                icon: const Icon(Icons.copy),
              ),
            ),
        ],
        if (info.qrPath == null && !info.hasAccount)
          Text(context.t('payment_info_empty')),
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
        showSnack(context, context.t('gallery_access_denied'));
        return;
      }
      final bytes = await widget.repo.downloadPaymentQr(widget.path);
      await Gal.putImageBytes(bytes, album: 'BBSA', name: 'BBSA-DuitNow');
      if (mounted) showSnack(context, context.t('payment_qr_saved'));
    } catch (_) {
      if (mounted) showSnack(context, context.t('photo_download_failed'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(
        context.t('payment_qr'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      AsyncView<String>(
        load: () => widget.repo.paymentQrUrl(widget.path),
        builder: (context, url, reload) => Image.network(
          url,
          width: 260,
          height: 260,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stack) =>
              TextButton(onPressed: reload, child: Text(context.t('retry'))),
        ),
      ),
      OutlinedButton(
        onPressed: _saving ? null : _save,
        child: Text(context.t('payment_save_qr')),
      ),
      Text(context.t('payment_qr_hint'), textAlign: TextAlign.center),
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
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          child: FormLayout(
            fields: SingleChildScrollView(
              padding: Ui.pagePadding,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    context.t(
                      widget.record ? 'record_payment' : 'pay_transfer',
                    ),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (widget.record) ...[
                    TextField(
                      controller: _member,
                      enabled: !_busy,
                      decoration: InputDecoration(
                        labelText: context.t('f_member_no'),
                      ),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: _method,
                      decoration: InputDecoration(
                        labelText: context.t('payment_method'),
                      ),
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
                    if (widget.amount case final amount?)
                      Text(
                        fmtMoney(amount),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    const SizedBox(height: 12),
                    AsyncView<PaymentInfo>(
                      load: widget.repo.paymentInfo,
                      builder: (context, info, _) => _PaymentDirections(
                        repo: widget.repo,
                        info: info,
                        memberNo: widget.memberNo,
                        expiresOn: widget.expiresOn,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _pick(ImageSource.gallery),
                        child: Text(context.t('receipt_photo')),
                      ),
                      OutlinedButton(
                        onPressed: _busy ? null : () => _pick(null),
                        child: Text(context.t('receipt_file')),
                      ),
                      if (!widget.record)
                        OutlinedButton(
                          onPressed: _busy
                              ? null
                              : () => _pick(ImageSource.camera),
                          child: Text(context.t('take_receipt_photo')),
                        ),
                    ],
                  ),
                  if (_receipt case final receipt?)
                    ListTile(
                      title: Text(receipt.name),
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
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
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
                  onPressed: _submit,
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
