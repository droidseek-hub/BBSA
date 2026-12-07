import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../data/models.dart';
import '../data/repository.dart';

class PaymentForm extends StatefulWidget {
  const PaymentForm({super.key, required this.repo, this.record = false});
  final Repository repo;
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

  Future<void> _pick(bool photo) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = photo
          ? await ImagePicker().pickImage(source: ImageSource.gallery)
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
            children: [
              Text(
                context.t(widget.record ? 'record_payment' : 'pay_transfer'),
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
              ],
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: _busy ? null : () => _pick(true),
                    child: Text(context.t('receipt_photo')),
                  ),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _pick(false),
                    child: Text(context.t('receipt_file')),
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
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(context.t('save')),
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
