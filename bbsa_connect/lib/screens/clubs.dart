import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/clubs_api.dart';
import '../data/repository.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/tournament_info.dart';

class ClubCard extends StatelessWidget {
  const ClubCard({
    super.key,
    required this.club,
    this.qr = false,
    this.onLogoChanged,
  });
  final Club club;
  final bool qr;
  final VoidCallback? onLogoChanged;

  @override
  Widget build(BuildContext context) {
    final color = switch (club.state) {
      'aktif' => const Color(0xFF17652F),
      'tidak_aktif' => const Color(0xFF595959),
      _ => const Color(0xFFB51D26),
    };
    return Card(
      margin: EdgeInsets.zero,
      color: C.panel,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (qr)
              const Center(
                child: SizedBox(
                  width: 52,
                  height: 52,
                  child: BbsaImage('asset:logo'),
                ),
              ),
            Row(
              children: [
                ClubLogo(name: club.name, path: club.logoPath, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    club.name,
                    style: roboto(
                      size: 22,
                      weight: FontWeight.w700,
                      color: C.ink,
                    ),
                  ),
                ),
              ],
            ),
            Text(club.number, style: roboto(size: 17, color: C.ink)),
            const SizedBox(height: 12),
            for (final contact in [
              [club.contact1, club.phone1],
              [club.contact2, club.phone2],
            ])
              if (contact.nonNulls.isNotEmpty)
                Text(
                  contact.nonNulls.join(' · '),
                  style: roboto(size: 15, color: C.ink),
                ),
            Align(
              alignment: Alignment.centerLeft,
              child: Chip(
                backgroundColor: color,
                label: Text(
                  context.t('club_${club.state}'),
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
            Text(
              "${context.t('sah_sehingga')} ${club.expiresOn == null ? '—' : fmtDate(context.lang, club.expiresOn!)}",
              style: const TextStyle(color: C.ink),
            ),
            if (club.state == 'ditamatkan' && club.reason != null)
              Text(club.reason!, style: const TextStyle(color: C.ink)),
            if (onLogoChanged case final changed?)
              ClubLogoActions(club: club, own: true, onChanged: changed),
            if (qr) ...[
              const SizedBox(height: 12),
              Center(
                child: QrImageView(
                  data: club.number,
                  size: 150,
                  backgroundColor: Colors.white,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ClubsScreen extends StatefulWidget {
  const ClubsScreen({super.key});

  @override
  State<ClubsScreen> createState() => _ClubsScreenState();
}

class _ClubsScreenState extends State<ClubsScreen> {
  final _search = TextEditingController();
  String _query = '';
  int _version = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = context.read<Session>();
    final canCreate = context.select((Session s) => s.allows('members.create'));
    return InnerScaffold(
      title: context.t('clubs'),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (canCreate) ...[
              RedButton(
                label: context.t('create_club'),
                onPressed: () async {
                  if (await context.push<bool>('/admin/kelab/baru') == true &&
                      mounted) {
                    setState(() => _version++);
                  }
                },
              ),
              const SizedBox(height: 12),
            ],
            DarkField(
              controller: _search,
              hint: context.t('club_search'),
              icon: Icons.search,
              onChanged: (query) => setState(() => _query = query.trim()),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: AsyncView<List<Club>>(
                key: ValueKey((_query, _version)),
                load: () => session.repo.listClubs(_query),
                isEmpty: (clubs) => clubs.isEmpty,
                refreshable: true,
                beforeRefresh: session.refreshCachedData,
                builder: (context, clubs, reload) => ListView.builder(
                  itemCount: clubs.length,
                  itemBuilder: (context, index) {
                    final club = clubs[index];
                    return Card(
                      child: ListTile(
                        leading: ClubLogo(
                          name: club.name,
                          path: club.logoPath,
                          size: 40,
                        ),
                        title: Text(club.name),
                        subtitle: Text(
                          '${club.number} · ${context.t('club_${club.state}')}',
                        ),
                        onTap: () async {
                          if (await showDialog<bool>(
                                    context: context,
                                    builder: (_) => _ClubDetail(club: club),
                                  ) ==
                                  true &&
                              context.mounted) {
                            reload();
                          }
                        },
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ClubDetail extends StatefulWidget {
  const _ClubDetail({required this.club});
  final Club club;

  @override
  State<_ClubDetail> createState() => _ClubDetailState();
}

class _ClubDetailState extends State<_ClubDetail> {
  final _reason = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _edit() async {
    final club = widget.club;
    final fields = {
      'name': club.name,
      'contact1_name': club.contact1,
      'contact1_phone': club.phone1 ?? '',
      'contact2_name': club.contact2 ?? '',
      'contact2_phone': club.phone2 ?? '',
    };
    final form = GlobalKey<FormState>();
    final changes = await showDialog<Map<String, String?>>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(dialog.t('edit')),
        scrollable: true,
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final field in fields.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextFormField(
                    initialValue: field.value,
                    keyboardType: field.key.endsWith('_phone')
                        ? TextInputType.phone
                        : null,
                    decoration: filledFieldDecoration(
                      context,
                      label: dialog.t(
                        field.key == 'name' ? 'club_name' : field.key,
                      ),
                    ),
                    validator: (value) =>
                        !field.key.startsWith('contact2') &&
                            value!.trim().isEmpty
                        ? dialog.tr('required')
                        : null,
                    onChanged: (value) => fields[field.key] = value.trim(),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(dialog.t('cancel')),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(dialog, {
                  for (final field in fields.entries)
                    field.key: field.value.isEmpty ? null : field.value,
                });
              }
            },
            child: Text(dialog.t('save')),
          ),
        ],
      ),
    );
    if (!mounted || changes == null) return;
    final repo = context.read<Session>().repo;
    await _mutate(() => repo.updateClub(club.number, changes));
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(dialog.t('delete_club')),
        content: Text(widget.club.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(dialog.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(dialog.t('delete')),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    final repo = context.read<Session>().repo;
    await _mutate(() => repo.deleteClub(widget.club.number));
  }

  Future<void> _update(bool reinstating) async {
    final repo = context.read<Session>().repo;
    final reason = _reason.text.trim();
    if (!reinstating && reason.isEmpty) {
      setState(() => _error = 'reason_required');
      return;
    }
    await _mutate(
      () => reinstating
          ? repo.reinstateClub(widget.club.number)
          : repo.terminateClub(widget.club.number, reason),
    );
  }

  Future<void> _mutate(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop(true);
    } on AppException catch (error) {
      if (mounted) setState(() => _error = error.code);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reinstating = widget.club.state == 'ditamatkan';
    final deletable = context.select((Session s) => s.allows('members.delete'));
    final editable = context.select((Session s) => s.allows('members.edit'));
    return AlertDialog(
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClubCard(club: widget.club),
            if (editable)
              ClubLogoActions(
                club: widget.club,
                onChanged: () => Navigator.of(context).pop(true),
              ),
            if (editable && !reinstating) ...[
              const SizedBox(height: 12),
              DarkField(
                controller: _reason,
                hint: context.t('terminate_reason'),
                icon: Icons.edit_outlined,
              ),
            ],
            if (_error != null) Text(context.t(_error!)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(context.t('close')),
        ),
        if (editable)
          TextButton(
            onPressed: _busy ? null : _edit,
            child: Text(context.t('edit')),
          ),
        if (deletable)
          TextButton(
            onPressed: _busy ? null : _delete,
            child: Text(context.t('delete')),
          ),
        if (editable)
          TextButton(
            onPressed: _busy ? null : () => _update(reinstating),
            child: Text(
              context.t(reinstating ? 'reinstate_club' : 'terminate_club'),
            ),
          ),
      ],
    );
  }
}

Future<Uint8List> _logoPng(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      final scale = math.min(
        1.0,
        512 / math.max(descriptor.width, descriptor.height),
      );
      final codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (descriptor.width * scale).round()),
        targetHeight: math.max(1, (descriptor.height * scale).round()),
      );
      try {
        final frame = await codec.getNextFrame();
        try {
          final png = await frame.image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (png == null) throw const FormatException('Invalid club logo');
          return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

class ClubLogoActions extends StatefulWidget {
  const ClubLogoActions({
    super.key,
    required this.club,
    required this.onChanged,
    this.own = false,
    this.compact = false,
  });

  final Club club;
  final VoidCallback onChanged;
  final bool own, compact;

  @override
  State<ClubLogoActions> createState() => _ClubLogoActionsState();
}

class _ClubLogoActionsState extends State<ClubLogoActions> {
  bool _busy = false;

  Future<void> _change({required bool remove}) async {
    final repo = context.read<Session>().repo;
    setState(() => _busy = true);
    try {
      Uint8List? bytes;
      if (!remove) {
        final file = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxHeight: 512,
          maxWidth: 512,
        );
        if (file == null || !mounted) return;
        try {
          bytes = await _logoPng(await file.readAsBytes());
        } catch (_) {
          throw const AppException('bad_image');
        }
      }
      if (!mounted) return;
      await repo.changeClubLogo(widget.club, bytes, own: widget.own);
      if (mounted) widget.onChanged();
    } on AppException catch (error) {
      if (mounted) showSnack(context, context.tr(error.code));
    } catch (_) {
      if (mounted) showSnack(context, context.tr('error_generic'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.own && widget.club.state == 'ditamatkan') {
      return const SizedBox.shrink();
    }
    if (widget.compact) {
      return Material(
        color: C.red,
        shape: const CircleBorder(),
        child: PopupMenuButton<bool>(
          enabled: !_busy,
          tooltip: context.t('change_logo'),
          icon: Icon(Icons.edit, size: 17, color: context.c.text),
          onSelected: (remove) => _change(remove: remove),
          itemBuilder: (context) => [
            PopupMenuItem(value: false, child: Text(context.tr('change_logo'))),
            if (widget.club.logoPath != null)
              PopupMenuItem(
                value: true,
                child: Text(context.tr('remove_logo')),
              ),
          ],
        ),
      );
    }
    return Wrap(
      spacing: 8,
      children: [
        TextButton.icon(
          style: widget.own
              ? TextButton.styleFrom(foregroundColor: C.ink)
              : null,
          onPressed: _busy ? null : () => _change(remove: false),
          icon: const Icon(Icons.image_outlined),
          label: Text(context.t(widget.own ? 'change_logo' : 'pick_logo')),
        ),
        if (widget.club.logoPath != null)
          TextButton.icon(
            style: widget.own
                ? TextButton.styleFrom(foregroundColor: C.ink)
                : null,
            onPressed: _busy ? null : () => _change(remove: true),
            icon: const Icon(Icons.delete_outline),
            label: Text(context.t('remove_logo')),
          ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.all(8),
            child: SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
      ],
    );
  }
}

class CreateClubScreen extends StatefulWidget {
  const CreateClubScreen({super.key});

  @override
  State<CreateClubScreen> createState() => _CreateClubScreenState();
}

class _CreateClubScreenState extends State<CreateClubScreen> {
  static const _labels = {
    'name': 'club_name',
    'contact1_name': 'contact1_name',
    'contact1_phone': 'contact1_phone',
    'contact2_name': 'contact2_name',
    'contact2_phone': 'contact2_phone',
    'email': 'f_email',
    'password': 'temporary_password',
  };
  final _fields = {
    for (final key in _labels.keys) key: TextEditingController(),
  };
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final input = {
      for (final entry in _fields.entries)
        if (entry.value.text.trim().isNotEmpty)
          entry.key: entry.key == 'password'
              ? entry.value.text
              : entry.value.text.trim(),
    };
    if ([
      'name',
      'contact1_name',
      'contact1_phone',
      'email',
      'password',
    ].any((key) => !input.containsKey(key))) {
      setState(() => _error = 'required');
      return;
    }
    if (_busy) return;
    if (input['password']!.length < 8) {
      setState(() => _error = 'weak_password');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final number = await context.read<Session>().repo.createClub(input);
      if (!mounted) return;
      _fields['password']!.clear();
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: Text(context.t('create_club')),
          content: SelectableText(
            "${context.t('club_number')} · $number\n${context.t('temporary_password')} · ${input['password']}",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(context.t('done')),
            ),
          ],
        ),
      );
      if (mounted) context.pop(true);
    } on AppException catch (error) {
      if (mounted) setState(() => _error = error.code);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => InnerScaffold(
    title: context.t('create_club'),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final entry in _labels.entries) ...[
          DarkField(
            controller: _fields[entry.key]!,
            hint: context.t(entry.value),
            icon: Icons.edit_outlined,
            height: 54,
            obscure: entry.key == 'password',
            keyboardType: entry.key.endsWith('_phone')
                ? TextInputType.phone
                : entry.key == 'email'
                ? TextInputType.emailAddress
                : TextInputType.text,
          ),
          const SizedBox(height: 12),
        ],
        if (_error != null)
          Text(context.t(_error!), style: TextStyle(color: Theme.of(context).colorScheme.error)),
        RedButton(
          label: context.t('create_club'),
          loading: _busy,
          onPressed: _busy ? null : _submit,
          height: 54,
        ),
      ],
    ),
  );
}
