import 'dart:math';
import 'dart:typed_data';

import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/photo_crop.dart';
import '../widgets/tournament_date_filter.dart';
import 'player_picker.dart';

// Admin screens for committee members and admins: tournaments (details,
// entries, results), gallery albums and photos, and people (roles, new
// member accounts). The database enforces the same permissions.

Repository _repo(BuildContext context) => context.read<Session>().repo;

String _err(BuildContext context, Object e) {
  if (e is AppException) {
    final base = context.tr(e.code == 'not_authorized' ? 'admin_only' : e.code);
    return e.detail == null ? base : '${base.replaceFirst(RegExp(r'\.$'), '')}: ${e.detail}';
  }
  return context.tr('error_generic');
}

/// Picks images and returns (bytes, extension) pairs, resized for upload.
Future<List<(Uint8List, String)>> _pickImages({required bool multiple}) async {
  final picker = ImagePicker();
  final files = multiple
      ? await picker.pickMultiImage(maxWidth: 1600, imageQuality: 85)
      : [?await picker.pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85)];
  return [
    for (final f in files) (await f.readAsBytes(), f.name.toLowerCase().endsWith('.png') ? 'png' : 'jpeg'),
  ];
}

Future<bool> _confirm(BuildContext context, String title, String body) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: C.surface,
      title: Text(title, style: roboto(size: 18, weight: FontWeight.w700)),
      content: Text(body, style: roboto(size: 15, color: const Color(0xFFCFCFCF))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(c.t('cancel'), style: roboto(size: 15, color: C.grey))),
        TextButton(onPressed: () => Navigator.pop(c, true), child: Text(c.t('delete'), style: roboto(size: 15, color: C.redText, weight: FontWeight.w700))),
      ],
    ),
  );
  return ok ?? false;
}

// ------------------------------------------------------------------ widgets

class _Field extends StatelessWidget {
  const _Field(this.controller, this.label, {this.keyboard, this.lines = 1, this.required = false, this.hint, this.maxLength});

  final TextEditingController controller;
  final String label;
  final TextInputType? keyboard;
  final int lines;
  final bool required;
  final String? hint;
  final int? maxLength;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboard,
        maxLines: lines,
        maxLength: maxLength,
        minLines: 1,
        cursorColor: C.red,
        style: roboto(size: 16, weight: FontWeight.w500),
        validator: required ? (v) => (v == null || v.trim().isEmpty) ? context.tr('required') : null : null,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          hintStyle: roboto(size: 14, color: C.white),
          labelStyle: roboto(size: 14, color: C.white),
          floatingLabelStyle: WidgetStateTextStyle.resolveWith(
            (s) => roboto(size: 14, color: s.contains(WidgetState.focused) ? C.redText : C.white),
          ),
          filled: true,
          fillColor: C.surface2,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: C.red, width: 1.2),
          ),
          errorStyle: roboto(size: 12.5, color: const Color(0xFFFF6B6B)),
        ),
      ),
    );
  }
}

class _DateTile extends StatelessWidget {
  const _DateTile({required this.label, required this.value, required this.onChanged, this.optional = false});

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final bool optional;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: C.surface2,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () async {
            final d = await showDatePicker(
              context: context,
              initialDate: value ?? DateTime.now(),
              firstDate: DateTime(2020),
              lastDate: DateTime(2100),
            );
            if (d != null) onChanged(d);
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
            child: Row(
              children: [
                const Icon(Icons.calendar_month_outlined, color: C.red, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: roboto(size: 13, color: C.grey)),
                      const SizedBox(height: 2),
                      Text(value == null ? context.t('not_set') : fmtDate(context.lang, value!),
                          style: roboto(size: 16, weight: FontWeight.w500)),
                    ],
                  ),
                ),
                if (optional && value != null)
                  IconButton(tooltip: context.t('clear_date'), onPressed: () => onChanged(null), icon: const Icon(Icons.close, color: C.grey, size: 20))
                else
                  const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 8),
        child: Text(text, style: roboto(size: 14, weight: FontWeight.w700, color: C.grey)),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.title, this.subtitle, required this.onTap, this.trailing});

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: C.surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(color: C.red, borderRadius: BorderRadius.circular(11)),
                  child: Icon(icon, color: C.white, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: roboto(size: 16, weight: FontWeight.w700)),
                      if (subtitle != null) ...[
                        const SizedBox(height: 3),
                        Text(subtitle!, style: roboto(size: 13.5, color: C.grey)),
                      ],
                    ],
                  ),
                ),
                trailing ?? const Icon(Icons.chevron_right_rounded, color: C.grey),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Scrollable form body with a fixed action button at the bottom.
class _FormBody extends StatelessWidget {
  const _FormBody({required this.children, required this.action, this.error});
  final List<Widget> children;
  final Widget action;
  final String? error; // shown just above the button, so it is never scrolled away

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 16), children: children)),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(error!, textAlign: TextAlign.center, style: roboto(size: 14, color: const Color(0xFFFF6B6B))),
                  ),
                action,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// --------------------------------------------------------------------- hub

class AdminHomeScreen extends StatefulWidget {
  const AdminHomeScreen({super.key});

  @override
  State<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends State<AdminHomeScreen> {
  Future<int>? _applications;
  Future<int>? _payments;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    const areas = [
      ('admin_applications', '/admin/permohonan', Icons.assignment_outlined, ['applications.review']),
      ('members_directory', '/admin/ahli', Icons.people_outline, ['members.view']),
      ('positions', '/admin/jawatan', Icons.badge_outlined, ['positions.assign']),
      ('treasury', '/admin/kewangan', Icons.payments_outlined, ['payments.view']),
      ('admin_tournaments', '/admin/kejohanan', Icons.emoji_events_outlined, ['tournaments.manage', 'results.enter', 'results.publish']),
      ('admin_gallery', '/admin/galeri', Icons.photo_library_outlined, ['gallery.upload', 'gallery.delete']),
      ('ranking_points', '/admin/mata', Icons.leaderboard_outlined, ['rankings.adjust']),
      ('audit_log', '/admin/log', Icons.history, ['audit.read']),
    ];
    if (session.allows('applications.review')) {
      _applications ??= session.repo.pendingApplications().then((items) => items.length);
    }
    if (session.allows('payments.view')) {
      _payments ??= session.repo.paymentQueue('pending').then((items) => items.length);
    }
    return InnerScaffold(
      title: context.t('admin_title'),
      body: LayoutBuilder(
        builder: (context, constraints) {
          const gap = 8.0;
          const padding = 16.0;
          final columns = (constraints.maxWidth / 170).floor().clamp(1, 4);
          final width = (constraints.maxWidth - padding * 2 - gap * (columns - 1)) / columns;
          return ListView(
            padding: Ui.pagePadding,
            children: [
              Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final (label, route, icon, permissions) in areas)
                    if (permissions.any(session.allows))
                      SizedBox(
                        width: width,
                        child: BbsaTile(
                          icon: icon,
                          label: context.t(label),
                          badge: switch (label) {
                            'admin_applications' => _PendingBadge(count: _applications!),
                            'treasury' => _PendingBadge(count: _payments!),
                            _ => null,
                          },
                          onTap: () async {
                            await context.push(route);
                            if (mounted) {
                              setState(() {
                                if (label == 'admin_applications') _applications = null;
                                if (label == 'treasury') _payments = null;
                              });
                            }
                          },
                        ),
                      ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PendingBadge extends StatelessWidget {
  const _PendingBadge({required this.count});
  final Future<int> count;

  @override
  Widget build(BuildContext context) => FutureBuilder<int>(
    future: count,
    builder: (context, snapshot) {
      final total = snapshot.data ?? 0;
      if (total == 0) return const SizedBox.shrink();
      return Semantics(
        label: context.t('pending_count', {'n': total}),
        excludeSemantics: true,
        child: Badge(
          backgroundColor: C.red,
          textColor: C.white,
          label: Text(total > 99 ? '99+' : '$total'),
        ),
      );
    },
  );
}

class AdminApplicationsScreen extends StatelessWidget {
  const AdminApplicationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = _repo(context);
    return InnerScaffold(
      title: context.t('admin_applications'),
      body: AsyncView<List<PendingApplication>>(
        load: repo.pendingApplications,
        builder: (context, applications, reload) => RefreshIndicator(
          onRefresh: () async => reload(),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              if (applications.isEmpty)
                MessageView(icon: Icons.inbox_outlined, text: context.t('no_pending_applications')),
              for (final application in applications)
                _Tile(
                  icon: Icons.assignment_ind_outlined,
                  title: application.fullName,
                  subtitle: fmtDate(context.lang, application.submittedAt.toLocal()),
                  onTap: () async {
                    final message = await showDialog<String>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => _ApplicationReview(application: application, repo: repo),
                    );
                    if (!context.mounted || message == null) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(message), duration: const Duration(seconds: 10)),
                    );
                    reload();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ApplicationReview extends StatefulWidget {
  const _ApplicationReview({required this.application, required this.repo});

  final PendingApplication application;
  final Repository repo;

  @override
  State<_ApplicationReview> createState() => _ApplicationReviewState();
}

class _ApplicationReviewState extends State<_ApplicationReview> {
  final _category = TextEditingController();
  final _note = TextEditingController();
  bool? _approve;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _category.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final String message;
      if (_approve == true) {
        final approval = await widget.repo.approveApplication(
          widget.application.id,
          category: _category.text,
        );
        if (!mounted) return;
        message = context.tr(
          approval.emailSent ? 'application_approved_notice' : 'application_email_warning',
          {'no': approval.memberNo},
        );
      } else {
        await widget.repo.rejectApplication(widget.application.id, note: _note.text);
        if (!mounted) return;
        message = context.tr('application_rejected_notice');
      }
      Navigator.pop(context, message);
    } on AppException catch (e) {
      if (!mounted) return;
      final message = _err(context, e);
      if (e.code == 'application_not_pending' || e.code == 'application_not_found') {
        Navigator.pop(context, message);
      } else {
        setState(() => _error = message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final application = widget.application;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(application.fullName),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${context.t('f_ic')} • ${application.icNo}'),
            Text(application.phone),
            Text(application.email),
            Text(context.t(application.gender == 'L' ? 'lelaki' : 'wanita')),
            Text(application.category),
            if (_approve != null) const SizedBox(height: 16),
            if (_approve == true) ...[
              _Field(_category, context.t('application_category_optional'), hint: application.category),
            ],
            if (_approve == false)
              _Field(_note, context.t('application_note_optional'), lines: 4, maxLength: 500),
            if (_error case final error?) Text(error, style: roboto(size: 14, color: C.redText)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: Text(context.t('cancel')),
          ),
          if (_approve == null) ...[
            TextButton(onPressed: () => setState(() => _approve = false), child: Text(context.t('application_reject'))),
            FilledButton(onPressed: () => setState(() => _approve = true), child: Text(context.t('application_approve'))),
          ] else
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: Text(context.t(
                _busy ? 'application_saving' : (_approve! ? 'application_approve' : 'application_reject'),
              )),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------- tournaments

class AdminTournamentsScreen extends StatefulWidget {
  const AdminTournamentsScreen({super.key});
  @override
  State<AdminTournamentsScreen> createState() => _AdminTournamentsScreenState();
}

class _AdminTournamentsScreenState extends State<AdminTournamentsScreen> {
  final _filters = [const TournamentDates(), const TournamentDates()];
  int _tab = 0;
  int _version = 0;

  Future<void> _open(String route) async {
    await context.push(route);
    if (mounted) setState(() => _version++);
  }

  @override
  Widget build(BuildContext context) {
    final repo = _repo(context);
    final manageTournaments = context.watch<Session>().allows('tournaments.manage');
    final tab = _tab;
    final dates = _filters[tab];
    return InnerScaffold(
      title: context.t('admin_tournaments'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: PillTabs(
              labels: [context.t('akan_datang'), context.t('telah_selesai')],
              index: _tab,
              height: 46,
              fontSize: 15.5,
              onChanged: (i) => setState(() => _tab = i),
            ),
          ),
          TournamentDateFilter(
            value: dates,
            onChanged: (value) => setState(() => _filters[tab] = value),
          ),
          Expanded(
            child: AsyncView<List<Tournament>>(
              key: ValueKey((tab, _version, dates)),
              load: () => repo.adminTournaments(completed: tab == 1, from: dates.range?.start, to: dates.range?.end),
              isEmpty: (l) => l.isEmpty,
              emptyKey: 'no_events',
              builder: (context, list, _) => ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  for (final t in list)
                    _Tile(
                      icon: Icons.emoji_events_outlined,
                      title: t.title,
                      subtitle: '${fmtRange(context.lang, t.startsOn, t.endsOn)} · '
                          '${context.t('entries_count', {'n': t.entries})}'
                          '${t.completed ? ' · ${context.t(t.resultsPublished ? 'results_published' : 'results_draft')}' : ''}',
                      onTap: () => _open('/admin/kejohanan/${t.id}${manageTournaments ? '' : '/keputusan'}'),
                    ),
                ],
              ),
            ),
          ),
          if (manageTournaments) SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: RedButton(label: context.t('add_tournament'), onPressed: () => _open('/admin/kejohanan/baru')),
            ),
          ),
        ],
      ),
    );
  }
}

class TournamentEditorScreen extends StatefulWidget {
  const TournamentEditorScreen({super.key, this.id});
  final String? id; // null = new tournament
  @override
  State<TournamentEditorScreen> createState() => _TournamentEditorScreenState();
}

class _TournamentEditorScreenState extends State<TournamentEditorScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _venue = TextEditingController();
  final _venueShort = TextEditingController();
  final _desc = TextEditingController();
  final _teamSize = TextEditingController(text: '2');
  final _capacity = TextEditingController();
  DateTime? _start;
  DateTime? _end;
  DateTime? _closes;
  String _format = 'individu';
  String _gender = 'any';
  bool _activeOnly = true;
  bool _completed = false;
  String? _imageUrl;
  int _entries = 0;
  bool _loading = true;
  bool _busy = false;
  bool _uploading = false;
  String? _error;
  String? _loadError;

  bool get _isNew => widget.id == null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_isNew) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final repo = _repo(context);
      final t = await repo.tournament(widget.id!);
      final entries = await repo.tournamentEntries(widget.id!);
      if (!mounted) return;
      _title.text = t.title;
      _venue.text = t.venue;
      _venueShort.text = t.venueShort;
      _desc.text = t.description;
      _teamSize.text = '${t.teamSize}';
      _capacity.text = t.capacity?.toString() ?? '';
      _start = t.startsOn;
      _end = t.endsOn;
      _closes = t.registrationCloses?.toLocal();
      _format = t.format;
      _gender = t.gender;
      _activeOnly = t.activeMemberOnly;
      _completed = t.completed;
      _imageUrl = t.imageUrl;
      _entries = entries.length;
    } catch (error) {
      if (mounted) _loadError = appErrorMessage(context, error);
    }
    if (mounted) setState(() => _loading = false);
  }

  /// Results publishing can change the status and entry count: reload after.
  Future<void> _openAndReload(String route) async {
    await context.push(route);
    if (!mounted) return;
    await _load();
  }

  Future<void> _pickImage() async {
    setState(() => _uploading = true);
    try {
      final picked = await _pickImages(multiple: false);
      if (picked.isEmpty || !mounted) return;
      final (bytes, ext) = picked.first;
      final cropped = await cropPhoto(context, bytes);
      if (cropped == null || !mounted) return;
      final url = await _repo(context).uploadImage(
        cropped,
        identical(cropped, bytes) ? ext : 'jpeg',
        'tournaments',
      );
      if (mounted) setState(() => _imageUrl = url);
    } catch (e) {
      if (mounted) showSnack(context, _err(context, e));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_start == null || _end == null) {
      setState(() => _error = context.tr('dates_required'));
      return;
    }
    if (_end!.isBefore(_start!)) {
      setState(() => _error = context.tr('dates_order'));
      return;
    }
    final teamSize = _format == 'individu' ? 1 : (int.tryParse(_teamSize.text.trim()) ?? 0);
    if (teamSize < 1 || teamSize > 6) {
      setState(() => _error = context.tr('team_size_range'));
      return;
    }
    final cap = _capacity.text.trim().isEmpty ? null : int.tryParse(_capacity.text.trim());
    if (_capacity.text.trim().isNotEmpty && (cap == null || cap < 1)) {
      setState(() => _error = context.tr('capacity_invalid'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final closes = _closes == null ? null : DateTime(_closes!.year, _closes!.month, _closes!.day, 23, 59, 59);
    try {
      await _repo(context).saveTournament(widget.id, {
        'title': _title.text.trim(),
        'venue': _venue.text.trim(),
        'venue_short': _venueShort.text.trim().isEmpty ? _venue.text.trim() : _venueShort.text.trim(),
        'description': _desc.text.trim(),
        'starts_on': _day(_start!),
        'ends_on': _day(_end!),
        'format': _format,
        'team_size': teamSize,
        'capacity': cap,
        'gender': _gender,
        'active_member_only': _activeOnly,
        'registration_closes': closes?.toUtc().toIso8601String(),
        'status': _completed ? 'completed' : 'upcoming',
        'image_url': _imageUrl,
      });
      if (mounted) {
        showSnack(context, context.tr('saved'));
        context.pop();
      }
    } catch (e) {
      if (mounted) setState(() => _error = _err(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    if (!await _confirm(context, context.tr('delete_tournament'), context.tr('delete_tournament_body'))) return;
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await _repo(context).deleteTournament(widget.id!);
      if (mounted) {
        showSnack(context, context.tr('deleted'));
        context.pop();
      }
    } catch (e) {
      if (mounted) setState(() => _error = _err(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return InnerScaffold(
      title: context.t(_isNew ? 'add_tournament' : 'edit_tournament'),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
          ? MessageView(
              icon: Icons.error_outline,
              text: _loadError!,
              actionLabel: context.t('retry'),
              onAction: _load,
            )
          : Form(
              key: _form,
              child: _FormBody(
                error: _error,
                action: RedButton(label: context.t('save'), onPressed: _save, loading: _busy),
                children: [
                  _ImagePickerBox(url: _imageUrl, uploading: _uploading, onPick: _pickImage, onClear: () => setState(() => _imageUrl = null)),
                  const SizedBox(height: 14),
                  _Field(_title, context.t('f_title'), required: true),
                  _Field(_venue, context.t('f_venue'), required: true),
                  _Field(_venueShort, context.t('f_venue_short'), hint: context.t('f_venue_short_hint')),
                  _DateTile(label: context.t('f_starts'), value: _start, onChanged: (d) => setState(() => _start = d)),
                  _DateTile(label: context.t('f_ends'), value: _end, onChanged: (d) => setState(() => _end = d)),
                  _Field(_desc, context.t('f_description'), lines: 5),
                  _Label(context.t('f_format')),
                  PillTabs(
                    labels: [context.t('format_individu'), context.t('format_team')],
                    index: _format == 'individu' ? 0 : 1,
                    height: 44,
                    fontSize: 15,
                    onChanged: (i) => setState(() => _format = i == 0 ? 'individu' : 'beregu'),
                  ),
                  const SizedBox(height: 12),
                  if (_format == 'beregu') _Field(_teamSize, context.t('f_team_size'), keyboard: TextInputType.number),
                  _Field(_capacity, context.t('f_capacity'), keyboard: TextInputType.number, hint: context.t('capacity_hint')),
                  _Label(context.t('f_eligibility')),
                  PillTabs(
                    labels: [context.t('elig_all'), context.t('lelaki'), context.t('wanita')],
                    index: switch (_gender) { 'L' => 1, 'W' => 2, _ => 0 },
                    height: 44,
                    fontSize: 15,
                    onChanged: (i) => setState(() => _gender = const ['any', 'L', 'W'][i]),
                  ),
                  const SizedBox(height: 4),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: C.red,
                    value: _activeOnly,
                    onChanged: (v) => setState(() => _activeOnly = v),
                    title: Text(context.t('f_active_only'), style: roboto(size: 15.5)),
                  ),
                  _DateTile(
                    label: context.t('f_reg_closes'),
                    value: _closes,
                    optional: true,
                    onChanged: (d) => setState(() => _closes = d),
                  ),
                  _Label(context.t('f_status')),
                  PillTabs(
                    labels: [context.t('akan_datang'), context.t('telah_selesai')],
                    index: _completed ? 1 : 0,
                    height: 44,
                    fontSize: 15,
                    onChanged: (i) => setState(() => _completed = i == 1),
                  ),
                  if (!_isNew) ...[
                    const SizedBox(height: 18),
                    _Tile(
                      icon: Icons.groups_rounded,
                      title: context.t('entries_title'),
                      subtitle: context.t('entries_count', {'n': _entries}),
                      onTap: () => _openAndReload('/admin/kejohanan/${widget.id}/penyertaan'),
                    ),
                    if (context.watch<Session>().allows('results.enter') || context.watch<Session>().allows('results.publish'))
                    _Tile(
                      icon: Icons.leaderboard_rounded,
                      title: context.t('results_title'),
                      subtitle: context.t('results_sub'),
                      onTap: () => _openAndReload('/admin/kejohanan/${widget.id}/keputusan'),
                    ),
                    TextButton.icon(
                      onPressed: _busy ? null : _delete,
                      icon: const Icon(Icons.delete_outline, color: C.red),
                      label: Text(context.t('delete_tournament'), style: roboto(size: 15, color: C.redText, weight: FontWeight.w600)),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

class _ImagePickerBox extends StatelessWidget {
  const _ImagePickerBox({required this.url, required this.uploading, required this.onPick, required this.onClear});

  final String? url;
  final bool uploading;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: C.surface2,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: uploading ? null : onPick,
        child: SizedBox(
          height: 170,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (url != null)
                BbsaImage(url)
              else
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.add_photo_alternate_outlined, color: C.grey, size: 40),
                    const SizedBox(height: 8),
                    Text(context.t('add_poster'), style: roboto(size: 14, color: C.grey)),
                  ],
                ),
              if (uploading) Container(color: const Color(0x99000000), child: const Center(child: CircularProgressIndicator())),
              if (url != null && !uploading)
                Positioned(
                  top: 6,
                  right: 6,
                  child: IconButton.filled(
                    style: IconButton.styleFrom(backgroundColor: const Color(0xAA000000)),
                    onPressed: onClear,
                    icon: const Icon(Icons.close, color: C.white, size: 20),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class TournamentEntriesScreen extends StatelessWidget {
  const TournamentEntriesScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final repo = _repo(context);
    return InnerScaffold(
      title: context.t('entries_title'),
      body: AsyncView<List<EntryRow>>(
        load: () => repo.tournamentEntries(id),
        isEmpty: (l) => l.isEmpty,
        emptyKey: 'no_entries',
        builder: (context, list, _) => ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final e = list[i];
            return Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(14)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 30, child: Text('${i + 1}.', style: roboto(size: 16, weight: FontWeight.w700, color: C.redText))),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (e.teamName != null) Text(e.teamName!, style: roboto(size: 16, weight: FontWeight.w700)),
                        for (final p in e.players) Text(p, style: roboto(size: 14.5, color: const Color(0xFFD6D6D6))),
                        if (e.status != 'confirmed') Text(e.status, style: roboto(size: 13, color: C.amber)),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class ResultsEditorScreen extends StatefulWidget {
  const ResultsEditorScreen({super.key, required this.id});
  final String id;
  @override
  State<ResultsEditorScreen> createState() => _ResultsEditorScreenState();
}

class _RowCtl {
  _RowCtl(ResultRow r)
      : pos = TextEditingController(text: '${r.position}'),
        label = TextEditingController(text: r.label),
        members = TextEditingController(text: r.memberNos.join(', ')),
        unresolvedMemberIds = r.unresolvedMemberIds,
        memberIdsByNo = r.memberIdsByNo;
  final Map<String, String> memberIdsByNo;
  final List<String> unresolvedMemberIds;

  void dispose() {
    pos.dispose();
    label.dispose();
    members.dispose();
  }
  final TextEditingController pos;
  final TextEditingController label;
  final TextEditingController members;
}

class _ResultsEditorScreenState extends State<ResultsEditorScreen> {
  final _rows = <_RowCtl>[];
  bool _publish = false;
  bool _wasPublished = false;
  bool _loaded = false;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String _title = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = _repo(context);
      final t = await repo.tournament(widget.id);
      final rows = await repo.adminResults(widget.id);
      if (!mounted) return;
      _title = t.title;
      _publish = _wasPublished = t.resultsPublished;
      _loaded = true;
      _rows.addAll(rows.map(_RowCtl.new));
      if (_rows.isEmpty) {
        for (var p = 1; p <= 3; p++) {
          _rows.add(_RowCtl(ResultRow(position: p, label: '')));
        }
      }
    } catch (error) {
      if (mounted) _error = appErrorMessage(context, error);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pickPlayer(_RowCtl row) async {
    final repo = _repo(context);
    final player = await showDialog<PlayerSearchResult>(
      context: context,
      builder: (_) => PlayerPicker(repo: repo),
    );
    if (!mounted || player == null || !_rows.contains(row)) return;
    final text = row.members.text.trim();
    final numbers = text.split(RegExp(r'[,\s]+'));
    if (numbers.any((number) => number.toUpperCase() == player.memberNo.toUpperCase())) return;
    row.members.text = text.isEmpty ? player.memberNo : '$text, ${player.memberNo}';
  }

  Future<void> _save() async {
    final rows = <ResultRow>[];
    for (final r in _rows) {
      final label = r.label.text.trim();
      if (label.isEmpty && r.members.text.trim().isEmpty && r.unresolvedMemberIds.isEmpty) continue;
      final pos = int.tryParse(r.pos.text.trim());
      if (pos == null || pos < 1 || pos > 64) {
        setState(() => _error = context.tr('result_bad_position'));
        return;
      }
      rows.add(ResultRow(
        position: pos,
        label: label,
        unresolvedMemberIds: r.unresolvedMemberIds,
        memberIdsByNo: r.memberIdsByNo,
        memberNos: r.members.text.split(RegExp(r'[,\s]+')).where((s) => s.isNotEmpty).toList(),
      ));
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = context.read<Session>();
      final publish = _publish != _wasPublished && session.allows('results.publish') ? _publish : null;
      if (session.allows('results.enter')) {
        await session.repo.saveResults(widget.id, rows, publish: publish);
      } else if (publish != null) {
        await session.repo.setResultsPublished(widget.id, publish);
      }
      if (mounted) {
        showSnack(context, context.tr(_publish ? 'results_saved_published' : 'saved'));
        context.pop();
      }
    } catch (e) {
      if (mounted) setState(() => _error = _err(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final publish = session.allows('results.publish');
    final edit = session.allows('results.enter') && (!_wasPublished || publish);
    return InnerScaffold(
      title: context.t('results_title'),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : !_loaded
          ? MessageView(
              icon: Icons.error_outline,
              text: _error ?? context.t('error_generic'),
              actionLabel: context.t('retry'),
              onAction: _load,
            )
          : _FormBody(
              error: _error,
              action: RedButton(label: context.t('save'), onPressed: _loaded && (edit || (publish && _publish != _wasPublished)) ? _save : null, loading: _busy),
              children: [
                Text(_title, style: roboto(size: 17, weight: FontWeight.w700)),
                const SizedBox(height: 6),
                if (edit) Text(context.t('results_help'), style: roboto(size: 13.5, color: C.grey, height: 1.4)),
                const SizedBox(height: 14),
                if (edit) for (var i = 0; i < _rows.length; i++)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.fromLTRB(12, 12, 4, 0),
                    decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(14)),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 64, child: _Field(_rows[i].pos, context.t('f_position'), keyboard: TextInputType.number)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            children: [
                              _Field(_rows[i].label, context.t('f_result_label')),
                              _Field(_rows[i].members, context.t('f_result_members'), hint: 'BBSA-0001, BBSA-0002'),
                              TextButton.icon(
                                icon: const Icon(Icons.search),
                                label: Text(context.t('search_players')),
                                onPressed: _busy ? null : () => _pickPlayer(_rows[i]),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => setState(() => _rows.removeAt(i).dispose()),
                          icon: const Icon(Icons.remove_circle_outline, color: C.grey),
                        ),
                      ],
                    ),
                  ),
                if (edit) OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: C.white,
                    side: const BorderSide(color: C.border),
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => setState(() => _rows.add(_RowCtl(ResultRow(position: _rows.length + 1, label: '')))),
                  icon: const Icon(Icons.add),
                  label: Text(context.t('add_place'), style: roboto(size: 15, weight: FontWeight.w600)),
                ),
                const SizedBox(height: 8),
                if (publish) SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: C.red,
                  value: _publish,
                  onChanged: (v) => setState(() => _publish = v),
                  title: Text(context.t('publish_results'), style: roboto(size: 15.5, weight: FontWeight.w600)),
                  subtitle: Text(context.t('publish_results_sub'), style: roboto(size: 13, color: C.grey)),
                ),
              ],
            ),
    );
  }
}

// ----------------------------------------------------------------- gallery

Future<(String, DateTime?)?> _albumDialog(BuildContext context, {String title = '', DateTime? date}) {
  final ctl = TextEditingController(text: title);
  var picked = date;
  return showDialog<(String, DateTime?)>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) => AlertDialog(
        backgroundColor: C.surface,
        title: Text(c.t(title.isEmpty ? 'add_album' : 'edit_album'), style: roboto(size: 18, weight: FontWeight.w700)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Field(ctl, c.t('f_album_title')),
            _DateTile(label: c.t('f_album_date'), value: picked, optional: true, onChanged: (d) => setLocal(() => picked = d)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(c.t('cancel'), style: roboto(size: 15, color: C.grey))),
          TextButton(
            onPressed: () {
              if (ctl.text.trim().isEmpty) return;
              Navigator.pop(c, (ctl.text.trim(), picked));
            },
            child: Text(c.t('save'), style: roboto(size: 15, color: C.redText, weight: FontWeight.w700)),
          ),
        ],
      ),
    ),
  );
}

class AdminGalleryScreen extends StatefulWidget {
  const AdminGalleryScreen({super.key});
  @override
  State<AdminGalleryScreen> createState() => _AdminGalleryScreenState();
}

class _AdminGalleryScreenState extends State<AdminGalleryScreen> {
  int _version = 0;

  Future<void> _add() async {
    final r = await _albumDialog(context);
    if (r == null || !mounted) return;
    try {
      final id = await _repo(context).saveAlbum(null, title: r.$1, date: r.$2);
      if (!mounted) return;
      await context.push('/admin/galeri/$id');
    } catch (e) {
      if (mounted) showSnack(context, _err(context, e));
    }
    if (mounted) setState(() => _version++);
  }

  @override
  Widget build(BuildContext context) {
    final repo = _repo(context);
    final upload = context.watch<Session>().allows('gallery.upload');
    return InnerScaffold(
      title: context.t('admin_gallery'),
      body: Column(
        children: [
          Expanded(
            child: AsyncView<List<Album>>(
              key: ValueKey(_version),
              load: repo.albums,
              isEmpty: (l) => l.isEmpty,
              emptyKey: 'no_albums',
              builder: (context, list, _) => ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  for (final a in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Material(
                        color: C.surface,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () async {
                            await context.push('/admin/galeri/${a.id}');
                            if (mounted) setState(() => _version++);
                          },
                          child: Row(
                            children: [
                              SizedBox(width: 86, height: 74, child: BbsaImage(a.coverUrl)),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(a.title, style: roboto(size: 16, weight: FontWeight.w700)),
                                    const SizedBox(height: 3),
                                    Text(
                                      [if (a.date != null) fmtDate(context.lang, a.date!), context.t('photos_count', {'n': a.count})].join(' · '),
                                      style: roboto(size: 13.5, color: C.grey),
                                    ),
                                  ],
                                ),
                              ),
                              const Padding(padding: EdgeInsets.only(right: 10), child: Icon(Icons.chevron_right_rounded, color: C.grey)),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (upload) SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: RedButton(label: context.t('add_album'), onPressed: _add),
            ),
          ),
        ],
      ),
    );
  }
}

class AdminAlbumScreen extends StatefulWidget {
  const AdminAlbumScreen({super.key, required this.id});
  final String id;
  @override
  State<AdminAlbumScreen> createState() => _AdminAlbumScreenState();
}

class _AdminAlbumScreenState extends State<AdminAlbumScreen> {
  Album? _album;
  List<AdminPhoto> _photos = [];
  bool _loading = true;
  String? _progress; // "2 / 5" while uploading
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final repo = _repo(context);
      final albums = await repo.albums();
      _album = albums.where((a) => a.id == widget.id).firstOrNull;
      _photos = await repo.adminPhotos(widget.id);
      if (mounted) _error = _album == null ? context.tr('empty') : null;
    } on AppException catch (e) {
      if (mounted) _error = context.tr(e.code);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _addPhotos() async {
    final picked = await _pickImages(multiple: true);
    if (picked.isEmpty || !mounted) return;
    final repo = _repo(context);
    final paths = <String>[];
    Object? uploadError;
    try {
      for (var i = 0; i < picked.length; i++) {
        if (mounted) setState(() => _progress = '${i + 1} / ${picked.length}');
        final (bytes, ext) = picked[i];
        paths.add(await repo.uploadAlbumPhoto(widget.id, bytes, ext));
      }
    } catch (e) {
      uploadError = e;
    }
    try {
      await repo.addPhotos(widget.id, paths);
      if (mounted) {
        showSnack(context, uploadError == null
            ? context.tr('photos_added', {'n': paths.length})
            : _err(context, uploadError));
      }
    } catch (e) {
      if (mounted) showSnack(context, _err(context, e));
    } finally {
      if (mounted) {
        setState(() => _progress = null);
        await _load();
      }
    }
  }

  Future<void> _photoMenu(AdminPhoto p) async {
    final session = context.read<Session>();
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.surface,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (session.allows('gallery.upload')) ListTile(
              leading: const Icon(Icons.image_outlined, color: C.white),
              title: Text(c.t('set_cover'), style: roboto(size: 16)),
              onTap: () => Navigator.pop(c, 'cover'),
            ),
            if (session.allows('gallery.delete')) ListTile(
              leading: const Icon(Icons.delete_outline, color: C.red),
              title: Text(c.t('delete_photo'), style: roboto(size: 16, color: C.redText)),
              onTap: () => Navigator.pop(c, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted || _album == null) return;
    final repo = _repo(context);
    try {
      if (choice == 'cover') {
        await repo.saveAlbum(widget.id, title: _album!.title, date: _album!.date, coverUrl: p.path);
        if (mounted) showSnack(context, context.tr('cover_set'));
      } else {
        await repo.deletePhoto(p);
        if (mounted) showSnack(context, context.tr('deleted'));
      }
    } catch (e) {
      if (mounted) showSnack(context, _err(context, e));
    }
    await _load();
  }

  Future<void> _edit() async {
    final a = _album;
    if (a == null) return;
    final r = await _albumDialog(context, title: a.title, date: a.date);
    if (r == null || !mounted) return;
    try {
      await _repo(context).saveAlbum(a.id, title: r.$1, date: r.$2, coverUrl: a.coverPath);
    } catch (e) {
      if (mounted) showSnack(context, _err(context, e));
    }
    await _load();
  }

  Future<void> _delete() async {
    if (!await _confirm(context, context.tr('delete_album'), context.tr('delete_album_body'))) return;
    if (!mounted) return;
    try {
      await _repo(context).deleteAlbum(widget.id);
      if (mounted) {
        showSnack(context, context.tr('deleted'));
        context.pop();
      }
    } catch (e) {
      if (mounted) showSnack(context, _err(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = _album;
    final session = context.watch<Session>();
    return InnerScaffold(
      title: a?.title ?? context.t('admin_gallery'),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : a == null
              ? MessageView(icon: Icons.photo_library_outlined, text: _error ?? context.t('empty'))
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 8, 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              [if (a.date != null) fmtDate(context.lang, a.date!), context.t('photos_count', {'n': _photos.length})].join(' · '),
                              style: roboto(size: 14, color: C.grey),
                            ),
                          ),
                          if (session.allows('gallery.upload')) IconButton(tooltip: context.t('edit'), onPressed: _edit, icon: const Icon(Icons.edit_outlined, color: C.white)),
                          if (session.allows('gallery.delete')) IconButton(tooltip: context.t('delete'), onPressed: _delete, icon: const Icon(Icons.delete_outline, color: C.red)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _photos.isEmpty
                          ? MessageView(icon: Icons.add_photo_alternate_outlined, text: context.t('no_photos'))
                          : GridView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                mainAxisSpacing: 6,
                                crossAxisSpacing: 6,
                              ),
                              itemCount: _photos.length,
                              itemBuilder: (context, i) {
                                final p = _photos[i];
                                return GestureDetector(
                                  onTap: () => _photoMenu(p),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        BbsaImage(p.url),
                                        if (p.path == a.coverPath)
                                          Positioned(
                                            left: 4,
                                            bottom: 4,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(color: C.red, borderRadius: BorderRadius.circular(6)),
                                              child: Text(context.t('cover'), style: roboto(size: 11, weight: FontWeight.w700)),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                    if (session.allows('gallery.upload')) SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        child: RedButton(
                          label: _progress == null ? context.t('add_photos') : context.t('uploading', {'p': _progress!}),
                          loading: false,
                          onPressed: _progress == null ? _addPhotos : null,
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}

// ------------------------------------------------------------------ people

const _roles = ['admin', 'committee', 'official', 'member'];

class AdminPeopleScreen extends StatefulWidget {
  const AdminPeopleScreen({super.key});
  @override
  State<AdminPeopleScreen> createState() => _AdminPeopleScreenState();
}

class _AdminPeopleScreenState extends State<AdminPeopleScreen> {
  int _version = 0;

  Future<void> _changeRole({String memberNo = '', String? current}) async {
    final no = TextEditingController(text: memberNo);
    var role = current ?? 'official';
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setLocal) => AlertDialog(
          backgroundColor: C.surface,
          title: Text(c.t(memberNo.isEmpty ? 'add_staff' : 'change_role'), style: roboto(size: 18, weight: FontWeight.w700)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (memberNo.isEmpty) _Field(no, c.t('f_member_no'), hint: 'BBSA-0002') else Text(memberNo, style: roboto(size: 16, weight: FontWeight.w700)),
              const SizedBox(height: 4),
              RadioGroup<String>(
                groupValue: role,
                onChanged: (v) => setLocal(() => role = v!),
                child: Column(
                  children: [
                    for (final r in _roles)
                      RadioListTile<String>(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        activeColor: C.red,
                        value: r,
                        title: Text(c.t('role_$r'), style: roboto(size: 15)),
                        subtitle: Text(c.t('role_${r}_desc'), style: roboto(size: 12.5, color: C.grey)),
                      ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(c.t('cancel'), style: roboto(size: 15, color: C.grey))),
            TextButton(
              onPressed: () {
                if (no.text.trim().isEmpty) return;
                Navigator.pop(c, (no.text.trim(), role));
              },
              child: Text(c.t('save'), style: roboto(size: 15, color: C.redText, weight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
    no.dispose();
    if (result == null || !mounted) return;
    try {
      final session = context.read<Session>();
      final s = await session.repo.setRole(result.$1, result.$2);
      await session.refreshAccess();
      if (mounted) showSnack(context, context.tr('role_set', {'name': s.fullName, 'role': context.tr('role_${s.role}')}));
    } catch (e) {
      if (mounted) showSnack(context, _err(context, e));
    }
    if (mounted) setState(() => _version++);
  }

  @override
  Widget build(BuildContext context) {
    final repo = _repo(context);
    final session = context.watch<Session>();
    final canAssign = session.allows('positions.assign');
    return InnerScaffold(
      title: context.t('roles'),
      body: Column(
        children: [
          Expanded(
            child: AsyncView<List<StaffMember>>(
              key: ValueKey(_version),
              load: repo.staff,
              builder: (context, list, _) => ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  if (!canAssign)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(context.t('roles_admin_only'), style: roboto(size: 13.5, color: C.amber)),
                    ),
                  for (final s in [...list]..sort((a, b) => _roles.indexOf(a.role).compareTo(_roles.indexOf(b.role))))
                    _Tile(
                      icon: switch (s.role) {
                        'admin' => Icons.admin_panel_settings_rounded,
                        'committee' => Icons.groups_rounded,
                        _ => Icons.qr_code_scanner_rounded,
                      },
                      title: s.fullName,
                      subtitle: '${s.memberNo} · ${context.t('role_${s.role}')}',
                      onTap: canAssign ? () => _changeRole(memberNo: s.memberNo, current: s.role) : null,
                      trailing: canAssign ? const Icon(Icons.edit_outlined, color: C.grey, size: 20) : const SizedBox(),
                    ),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(
                children: [
                  if (canAssign) ...[
                    RedButton(label: context.t('add_staff'), onPressed: () => _changeRole()),
                    const SizedBox(height: 10),
                  ],
                  if (session.allows('members.create')) OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: C.white,
                      side: const BorderSide(color: C.border),
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () async {
                      await context.push('/admin/ahli/baru');
                      if (mounted) setState(() => _version++);
                    },
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: Text(context.t('new_member'), style: roboto(size: 16, weight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class NewMemberScreen extends StatefulWidget {
  const NewMemberScreen({super.key});
  @override
  State<NewMemberScreen> createState() => _NewMemberScreenState();
}

class _NewMemberScreenState extends State<NewMemberScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _category = TextEditingController(text: 'Ahli Biasa');
  final _password = TextEditingController(text: _tempPassword());
  String _gender = 'L';
  String _role = 'member';
  String? _position;
  DateTime? _expires = DateTime(DateTime.now().year, 12, 31);
  bool _busy = false;
  String? _error;

  static String _tempPassword() {
    const chars = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    return List.generate(10, (_) => chars[r.nextInt(chars.length)]).join();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _category.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_password.text.length < 8) {
      setState(() => _error = context.tr('password_short'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final session = context.read<Session>();
    final canAssign = session.allows('positions.assign');
    final input = NewMemberInput(
      fullName: _name.text.trim(),
      phone: _phone.text.trim(),
      email: _email.text.trim(),
      gender: _gender,
      category: _category.text.trim(),
      role: session.member?.role == 'admin' && canAssign ? _role : 'member',
      position: canAssign ? _position : null,
      expiresOn: _expires,
      password: _password.text,
    );
    try {
      final s = await session.repo.createMember(input);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: C.surface,
          title: Text(
            c.t('member_created'),
            style: roboto(size: 18, weight: FontWeight.w700),
          ),
          content: SelectableText(
            c.t('member_created_body', {
              'no': s.memberNo,
              'name': s.fullName,
              'position': c.t(_positionLabel(s.position)),
              'phone': input.phone,
              'pw': input.password,
            }),
            style: roboto(size: 15, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(c.t('done'), style: roboto(size: 15, color: C.redText)),
            ),
          ],
        ),
      );
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = switch (e) {
            AppException(code: 'position_taken', detail: final String holder) =>
              context.tr('member_position_taken', {'holder': holder}),
            AppException(code: 'position_taken') => context.tr(
              'member_position_unavailable',
            ),
            _ => _err(context, e),
          },
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final canAssign = session.allows('positions.assign');
    return InnerScaffold(
      title: context.t('new_member'),
      body: Form(
        key: _form,
        child: _FormBody(
          error: _error,
          action: RedButton(
            label: context.t('create_member'),
            onPressed: _save,
            loading: _busy,
          ),
          children: [
            _Field(_name, context.t('f_full_name'), required: true),
            _Field(
              _phone,
              context.t('f_phone'),
              keyboard: TextInputType.phone,
              required: true,
              hint: '0123456789',
            ),
            _Field(
              _email,
              context.t('f_email'),
              keyboard: TextInputType.emailAddress,
              required: true,
            ),
            _Label(context.t('f_gender')),
            PillTabs(
              labels: [context.t('lelaki'), context.t('wanita')],
              index: _gender == 'L' ? 0 : 1,
              height: 44,
              fontSize: 15,
              onChanged: (i) => setState(() => _gender = i == 0 ? 'L' : 'W'),
            ),
            const SizedBox(height: 12),
            if (canAssign) ...[
              DropdownButtonFormField<String>(
                initialValue: _position ?? '',
                isExpanded: true,
                decoration: InputDecoration(labelText: context.t('positions')),
                items: [
                  for (final value in ['', ...positionLabels.keys])
                    DropdownMenuItem(
                      value: value,
                      child: Text(context.t(_positionLabel(value))),
                    ),
                ],
                onChanged: _busy
                    ? null
                    : (value) {
                        setState(() => _position = value == '' ? null : value);
                      },
              ),
              const SizedBox(height: 12),
            ],
            _Field(
              _category,
              context.t('f_category'),
              hint: context.t('member_category_hint'),
            ),
            Text(
              context.t(
                canAssign
                    ? 'member_category_position_help'
                    : 'member_category_help',
              ),
              style: roboto(size: 13, color: C.grey),
            ),
            _DateTile(
              label: context.t('f_expires'),
              value: _expires,
              optional: true,
              onChanged: (d) => setState(() => _expires = d),
            ),
            if (session.member?.role == 'admin')
              ExpansionTile(
                title: Text(context.t('member_advanced')),
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _role,
                    decoration: InputDecoration(labelText: context.t('f_role')),
                    items: [
                      for (final role in ['member', 'official', 'admin'])
                        DropdownMenuItem(
                          value: role,
                          child: Text(context.t('role_$role')),
                        ),
                    ],
                    onChanged: !canAssign || _busy
                        ? null
                        : (role) {
                            if (role != null) setState(() => _role = role);
                          },
                  ),
                ],
              ),
            const SizedBox(height: 6),
            _Field(_password, context.t('f_temp_password'), required: true),
            Text(
              context.t('temp_password_help'),
              style: roboto(size: 13, color: C.grey, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}

String _positionLabel(String? position) => switch (position) {
  'ajk' => 'member_position_ajk',
  _ => positionLabels[position] ?? 'member_position_none',
};
