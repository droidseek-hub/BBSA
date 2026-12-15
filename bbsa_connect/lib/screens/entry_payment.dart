import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/repository.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/photo_viewer.dart';

String local(BuildContext context, String ms, String en) =>
    context.read<AppSettings>().lang == Lang.ms ? ms : en;

String paymentMethodLabel(BuildContext context, String method) =>
    method == 'cash'
    ? local(context, 'Tunai kepada BBSA', 'Cash to BBSA')
    : local(
        context,
        'QR DuitNow / Pindahan Bank',
        'DuitNow QR / Bank transfer',
      );

String paymentError(BuildContext context, AppException error) =>
    switch (error.code) {
      'cancelled' => cancelledRegistrationMessage(context),
      'no_contribution' => local(
        context,
        'Kejohanan ini tiada sumbangan.',
        'This tournament has no contribution.',
      ),
      'not_authorized' => context.tr('admin_only'),
      'not_found' => local(
        context,
        'Pendaftaran tidak dijumpai pada peranti ini.',
        'Registration not found on this device.',
      ),
      'already_paid' => local(
        context,
        'Sumbangan sudah dibayar.',
        'The contribution has already been paid.',
      ),
      'not_qr' => local(
        context,
        'Pilih QR sebelum menghantar resit.',
        'Choose QR before sending a receipt.',
      ),
      'no_file' => local(
        context,
        'Fail resit tidak dijumpai.',
        'The receipt file could not be found.',
      ),
      'bad_method' => local(
        context,
        'Cara bayar tidak sah.',
        'Invalid payment method.',
      ),
      'file_too_large' => local(
        context,
        'Fail terlalu besar (had 5 MB).',
        'File is too large (5 MB limit).',
      ),
      'file_type' => local(
        context,
        'Pilih fail JPEG, PNG, WebP atau PDF.',
        'Choose a JPEG, PNG, WebP or PDF file.',
      ),
      _ => context.tr(error.code),
    };

String cancelledRegistrationMessage(BuildContext context) =>
    context.t('entry_cancelled');

class SavedEntry {
  const SavedEntry(
    this.id,
    this.code,
    this.tournamentId,
    this.title,
    this.team,
    this.created,
  );
  final String id, code, tournamentId, title, team, created;
  static const _key = 'my_entries';

  String get route => '/events/$tournamentId/bayar/$id';

  Map<String, String> toJson() => {
    'entry_id': id,
    'pay_code': code,
    'tournament_id': tournamentId,
    'tournament_title': title,
    'team_name': team,
    'created_at': created,
  };

  static List<SavedEntry> _read(SharedPreferences prefs) {
    try {
      final rows = jsonDecode(prefs.getString(_key) ?? '[]') as List;
      return rows
          .map(
            (row) => SavedEntry(
              row['entry_id'] as String,
              row['pay_code'] as String,
              row['tournament_id'] as String,
              row['tournament_title'] as String,
              row['team_name'] as String,
              row['created_at'] as String,
            ),
          )
          .toList();
    } on FormatException {
      return [];
    } on TypeError {
      return [];
    }
  }

  static Future<List<SavedEntry>> forTournament(String id) async =>
      _read(await SharedPreferences.getInstance())
          .where((entry) => entry.tournamentId == id)
          .toList();

  Future<void> remove() async {
    final prefs = await SharedPreferences.getInstance();
    final rows = _read(prefs).where((entry) => entry.id != id);
    await prefs.setString(
      _key,
      jsonEncode(rows.map((entry) => entry.toJson()).toList()),
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    final rows = [this, ..._read(prefs).where((entry) => entry.id != id)];
    if (!await prefs.setString(
      _key,
      jsonEncode(rows.map((entry) => entry.toJson()).toList()),
    )) {
      throw const AppException('error_generic');
    }
  }
}

const maxEntryReceiptSize = 5 * 1024 * 1024;

Future<void> submitEntryReceipt(
  Repository repo,
  SavedEntry entry,
  Uint8List bytes,
  String extension, {
  EntryReceiptRetry? retry,
}) async {
  if (bytes.length > maxEntryReceiptSize) {
    throw const AppException('file_too_large');
  }
  final type = const {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'pdf': 'application/pdf',
  }[extension];
  if (type == null) throw const AppException('file_type');
  final millis = DateTime.now().millisecondsSinceEpoch;
  final path = '${entry.id}/${entry.code}-resit_$millis.$extension';
  await repo.uploadEntryReceipt(path, bytes, type);
  final pending = retry ?? EntryReceiptRetry();
  pending._path = path;
  await pending.attach(repo, entry);
}

class EntryReceiptRetry {
  String? _path;

  Future<bool> attach(Repository repo, SavedEntry entry) async {
    final path = _path;
    if (path == null) return false;
    try {
      await repo.entryPayment('attach_entry_receipt', entry.id, entry.code, {
        'p_path': path,
      });
    } on AppException catch (error) {
      if (error.code == 'no_file') _path = null;
      rethrow;
    }
    _path = null;
    return true;
  }
}

class EntryPaymentScreen extends StatelessWidget {
  const EntryPaymentScreen({
    super.key,
    required this.tournamentId,
    required this.entryId,
  });
  final String tournamentId, entryId;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('entry_fee'),
      body: AsyncView<(SavedEntry, Map<String, dynamic>)?>(
        load: () async {
          final entries = await SavedEntry.forTournament(tournamentId);
          final entry = entries
              .where((entry) => entry.id == entryId)
              .firstOrNull;
          if (entry == null || entry.code.isEmpty) return null;
          try {
            return (
              entry,
              await repo.entryPayment(
                'entry_payment_details',
                entry.id,
                entry.code,
              ),
            );
          } on AppException catch (error) {
            if (error.code == 'not_found') {
              await entry.remove();
              return null;
            }
            rethrow;
          }
        },
        builder: (context, data, reload) => data == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        paymentError(context, const AppException('not_found')),
                      ),
                      BackButton(
                        onPressed: () => context.canPop()
                            ? context.pop()
                            : context.go('/events/$tournamentId'),
                      ),
                    ],
                  ),
                ),
              )
            : _PaymentBody(entry: data.$1, initial: data.$2, reload: reload),
      ),
    );
  }
}

class _PaymentBody extends StatefulWidget {
  const _PaymentBody({
    required this.entry,
    required this.initial,
    required this.reload,
  });
  final SavedEntry entry;
  final Map<String, dynamic> initial;
  final VoidCallback reload;

  @override
  State<_PaymentBody> createState() => _PaymentBodyState();
}

class _PaymentBodyState extends State<_PaymentBody> {
  bool _busy = false;
  final _receiptRetry = EntryReceiptRetry();

  Future<void> _run(Future<void> Function(Repository) action) async {
    if (_busy) return;
    final repo = context.read<Session>().repo;
    setState(() => _busy = true);
    try {
      await action(repo);
    } on AppException catch (error) {
      if (!mounted) return;
      showSnack(context, paymentError(context, error));
      if ([
        'already_paid',
        'not_qr',
        'not_found',
        'cancelled',
      ].contains(error.code)) {
        widget.reload();
      }
    } on Exception {
      if (mounted) showSnack(context, context.tr('error_generic'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _upload(Repository repo) async {
    if (await _receiptRetry.attach(repo, widget.entry)) {
      if (mounted) widget.reload();
      return;
    }
    if (!mounted) return;
    final source = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            for (final (value, icon, label) in [
              ('camera', Icons.camera_alt, local(context, 'Kamera', 'Camera')),
              ('gallery', Icons.photo, local(context, 'Galeri', 'Gallery')),
              ('pdf', Icons.picture_as_pdf, 'PDF'),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                onTap: () => Navigator.pop(context, value),
              ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    late final Uint8List bytes;
    late final String ext;
    if (source == 'pdf') {
      final picked = (await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      )).singleOrNull;
      if (picked == null) return;
      if (await picked.xFile.length() > maxEntryReceiptSize) {
        throw const AppException('file_too_large');
      }
      bytes = await picked.xFile.readAsBytes();
      ext = 'pdf';
    } else {
      final picked = await ImagePicker().pickImage(
        maxWidth: 1600,
        imageQuality: 80,
        source: source == 'camera' ? ImageSource.camera : ImageSource.gallery,
      );
      if (picked == null) return;
      if (await picked.length() > maxEntryReceiptSize) {
        throw const AppException('file_too_large');
      }
      bytes = await picked.readAsBytes();
      ext = picked.name.split('.').last.toLowerCase();
    }
    await submitEntryReceipt(
      repo,
      widget.entry,
      bytes,
      ext,
      retry: _receiptRetry,
    );
    if (mounted) widget.reload();
  }

  Widget _copy(String value, String label) => Row(
    children: [
      Expanded(
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
      IconButton(
        tooltip: MaterialLocalizations.of(context).copyButtonLabel,
        icon: const Icon(Icons.copy_outlined),
        onPressed: () => Clipboard.setData(ClipboardData(text: value)),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final payment = widget.initial;
    if (payment['cancelled'] == true) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SurfaceCard(
            child: ListTile(
              leading: const Icon(Icons.cancel_outlined),
              title: Text(cancelledRegistrationMessage(context)),
            ),
          ),
        ],
      );
    }
    final entry = widget.entry;
    final ref = payment['reference'] as String? ?? '';
    final amount = (payment['amount'] as num).toStringAsFixed(2);
    final paid = payment['paid'] == true;
    final cash = payment['method'] == 'cash';
    final bank = payment['bank'] as Map<String, dynamic>? ?? {};
    final account = bank['account_no'] as String? ?? '';
    final qr = bank['qr_path'] as String? ?? '';
    final instructions = bank['instructions'] as String? ?? '';
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Icon(Icons.check_circle_outline, color: C.green, size: 50),
        Text(
          local(
            context,
            'Pasukan ${entry.team} berjaya didaftarkan',
            'Team ${entry.team} registered successfully',
          ),
          textAlign: TextAlign.center,
          style: roboto(size: 22, weight: FontWeight.w800),
        ),
        Text(entry.title, textAlign: TextAlign.center),
        const SizedBox(height: 16),
        Text(
          '${context.t('entry_fee')} RM$amount',
          style: roboto(size: 18, weight: FontWeight.w700),
        ),
        _copy(ref, local(context, 'Rujukan: $ref', 'Reference: $ref')),
        if (paid)
          Align(
            alignment: Alignment.centerLeft,
            child: Chip(
              avatar: const Icon(Icons.check_circle, color: C.green),
              label: Text(local(context, 'Sudah dibayar', 'Paid')),
            ),
          )
        else ...[
          if (cash)
            SurfaceCard(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  local(
                    context,
                    'Bayar RM$amount secara tunai kepada pegawai BBSA (sebelum atau pada hari kejohanan). Sebut nama pasukan dan rujukan $ref.',
                    'Pay RM$amount in cash to a BBSA officer before or on tournament day. Give your team name and reference $ref.',
                  ),
                ),
              ),
            )
          else ...[
            if (account.trim().isNotEmpty)
              SurfaceCard(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(bank['bank_name'] as String? ?? ''),
                      _copy(account, account),
                      Text(bank['account_name'] as String? ?? ''),
                    ],
                  ),
                ),
              ),
            if (qr.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('DuitNow QR'),
              AsyncView<String>(
                load: () => context.read<Session>().repo.paymentFileUrl(
                  'payment_qr',
                  qr,
                ),
                builder: (context, url, _) => Center(
                  child: InkWell(
                    onTap: () => showFullScreenPhoto(
                      context,
                      url,
                      action: (viewer) => IconButton(
                        tooltip: local(viewer, 'Simpan QR', 'Save QR'),
                        icon: const Icon(Icons.download, color: Colors.white),
                        onPressed: () async {
                          try {
                            final uri = Uri.parse(url);
                            final data = await NetworkAssetBundle(uri)
                                .load(url);
                            await Gal.putImageBytes(
                              data.buffer.asUint8List(
                                data.offsetInBytes,
                                data.lengthInBytes,
                              ),
                              album: 'BBSA',
                            );
                            if (viewer.mounted) {
                              showSnack(viewer, viewer.tr('photo_downloaded'));
                            }
                          } on Exception {
                            if (viewer.mounted) {
                              showSnack(
                                viewer,
                                viewer.tr('photo_download_failed'),
                              );
                            }
                          }
                        },
                      ),
                    ),
                    child: SizedBox(
                      width: 200,
                      height: 200,
                      child: BbsaImage(url, fit: BoxFit.contain),
                    ),
                  ),
                ),
              ),
            ],
            if (account.trim().isEmpty && qr.trim().isEmpty)
              Text(
                local(
                  context,
                  'Maklumat bayaran belum ditetapkan. Sila pilih Tunai atau hubungi BBSA.',
                  'Payment details have not been set. Choose cash or contact BBSA.',
                ),
              ),
            if (instructions.trim().isNotEmpty) Text(instructions),
            Text(
              local(
                context,
                'Tulis rujukan $ref dalam butiran pindahan.',
                'Enter reference $ref in the transfer details.',
              ),
            ),
            const SizedBox(height: 16),
            if (payment['receipt_sent'] == true)
              Text(
                local(
                  context,
                  'Resit dihantar. Pegawai BBSA akan mengesahkan bayaran anda.',
                  'Receipt sent. A BBSA officer will verify your payment.',
                ),
              ),
            CustomPaint(
              painter: _DashedOutline(context.c.grey),
              child: TextButton.icon(
                onPressed: _busy ? null : () => _run(_upload),
                icon: const Icon(Icons.upload_file),
                label: Text(
                  payment['receipt_sent'] == true
                      ? local(
                          context,
                          'Hantar resit lain',
                          'Send another receipt',
                        )
                      : local(context, 'Muat Naik Resit', 'Upload Receipt'),
                ),
              ),
            ),
          ],
          if (_busy) const LinearProgressIndicator(),
          TextButton(
            onPressed: _busy
                ? null
                : () => _run((repo) async {
                    await repo.entryPayment(
                      'set_entry_payment_method',
                      entry.id,
                      entry.code,
                      {'p_method': cash ? 'qr' : 'cash'},
                    );
                    if (mounted) widget.reload();
                  }),
            child: Text(
              cash
                  ? local(context, 'Tukar ke QR', 'Switch to QR')
                  : local(context, 'Tukar ke Tunai', 'Switch to Cash'),
            ),
          ),
        ],
      ],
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
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(1),
          const Radius.circular(12),
        ),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke;
    for (final metric in path.computeMetrics()) {
      for (double offset = 0; offset < metric.length; offset += 10) {
        canvas.drawPath(metric.extractPath(offset, offset + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedOutline oldDelegate) => color != oldDelegate.color;
}
