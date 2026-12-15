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
                builder: (context, clubs, _) => ListView.builder(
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
                        subtitle: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [Text(club.number), _ClubStatus(club)],
                        ),
                        // AsyncView refreshes when the list route becomes current again.
                        onTap: () => showModalBottomSheet<bool>(
                          context: context,
                          isScrollControlled: true,
                          useSafeArea: true,
                          enableDrag: false,
                          backgroundColor: context.c.surface,
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(24),
                            ),
                          ),
                          builder: (_) => _ClubDetail(club: club),
                        ),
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

class _ClubStatus extends StatelessWidget {
  const _ClubStatus(this.club);
  final Club club;
  @override
  Widget build(BuildContext context) {
    final color = switch (club.state) {
      'aktif' => context.isLight ? const Color(0xff17652f) : C.green,
      'tidak_aktif' => context.c.grey,
      _ => context.errorTextColor,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text(
          context.t('club_${club.state}'),
          style: roboto(size: 12, weight: FontWeight.w700, color: color),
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
  String? _error;
  bool _busy = false;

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
    final number = widget.club.number;
    if (reinstating) return _mutate(() => repo.reinstateClub(number));
    final form = GlobalKey<FormState>();
    String reason = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(dialog.t('terminate_club')),
        content: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.club.name,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(dialog.t('termination_warning')),
              const SizedBox(height: 16),
              TextFormField(
                decoration: filledFieldDecoration(
                  dialog,
                  label: dialog.t('terminate_reason'),
                ).copyWith(errorMaxLines: 4),
                validator: (value) =>
                    value!.trim().isEmpty ? dialog.tr('reason_required') : null,
                onChanged: (value) => reason = value.trim(),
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
              if (form.currentState!.validate()) Navigator.pop(dialog, true);
            },
            child: Text(dialog.t('terminate_club')),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      await _mutate(() => repo.terminateClub(number, reason));
    }
  }

  Future<void> _mutate(Future<void> Function() action) async {
    if (_busy) return;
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
    final club = widget.club;
    final colors = context.c;
    final danger = context.errorTextColor;
    Widget detail(
      IconData icon,
      String label,
      String? value, [
      String? phone,
    ]) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: colors.grey, size: 21),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t(label),
                  style: roboto(size: 13, color: colors.grey),
                ),
                if (value != null && value.trim().isNotEmpty)
                  Text(
                    value,
                    style: roboto(
                      size: 16,
                      weight: FontWeight.w600,
                      color: colors.text,
                    ),
                  ),
                if (phone != null && phone.trim().isNotEmpty)
                  Text(phone, style: roboto(size: 15, color: colors.text)),
              ],
            ),
          ),
        ],
      ),
    );
    Widget action(
      String label,
      IconData icon,
      VoidCallback callback, {
      bool primary = false,
      bool destructive = false,
    }) {
      final content = FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20),
            const SizedBox(width: 8),
            Text(context.t(label), maxLines: 1),
          ],
        ),
      );
      final onPressed = _busy ? null : callback;
      return SizedBox(
        height: 56,
        child: primary
            ? FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: C.red,
                  foregroundColor: C.white,
                ),
                onPressed: onPressed,
                child: content,
              )
            : OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: destructive ? danger : colors.text,
                  side: BorderSide(color: colors.text.withValues(alpha: .45)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: onPressed,
                child: content,
              ),
      );
    }

    return PopScope(
      canPop: !_busy,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Route-level dragging can dismiss a busy sheet without consulting PopScope.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragEnd: (details) {
                    if (!_busy && (details.primaryVelocity ?? 0) > 0) {
                      Navigator.maybePop(context);
                    }
                  },
                  child: Center(
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 12),
                      height: 4,
                      width: 40,
                      decoration: BoxDecoration(
                        color: colors.greyDark,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
                Stack(
                  alignment: Alignment.topCenter,
                  children: [
                    Stack(
                      alignment: Alignment.bottomRight,
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(14),
                          child: DecoratedBox(
                            position: DecorationPosition.foreground,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: colors.text.withValues(alpha: .35),
                              ),
                            ),
                            child: ClubLogo(
                              name: club.name,
                              path: club.logoPath,
                              size: 96,
                            ),
                          ),
                        ),
                        if (editable)
                          IgnorePointer(
                            ignoring: _busy,
                            child: ClubLogoActions(
                              compact: true,
                              club: club,
                              onBusyChanged: (busy) =>
                                  setState(() => _busy = busy),
                              onChanged: () => Navigator.pop(context, true),
                            ),
                          ),
                      ],
                    ),
                    Align(
                      alignment: Alignment.topRight,
                      child: IconButton(
                        tooltip: context.t('close'),
                        onPressed: _busy ? null : () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  club.name,
                  textAlign: TextAlign.center,
                  style: roboto(
                    size: 22,
                    weight: FontWeight.w700,
                    color: colors.text,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 6,
                  children: [
                    Text(club.number, style: TextStyle(color: colors.grey)),
                    _ClubStatus(club),
                  ],
                ),
                Divider(height: 28, thickness: 1, color: colors.border),
                detail(
                  Icons.person_outline,
                  'first_contact',
                  club.contact1,
                  club.phone1,
                ),
                if ([
                  club.contact2,
                  club.phone2,
                ].nonNulls.any((v) => v.trim().isNotEmpty))
                  detail(
                    Icons.person_outline,
                    'second_contact',
                    club.contact2,
                    club.phone2,
                  ),
                detail(
                  Icons.event_outlined,
                  'sah_sehingga',
                  club.expiresOn == null
                      ? context.t('club_unpaid')
                      : fmtDate(context.lang, club.expiresOn!),
                ),
                if (reinstating && club.reason != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: danger.withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.t('terminate_reason'),
                          style: TextStyle(
                            color: danger,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(club.reason!),
                      ],
                    ),
                  ),
                if (_error != null)
                  Text(context.t(_error!), style: TextStyle(color: danger)),
                if (_busy) const LinearProgressIndicator(),
                if (editable || deletable) const SizedBox(height: 16),
                if (editable) ...[
                  action('edit', Icons.edit_outlined, _edit, primary: true),
                  const SizedBox(height: 12),
                  action(
                    reinstating ? 'reinstate_club' : 'terminate_club',
                    reinstating ? Icons.restore : Icons.block,
                    () => _update(reinstating),
                    destructive: !reinstating,
                  ),
                ],
                if (deletable) ...[
                  if (editable) const SizedBox(height: 12),
                  action(
                    'delete',
                    Icons.delete_outline,
                    _delete,
                    destructive: true,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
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
    this.onBusyChanged,
  });

  final Club club;
  final VoidCallback onChanged;
  final bool own, compact;
  final ValueChanged<bool>? onBusyChanged;

  @override
  State<ClubLogoActions> createState() => _ClubLogoActionsState();
}

class _ClubLogoActionsState extends State<ClubLogoActions> {
  bool _busy = false;

  Future<void> _change({required bool remove}) async {
    final repo = context.read<Session>().repo;
    setState(() => _busy = true);
    widget.onBusyChanged?.call(true);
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
      if (mounted) {
        setState(() => _busy = false);
        widget.onBusyChanged?.call(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.own && widget.club.state == 'ditamatkan') {
      return const SizedBox.shrink();
    }
    if (widget.compact) {
      return SizedBox.square(
        dimension: 48,
        child: PopupMenuButton<bool>(
          enabled: !_busy,
          tooltip: context.t('change_logo'),
          icon: const DecoratedBox(
            decoration: BoxDecoration(color: C.red, shape: BoxShape.circle),
            child: SizedBox.square(
              dimension: 32,
              child: Icon(Icons.edit, size: 17, color: C.white),
            ),
          ),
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
          Text(
            context.t(_error!),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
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
