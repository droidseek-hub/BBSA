import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/breakpoints.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/clubs_api.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/team_search.dart';
import '../widgets/photo_crop.dart';
import '../widgets/tournament_date_filter.dart';
import '../widgets/tournament_info.dart';
import 'entry_payment.dart';
import 'player_picker.dart';

// Officer tournament, gallery, and account management.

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

Future<bool> _confirm(BuildContext context, String title, String body, {String action = 'delete'}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: context.c.surface,
      title: Text(title, style: roboto(size: 18, weight: FontWeight.w700)),
      content: Text(body, style: roboto(size: 15, color: context.isLight ? context.c.grey : const Color(0xFFCFCFCF))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(c.t('cancel'), style: roboto(size: 15, color: context.c.grey))),
        TextButton(onPressed: () => Navigator.pop(c, true), child: Text(c.t(action), style: roboto(size: 15, color: C.red, weight: FontWeight.w700))),
      ],
    ),
  );
  return ok ?? false;
}

// ------------------------------------------------------------------ widgets

class _Field extends StatelessWidget {
  const _Field(this.controller, this.label, {this.keyboard, this.lines = 1, this.required = false, this.hint});

  final TextEditingController controller;
  final String label;
  final TextInputType? keyboard;
  final int lines;
  final bool required;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboard,
        maxLines: lines,
        minLines: 1,
        cursorColor: C.red,
        style: roboto(size: 16, weight: FontWeight.w500),
        validator: required ? (v) => (v == null || v.trim().isEmpty) ? context.tr('required') : null : null,
        decoration: filledFieldDecoration(context, label: label, hint: hint),
      ),
    );
  }
}

class _DateTile extends StatelessWidget {
  const _DateTile({required this.label, required this.value, required this.onChanged, this.optional = false, this.initialDate});

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final bool optional;
  final DateTime? initialDate;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: context.c.surface2,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () async {
            final today = malaysiaTime();
            final d = await showDatePicker(
              context: context,
              currentDate: today,
              initialDate: value ?? initialDate ?? today,
              firstDate: DateTime(2020),
              lastDate: DateTime(2100),
            );
            if (d != null && context.mounted) onChanged(d);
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
                      Text(label, style: roboto(size: 13, color: context.c.grey)),
                      const SizedBox(height: 2),
                      Text(value == null ? context.t('not_set') : fmtDate(context.lang, value!),
                          style: roboto(size: 16, weight: FontWeight.w500)),
                    ],
                  ),
                ),
                if (optional && value != null)
                  IconButton(onPressed: () => onChanged(null), icon: Icon(Icons.close, color: context.c.grey, size: 20))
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
        child: Text(text, style: roboto(size: 14, weight: FontWeight.w700, color: context.c.grey)),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.title, this.subtitle, this.details = const [], required this.onTap});

  final IconData icon;
  final String title;
  final String? subtitle;
  final List<Widget> details;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: context.c.surface,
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
                        Text(subtitle!, style: roboto(size: 13.5, color: context.c.grey)),
                      ],
                      ...details,
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: context.c.grey),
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
                    child: Text(error!, textAlign: TextAlign.center, style: roboto(size: 14, color: context.errorTextColor)),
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

class AdminHomeScreen extends StatelessWidget {
  const AdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.read<Session>();
    final (perms, position) = context.select(
      (Session s) => (s.perms, s.position),
    );
    const areas = [
      ('clubs', '/admin/kelab', Icons.people_outline, ['members.view']),
      (
        'positions',
        '/admin/jawatan',
        Icons.badge_outlined,
        ['positions.assign'],
      ),
      (
        'treasury',
        '/admin/kewangan',
        Icons.payments_outlined,
        ['payments.view'],
      ),
      (
        'admin_tournaments',
        '/admin/kejohanan',
        Icons.emoji_events_outlined,
        ['tournaments.manage', 'results.enter', 'results.publish'],
      ),
      (
        'tile_pengumuman',
        '/pengumuman',
        Icons.campaign_outlined,
        ['announcements.manage'],
      ),
      (
        'admin_gallery',
        '/admin/galeri',
        Icons.photo_library_outlined,
        ['gallery.upload', 'gallery.delete'],
      ),
      ('audit_log', '/admin/log', Icons.history, ['audit.read']),
      (
        'about_manage', '/admin/tentang', Icons.info_outline, ['association.manage'],
      ),
      (
        'contact_manage',
        '/admin/hubungi',
        Icons.contact_phone_outlined,
        ['association.manage'],
      ),
    ];
    Widget page(OfficerDashboard? dashboard, int? pending) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Breakpoints.lg),
        child: CustomScrollView(
          slivers: [
            if (dashboard != null) ...[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                sliver: SliverToBoxAdapter(
                  child: _DashboardOverview(
                    dashboard: dashboard,
                    pending: pending,
                    position: position,
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverList.builder(
                  itemCount: dashboard.tournaments.length,
                  itemBuilder: (context, i) {
                    final t = dashboard.tournaments[i];
                    return Row(
                      children: [
                        const Icon(Icons.emoji_events_outlined, color: C.red),
                        const SizedBox(width: 16),
                        Expanded(
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              t.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              fmtDateShort(context.lang, t.startsOn),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Column(
                          children: [
                            Text(
                              context.t('dashboard_team_count', {
                                'count': t.entries,
                              }),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 32),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () =>
                                  context.push('/admin/kejohanan/${t.id}'),
                              child: Text(context.t('dashboard_manage')),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
                sliver: SliverToBoxAdapter(
                  child: _RegistrationTrend(dashboard: dashboard),
                ),
              ),
            ],
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              sliver: SliverList.list(
                children: [
                  for (final (label, route, icon, permissions) in areas)
                    if (permissions.any(perms.contains))
                      ListTile(
                        leading: Icon(icon),
                        title: Text(context.t(label)),
                        onTap: () => context.push(route),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    Future<int?> pendingPayments() async {
      if (!session.allows('payments.view')) return null;
      try {
        return (await session.repo.paymentQueue('pending')).length;
      } catch (_) {
        // The dashboard remains available if the payment queue fails.
        return null;
      }
    }

    return InnerScaffold(
      title: context.t('admin_title'),
      background: context.c.bg,
      body: !perms.contains('tournaments.manage')
          ? page(null, null)
          : AsyncView<(OfficerDashboard, int?)>(
              refreshable: true,
              beforeRefresh: session.refreshCachedData,
              load: () async =>
                  (session.repo.officerDashboard(), pendingPayments()).wait,
              placeholderFrame: (_) => page(null, null),
              builder: (context, result, _) => page(result.$1, result.$2),
            ),
    );
  }
}

class _DashboardOverview extends StatelessWidget {
  const _DashboardOverview({
    required this.dashboard,
    required this.pending,
    required this.position,
  });
  final OfficerDashboard dashboard;
  final int? pending;
  final String? position;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.md;
    final initials = switch (position) {
      'pengerusi' => 'P',
      'timbalan_pengerusi' => 'TP',
      'setiausaha' => 'SU',
      'bendahari' => 'B',
      _ => 'BBSA',
    };
    final stats = [
      _DashboardTile(
        label: context.t('dashboard_teams'),
        value: '${dashboard.totalEntries}',
        icon: Icons.groups_outlined,
      ),
      _DashboardTile(
        label: context.t('dashboard_active'),
        value: '${dashboard.activeTournaments}',
        icon: Icons.emoji_events_outlined,
      ),
    ];
    final actions = [
      _DashboardTile(
        label: context.t('dashboard_new'),
        icon: Icons.add_circle_outline,
        onTap: () => context.push('/admin/kejohanan/baru'),
      ),
      _DashboardTile(
        label: context.t('dashboard_payment'),
        icon: Icons.payments_outlined,
        value: pending?.toString(),
        onTap: () => context.push('/admin/kewangan'),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.t('dashboard'),
                    style: roboto(size: 24, weight: FontWeight.w700),
                  ),
                  Text(
                    context.t('dashboard_subtitle'),
                    style: TextStyle(color: context.c.grey),
                  ),
                ],
              ),
            ),
            CircleAvatar(
              backgroundColor: C.red,
              foregroundColor: C.white,
              child: Text(
                initials,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _DashboardPair(
                  tiles: stats,
                  heading: const SizedBox(height: 28),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _DashboardPair(
                  tiles: actions,
                  heading: _actionsHeading(context),
                ),
              ),
            ],
          )
        else ...[
          _DashboardPair(tiles: stats),
          const SizedBox(height: 14),
          _DashboardPair(tiles: actions, heading: _actionsHeading(context)),
        ],
        if (dashboard.openComplaints case final count?) ...[
          const SizedBox(height: 10),
          _DashboardTile(
            label: context.t('complaint_open'),
            value: '$count',
            icon: Icons.report_problem_outlined,
            onTap: () => context.push('/aduan'),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Text(
                context.t('dashboard_active'),
                style: roboto(size: 18, weight: FontWeight.w700),
              ),
            ),
            TextButton(
              onPressed: () => context.push('/admin/kejohanan'),
              child: Text(context.t('see_all')),
            ),
          ],
        ),
      ],
    );
  }

  Widget _actionsHeading(BuildContext context) => SizedBox(
    height: 28,
    child: Text(
      context.t('dashboard_actions'),
      style: roboto(size: 18, weight: FontWeight.w700),
    ),
  );
}

class _DashboardPair extends StatelessWidget {
  const _DashboardPair({required this.tiles, this.heading});
  final List<_DashboardTile> tiles;
  final Widget? heading;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ?heading,
      Row(
        children: [
          Expanded(child: tiles.first),
          const SizedBox(width: 10),
          Expanded(child: tiles.last),
        ],
      ),
    ],
  );
}

class _DashboardTile extends StatelessWidget {
  const _DashboardTile({
    required this.label,
    required this.icon,
    this.value,
    this.onTap,
  });
  final String label;
  final IconData icon;
  final String? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: context.c.surface,
    borderRadius: BorderRadius.circular(12),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 112,
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: C.red, size: 22),
                  if (value case final count?) ...[
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        count,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: roboto(size: 20, weight: FontWeight.w700),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _RegistrationTrend extends StatelessWidget {
  const _RegistrationTrend({required this.dashboard});
  final OfficerDashboard dashboard;

  @override
  Widget build(BuildContext context) {
    final peak = dashboard.trend.fold(
      0,
      (max, item) => item.entries > max ? item.entries : max,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.t('dashboard_trend'),
          style: roboto(size: 18, weight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        if (peak == 0)
          Text(
            context.t('dashboard_no_entries'),
            style: TextStyle(color: context.c.grey),
          )
        else
          Row(
            children: [
              for (final item in dashboard.trend)
                Expanded(
                  child: Semantics(
                    label:
                        '${fmtMonthShort(context.lang, item.month)}: ${item.entries}',
                    excludeSemantics: true,
                    child: Column(
                      children: [
                        SizedBox(
                          height: 84,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              widthFactor: .56,
                              child: Container(
                                height: 84 * item.entries / peak,
                                decoration: const BoxDecoration(
                                  color: C.red,
                                  borderRadius: BorderRadius.vertical(
                                    top: Radius.circular(4),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(fmtMonthShort(context.lang, item.month)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class AdminTournamentsScreen extends StatefulWidget {
  const AdminTournamentsScreen({super.key});
  @override
  State<AdminTournamentsScreen> createState() => _AdminTournamentsScreenState();
}

class _AdminTournamentsScreenState extends State<AdminTournamentsScreen> {
  final _filters = List.filled(3, const TournamentDates());
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final repo = _repo(context);
    final manageTournaments = context.select((Session s) => s.allows('tournaments.manage'));
    final tab = _tab;
    final dates = _filters[tab];
    return InnerScaffold(
      title: context.t('admin_tournaments'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: PillTabs(
              labels: [context.t('akan_datang'), context.t('telah_selesai'), context.t('cancelled')],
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
              key: ValueKey((tab, dates)),
              refreshable: true,
              beforeRefresh: context.read<Session>().refreshCachedData,
              load: () async {
                final list = await repo.adminTournaments(completed: tab == 1, from: dates.range?.start, to: dates.range?.end);
                return list.where((t) => t.cancelled == (tab == 2)).toList();
              },
              isEmpty: (l) => l.isEmpty,
              emptyKey: 'no_events',
              builder: (context, list, _) => ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                itemCount: list.length,
                itemBuilder: (context, index) {
                  final t = list[index];
                  final amount = formatFee(t.entryFee, lang: context.lang);
                  final fee = switch (t.entryFee) {
                    null => null,
                    0 => context.t('entry_fee_free'),
                    _ => context.t('entry_fee_paid', {'amount': amount!}),
                  };
                  return
                    _Tile(
                      icon: Icons.emoji_events_outlined,
                      title: t.title,
                      subtitle: '${fmtRange(context.lang, t.startsOn, t.endsOn)} · '
                          '${fee == null ? '' : '$fee · '}'
                          '${context.t('entries_count', {'n': t.entries})}'
                          '${t.completed && (!t.hasDraftResults || t.resultsPublished) ? ' · ${context.t(t.resultsPublished ? 'results_published' : 'results_draft')}' : ''}',
                      details: [
                        TournamentHost(tournament: t),
                        if (t.hasDraftResults && !t.resultsPublished) Text(context.t('draft_pending')),
                        if (t.cancelled) CancelledStatus(reason: t.cancelReason),
                      ],
                      onTap: () => context.push('/admin/kejohanan/${t.id}${manageTournaments ? '' : '/keputusan'}'),
                    );
                },
              ),
            ),
          ),
          if (manageTournaments) SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: RedButton(label: context.t('add_tournament'), onPressed: () => context.push('/admin/kejohanan/baru')),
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
  final _capacity = TextEditingController();
  final _entryFee = TextEditingController();
  DateTime? _start;
  DateTime? _end;
  DateTime? _closes;
  String? _category;
  bool _completed = false;
  bool _cancelled = false;
  bool _resultsPublished = false;
  bool _wasUpcoming = false;
  String? _cancelReason;
  String? _hostId;
  String? _hostName;
  List<PublicClub> _clubs = [];
  bool _canSave = false;
  String? _imageUrl;
  int _entries = 0;
  bool _loading = true;
  bool _busy = false;
  bool _uploading = false;
  String? _error;

  bool get _isNew => widget.id == null;

  @override
  void initState() {
    super.initState();
    if (_isNew) _category = 'beregu';
    _load();
  }

  Future<void> _load({bool refresh = false}) async {
    try {
      final repo = _repo(context);
      if (!refresh) _clubs = await repo.publicClubs();
      if (!mounted) return;
      if (_isNew) {
        setState(() {
          _canSave = true;
          _loading = false;
        });
        return;
      }
      final t = await repo.tournament(widget.id!);
      final entries = await repo.tournamentEntries(widget.id!);
      if (!mounted) return;
      final previousCompleted = !_wasUpcoming && !_cancelled;
      if (!refresh || previousCompleted != t.completed || _resultsPublished != t.resultsPublished) {
        _completed = t.completed;
      }
      _resultsPublished = t.resultsPublished;
      _entries = entries.where((entry) => entry.status == 'confirmed').length;
      _cancelled = t.cancelled;
      _wasUpcoming = !t.completed && !t.cancelled;
      _cancelReason = t.cancelReason;
      _canSave = true;
      if (refresh) {
        setState(() => _loading = false);
        return;
      }
      _hostId = t.hostClubId;
      _hostName = t.hostName;
      _title.text = t.title;
      _venue.text = t.venue;
      _venueShort.text = t.venueShort;
      _desc.text = t.description;
      _capacity.text = t.capacity?.toString() ?? '';
      _entryFee.text = t.entryFee?.toStringAsFixed(2) ?? '';
      _start = t.startsOn;
      _end = t.endsOn;
      _closes = t.registrationCloses == null ? null : malaysiaTime(t.registrationCloses!);
      _category = t.category;
      _imageUrl = t.imageUrl;
    } on AppException catch (e) {
      if (mounted) _error = context.tr(e.code);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    for (final controller in [_title, _venue, _venueShort, _desc, _capacity, _entryFee]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _cancelTournament() async {
    final form = GlobalKey<FormState>();
    var reason = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(dialog.t('cancel_tournament')),
        scrollable: true,
        content: Form(
          key: form,
          child: TextFormField(
            decoration: filledFieldDecoration(context, label: dialog.t('cancellation_reason')),
            maxLines: 3,
            onChanged: (value) => reason = value.trim(),
            validator: (_) => reason.isEmpty ? dialog.t('reason_required') : null,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(dialog.t('close'))),
          TextButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(dialog, true);
            },
            child: Text(dialog.t('confirm_action')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _repo(context).cancelTournament(widget.id!, reason);
      if (mounted) {
        showSnack(context, context.tr('cancelled'));
        context.pop();
      }
    } catch (error) {
      if (mounted) setState(() => _error = _err(context, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Results publishing can change the status and entry count: reload after.
  Future<void> _openAndReload(String route) async {
    await context.push(route);
    if (!mounted) return;
    setState(() {
      _loading = true;
      _canSave = false;
      _error = null;
    });
    await _load(refresh: true);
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
    if (_category == null) {
      setState(() => _error = context.tr('required'));
      return;
    }
    final feeText = _entryFee.text.trim();
    final fee = double.tryParse(feeText);
    if (feeText.isNotEmpty) {
      if (fee != null && (!fee.isFinite || fee < 0 || fee > 10000)) {
        setState(() => _error = context.tr('entry_fee_range'));
        return;
      }
      if (!RegExp(r'^(?:\d+(?:\.\d{0,2})?|\.\d{1,2})$').hasMatch(feeText)) {
        setState(() => _error = context.tr('entry_fee_precision'));
        return;
      }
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
    try {
      await _repo(context).saveTournament(widget.id, {
        'title': _title.text.trim(),
        'venue': _venue.text.trim(),
        'venue_short': _venueShort.text.trim().isEmpty ? _venue.text.trim() : _venueShort.text.trim(),
        'description': _desc.text.trim(),
        'starts_on': _day(_start!),
        'ends_on': _day(_end!),
        'category': _category,
        'capacity': cap,
        'entry_fee': fee,
        'registration_closes': _closes == null ? null : '${_day(_closes!)}T23:59:59+08:00',
        if (!_cancelled) 'status': _completed ? 'completed' : 'upcoming',
        'host_club_id': _hostId,
        'image_url': _imageUrl,
      });
      if (mounted) {
        showSnack(context, context.tr('saved'));
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e is AppException && e.code == '23514'
              ? context.tr('entry_fee_range')
              : _err(context, e);
        });
      }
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
          : Form(
              key: _form,
              child: _FormBody(
                error: _error,
                action: RedButton(label: context.t('save'), onPressed: _canSave && !_uploading ? _save : null, loading: _busy),
                children: [
                  _ImagePickerBox(url: _imageUrl, uploading: _uploading, onPick: _pickImage, onClear: () => setState(() => _imageUrl = null)),
                  const SizedBox(height: 14),
                  _Field(_title, context.t('f_title'), required: true),
                  _Field(_venue, context.t('f_venue'), required: true),
                  _Field(_venueShort, context.t('f_venue_short'), hint: context.t('f_venue_short_hint')),
                  _DateTile(label: context.t('f_starts'), value: _start, onChanged: (d) => setState(() => _start = d)),
                  _DateTile(label: context.t('f_ends'), value: _end, onChanged: (d) => setState(() => _end = d)),
                  _Field(_desc, context.t('f_description'), lines: 5),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: DropdownButtonFormField<String>(
                      initialValue: _hostId ?? '',
                      isExpanded: true,
                      decoration: _dropdownDecoration(context, context.t('host')),
                      items: [
                        const DropdownMenuItem(value: '', child: _HostOption(name: 'BBSA', bbsa: true)),
                        for (final club in _clubs)
                          DropdownMenuItem(value: club.id, child: _HostOption(name: club.name, path: club.logoPath)),
                        if (_hostId != null && !_clubs.any((club) => club.id == _hostId))
                          DropdownMenuItem(value: _hostId, child: _HostOption(name: _hostName ?? context.t('club_host'))),
                      ],
                      onChanged: !_canSave || _busy ? null : (id) => setState(() => _hostId = id == '' ? null : id),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: DropdownButtonFormField<String>(
                      initialValue: _category, isExpanded: true,
                      decoration: _dropdownDecoration(context, context.t('category')),
                      items: [for (final category in categorySizes.keys)
                        DropdownMenuItem(value: category, child: Text(context.t('category_$category')))],
                      onChanged: _busy ? null : (value) => setState(() => _category = value),
                    ),
                  ),
                  _Field(_capacity, context.t('f_capacity'), keyboard: TextInputType.number, hint: context.t('capacity_hint')),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextFormField(
                      controller: _entryFee,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: filledFieldDecoration(context, label: context.t('entry_fee_field')).copyWith(
                        helperText: context.t('entry_fee_help'),
                        helperMaxLines: 3,
                      ),
                    ),
                  ),
                  _DateTile(
                    label: context.t('f_reg_closes'),
                    value: _closes,
                    initialDate: malaysiaTime(),
                    optional: true,
                    onChanged: (d) => setState(() => _closes = d),
                  ),
                  _Label(context.t('f_status')),
                  if (_cancelled) CancelledStatus(reason: _cancelReason) else PillTabs(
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
                    if (context.select((Session s) => s.allows('results.enter')) || context.select((Session s) => s.allows('results.publish')))
                    _Tile(
                      icon: Icons.leaderboard_rounded,
                      title: context.t('results_title'),
                      subtitle: context.t(_resultsPublished ? 'results_published' : 'results_sub'),
                      onTap: () => _openAndReload('/admin/kejohanan/${widget.id}/keputusan'),
                    ),
                    if (_canSave && _wasUpcoming) TextButton.icon(
                      onPressed: _busy ? null : _cancelTournament,
                      icon: const Icon(Icons.cancel_outlined, color: C.red),
                      label: Text(context.t('cancel_tournament')),
                    ),
                    TextButton.icon(
                      onPressed: _busy ? null : _delete,
                      icon: const Icon(Icons.delete_outline, color: C.red),
                      label: Text(context.t('delete_tournament'), style: roboto(size: 15, color: C.red, weight: FontWeight.w600)),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

InputDecoration _dropdownDecoration(BuildContext context, String label) => filledFieldDecoration(context).copyWith(
  floatingLabelBehavior: FloatingLabelBehavior.always,
  // Keep the floating label below the outline's top edge.
  label: Transform.translate(offset: const Offset(0, 10), child: Text(label)),
);

class _HostOption extends StatelessWidget {
  const _HostOption({required this.name, this.path, this.bbsa = false});

  final String name;
  final String? path;
  final bool bbsa;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      ClubLogo(name: name, path: path, bbsa: bbsa),
      const SizedBox(width: 8),
      Expanded(child: Text(name, overflow: TextOverflow.ellipsis)),
    ],
  );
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
      color: context.c.surface2,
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
                    Icon(Icons.add_photo_alternate_outlined, color: context.c.grey, size: 40),
                    const SizedBox(height: 8),
                    Text(context.t('add_poster'), style: roboto(size: 14, color: context.c.grey)),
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

class TournamentEntriesScreen extends StatefulWidget {
  const TournamentEntriesScreen({super.key, required this.id, this.host = false});
  final String id;
  final bool host;

  @override
  State<TournamentEntriesScreen> createState() => _TournamentEntriesScreenState();
}

class _TournamentEntriesScreenState extends State<TournamentEntriesScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  int _filter = 0;
  final _busyEntries = <String>{};

  bool _paid(Map<String, dynamic>? payment) => payment?['paid_at'] != null;
  bool _waiting(Map<String, dynamic>? payment) => !_paid(payment) &&
      payment?['method'] == 'qr' && payment?['receipt_path'] != null;

  Widget _chip(BuildContext context, Map<String, dynamic>? payment, {bool busy = false}) {
    final method = payment?['method'] == 'cash' ? local(context, 'Tunai', 'Cash') : 'QR';
    final (label, color, icon) = switch (payment) {
      null => (local(context, 'Belum pilih', 'No method chosen'), context.c.grey, Icons.remove_circle_outline),
      _ when _paid(payment) => (local(context, 'Sudah bayar · $method', 'Paid · $method'), C.green, Icons.check_circle_outline),
      _ when _waiting(payment) => (local(context, 'QR · Resit dihantar', 'QR · Receipt sent'), C.amber, Icons.receipt_long),
      _ => (local(context, '$method · Belum bayar', '$method · Unpaid'), C.amber, Icons.schedule),
    };
    final amount = (payment?['amount'] as num?)?.toStringAsFixed(2);
    return Chip(
      label: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(label), Text(amount == null ? '—' : 'RM$amount')],
      ),
      avatar: busy
          ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(icon, color: color, size: 18),
    );
  }

  String _reference(BuildContext context, String id) {
    final ref = id.substring(0, id.length.clamp(0, 8)).toUpperCase();
    return local(context, 'Rujukan: $ref', 'Reference: $ref');
  }

  Future<void> _openEntry(BuildContext context, EntryRow entry,
      Map<String, dynamic>? payment, double? fee, Future<void> Function() reload) async {
    if (_busyEntries.contains(entry.id)) return;
    final repo = _repo(context);
    final receipt = payment?['receipt_path'] as String?;
    final choice = await showModalBottomSheet<(bool, String?)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => FractionallySizedBox(
        heightFactor: .85,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(entry.teamName, style: roboto(size: 21, weight: FontWeight.w700)),
            Text(_reference(sheet, entry.id)),
            if (entry.phone != null) Text(entry.phone!),
            for (final player in entry.players) ...[
              Text([player.name, ?player.id, ?player.country].join(' · ')),
              if (player.checkOnSite) Chip(label: Text(sheet.t('check_on_site'))),
            ],
            const Divider(),
            Align(alignment: Alignment.centerLeft, child: _chip(sheet, payment)),
            if ((payment?['amount'] as num? ?? fee) case final amount?)
              Text('${sheet.t('entry_fee')} RM${amount.toStringAsFixed(2)}'),
            if (payment?['receipt_at'] case final String time when receipt != null)
              if (DateTime.tryParse(time) case final sent?)
                Text('${local(sheet, 'Resit dihantar', 'Receipt sent')}: ${fmtMalaysiaDateTime(sheet.lang, sent)}'),
            if (receipt != null)
              if (receipt.toLowerCase().endsWith('.pdf'))
                OutlinedButton(
                  onPressed: () async {
                    try {
                      final url = await repo.paymentFileUrl('entry_receipts', receipt);
                      if (!sheet.mounted) return;
                      if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
                        throw const AppException('error_generic');
                      }
                    } catch (_) {
                      if (sheet.mounted) showSnack(sheet, sheet.tr('error_generic'));
                    }
                  },
                  child: Text(local(sheet, 'Buka PDF', 'Open PDF')),
                )
              else
                AsyncView<String>(
                  load: () => repo.paymentFileUrl('entry_receipts', receipt),
                  builder: (_, url, _) => SizedBox(height: 190, child: BbsaImage(url, fit: BoxFit.contain)),
                ),
            for (final (paid, method, label) in [
              (true, 'cash', local(sheet, 'Tandakan sudah bayar (Tunai)', 'Mark as paid (Cash)')),
              (true, 'qr', local(sheet, 'Tandakan sudah bayar (QR)', 'Mark as paid (QR)')),
              if (_paid(payment))
                (false, null, local(sheet, 'Batal tanda bayar', 'Undo payment confirmation')),
            ])
              OutlinedButton(
                onPressed: () async {
                  if (await _confirm(sheet, label, entry.teamName, action: 'confirm_action') && sheet.mounted) {
                    Navigator.pop(sheet, (paid, method));
                  }
                },
                child: Text(label, textAlign: TextAlign.center),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    setState(() => _busyEntries.add(entry.id));
    try {
      await repo.markEntryPaid(entry.id, choice.$1, choice.$2);
      if (context.mounted) await reload();
    } catch (error) {
      if (context.mounted) {
        showSnack(context, switch (error) {
          AppException(code: 'not_found') => local(context, 'Penyertaan tidak dijumpai.', 'Entry not found.'),
          AppException() => paymentError(context, error),
          _ => _err(context, error),
        });
      }
    } finally {
      if (mounted) setState(() => _busyEntries.remove(entry.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = _repo(context);
    return InnerScaffold(
      title: context.t('entries_title'),
      body: AsyncView<(List<EntryRow>, Map<String, Map<String, dynamic>>, double?)>(
        refreshable: true,
        load: () async {
          final list = await repo.tournamentEntries(widget.id);
          if (widget.host) return (list, <String, Map<String, dynamic>>{}, null);
          final tournament = await repo.tournament(widget.id);
          final payments = await repo.entryPayments(widget.id);
          return (list, {for (final payment in payments) payment['entry_id'] as String: payment}, tournament.entryFee);
        },
        isEmpty: (data) => data.$1.isEmpty && (data.$3 ?? 0) <= 0 && data.$2.isEmpty,
        emptyKey: 'no_entries',
        builder: (context, data, reload) {
          final (list, payments, fee) = data;
          final showPayments = !widget.host && ((fee ?? 0) > 0 || payments.isNotEmpty);
          final paid = list.where((entry) => _paid(payments[entry.id])).toList();
          final awaiting = list.where((entry) => _waiting(payments[entry.id])).length;
          final total = paid.fold<num>(0, (sum, entry) => sum + (payments[entry.id]?['amount'] as num? ?? 0));
          final query = TeamQuery(_search.text);
          final shown = list.indexed.where((row) {
            final entry = row.$2;
            return query.matches([
              entry.teamName,
              for (final player in entry.players) player.name,
            ], phone: entry.phone,
              reference: entry.id.substring(0, entry.id.length.clamp(0, 8)),
            ) && (!showPayments || switch (_filter) {
            1 => !_paid(payments[entry.id]),
            2 => _waiting(payments[entry.id]),
            3 => _paid(payments[entry.id]),
            _ => true,
            });
          }).toList();
          return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          itemCount: shown.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            if (i == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showPayments) ...[
                    Text(local(context,
                        '${list.length} pasukan · ${paid.length} sudah bayar · RM${total.toStringAsFixed(2)} dikutip',
                        '${list.length} teams · ${paid.length} paid · RM${total.toStringAsFixed(2)} collected')),
                    if (awaiting > 0)
                      Text(local(context, '$awaiting resit menunggu', '$awaiting receipts awaiting review')),
                    Wrap(spacing: 8, children: [
                      for (final (index, label) in [
                        local(context, 'Semua', 'All'),
                        local(context, 'Belum bayar', 'Unpaid'),
                        local(context, 'Resit menunggu', 'Pending receipts'),
                        local(context, 'Sudah bayar', 'Paid'),
                      ].indexed)
                        ChoiceChip(label: Text(label), selected: _filter == index,
                            onSelected: (_) => setState(() => _filter = index)),
                    ]),
                  ],
                  OutlinedButton.icon(
                icon: const Icon(Icons.copy_outlined),
                label: Text(context.t('copy_entries')),
                onPressed: () async {
                  final text = list.where((entry) => entry.status == 'confirmed').map(
                    (entry) => [entry.teamName, for (final player in entry.players) '• ${player.name}'].join('\n'),
                  ).join('\n\n');
                  await Clipboard.setData(ClipboardData(text: text));
                  if (context.mounted) showSnack(context, context.tr('entries_copied'));
                },
              ),
                  const SizedBox(height: 10),
                  TeamSearch(controller: _search, count: shown.length,
                      onChanged: () => setState(() {})),
                ],
              );
            }
            final (index, e) = shown[i - 1];
            return SurfaceCard(
              child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(
                      '${index + 1}.',
                      style: roboto(
                        size: 16,
                        weight: FontWeight.w700,
                        color: C.red,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (showPayments)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(e.teamName, style: roboto(size: 16, weight: FontWeight.w700)),
                            subtitle: Align(alignment: Alignment.centerLeft, child: _chip(context, payments[e.id], busy: _busyEntries.contains(e.id))),
                            onTap: _busyEntries.contains(e.id) ? null : () => _openEntry(context, e, payments[e.id], fee, reload),
                          )
                        else
                          Text(e.teamName, style: roboto(size: 16, weight: FontWeight.w700)),
                        if (showPayments) Text(_reference(context, e.id)),
                        if (e.phone != null) Text(e.phone!),
for (final player in e.players) ...[
  Text([player.name, ?player.id, ?player.country].join(' · ')),
  if (player.checkOnSite) Chip(label: Text(context.t('check_on_site'))),
],
if (e.status == 'confirmed') TextButton(
  onPressed: _busyEntries.contains(e.id) ? null : () async {
    final label = context.tr('cancel_entry');
    if (!await _confirm(context, label, e.teamName, action: 'confirm_action') || !context.mounted) return;
    try {
      await repo.cancelEntry(e.id);
      if (context.mounted) reload();
    } on AppException catch (error) {
      if (context.mounted) showSnack(context, _err(context, error));
    }
  },
  child: Text(context.t('cancel_entry')),
),
                        if (e.status != 'confirmed') Text(e.status == 'cancelled' ? context.t('cancelled') : e.status, style: roboto(size: 13, color: C.amber)),
                      ],
                    ),
                  ),
                ],
              ),
              ),
            );
          },
        );
        },
      ),
    );
  }
}

class ResultsEditorScreen extends StatefulWidget {
  const ResultsEditorScreen({super.key, required this.id, this.host = false});
  final String id;
  final bool host;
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
  String? entryId;
}

class _ResultsEditorScreenState extends State<ResultsEditorScreen> {
  final _rows = <_RowCtl>[];
  bool _publish = false;
  bool _wasPublished = false;
  bool _cancelled = false;
  bool _loaded = false;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String _title = '';
  final _labels = <String, String>{};
  final _teamIds = <String, String>{};
  final _options = <DropdownMenuItem<String>>[];
  int _revision = 0;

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
    try {
      final repo = _repo(context);
      final t = await repo.tournament(widget.id);
      final rows = await repo.adminResults(widget.id);
      final entries = await repo.tournamentEntries(widget.id);
      if (!mounted) return;
      _title = t.title;
      _cancelled = t.cancelled;
      final teams = entries.where((entry) => entry.status == 'confirmed');
      final counts = <String, int>{};
      for (final team in teams) {
        counts.update(team.teamName.trim().toLowerCase(), (n) => n + 1, ifAbsent: () => 1);
      }
      _labels.clear();
      _teamIds.clear();
      _options.clear();
      for (final team in teams) {
        final name = team.teamName.trim();
        final label = counts[name.toLowerCase()] == 1
            ? name
            : '$name (${team.players.map((player) => player.name).join(', ')})';
        _labels[team.id] = label;
        _teamIds[label] = team.id;
        _options.add(DropdownMenuItem(
          value: team.id,
          child: Text(label, overflow: TextOverflow.ellipsis),
        ));
      }
      _revision = t.resultsRev;
      for (final row in _rows) {
        row.dispose();
      }
      _rows.clear();
      _publish = _wasPublished = t.resultsPublished;
      _loaded = true;
      _rows.addAll(rows.map(_RowCtl.new));
      if (_rows.isEmpty) {
        for (var p = 1; p <= 3; p++) {
          _rows.add(_RowCtl(ResultRow(position: p, label: '')));
        }
      }
    } on AppException catch (e) {
      if (mounted) _error = context.tr(e.code);
    }
    if (mounted) setState(() => _loading = false);
  }

  Widget _teamPicker(_RowCtl row) {
    final savedLabel = row.label.text;
    final initial = row.entryId ??
        (savedLabel.isEmpty ? null : _teamIds[savedLabel] ?? '');
    return DropdownButtonFormField<String>(
      initialValue: initial,
      isExpanded: true,
      decoration: filledFieldDecoration(context, label: context.t('f_result_label')),
      items: initial == ''
          ? [..._options, DropdownMenuItem(value: '', child: Text(savedLabel))]
          : _options,
      onChanged: _busy ? null : (id) {
        if (id == null || id.isEmpty) return;
        setState(() {
          row.entryId = id;
          row.label.text = _labels[id]!;
        });
      },
    );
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
    if (_publish && rows.isEmpty) {
      setState(() => _error = context.tr('no_results'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = context.read<Session>();
      final publish = !widget.host && _publish != _wasPublished && session.allows('results.publish') ? _publish : null;
      _revision = await session.repo.saveResults(
        widget.id, rows, publish: publish, expectedRev: _revision,
      );
      if (mounted) {
        showSnack(context, context.tr(widget.host ? 'draft_sent' : _publish ? 'results_saved_published' : 'saved'));
        context.pop();
      }
    } catch (e) {
      if (!mounted) return;
      if (e is AppException && e.code == 'stale_results') {
        setState(() {
          _loading = true;
          _loaded = false;
          _error = context.tr(e.code);
        });
        await _load();
      } else {
        setState(() => _error = _err(context, e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (canPublish, canEnter) = context.select(
      (Session s) => (s.allows('results.publish'), s.allows('results.enter')),
    );
    final publish = !widget.host && !_cancelled && canPublish && canEnter;
    final edit = !_cancelled && (widget.host ? !_wasPublished : canEnter && (!_wasPublished || publish));
    return InnerScaffold(
      title: context.t('results_title'),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _FormBody(
              error: _error,
              action: RedButton(label: context.t('save'), onPressed: _loaded && (edit || (publish && _publish != _wasPublished)) ? _save : null, loading: _busy),
              children: [
                Text(_title, style: roboto(size: 17, weight: FontWeight.w700)),
                if (_cancelled) Text(context.t('results_cancelled')),
                const SizedBox(height: 6),
                if (edit && !widget.host) Text(context.t('results_help'), style: roboto(size: 13.5, color: context.c.grey, height: 1.4)),
                const SizedBox(height: 14),
                if (_loaded && !edit)
                  for (final row in _rows)
                    if (row.label.text.isNotEmpty)
                      ListTile(leading: Text(row.pos.text), title: Text(row.label.text)),
                if (edit) for (var i = 0; i < _rows.length; i++)
                  Container(
                    key: ObjectKey(_rows[i]),
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.fromLTRB(12, 12, 4, 0),
                    decoration: BoxDecoration(color: context.c.surface, borderRadius: BorderRadius.circular(14)),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 64, child: _Field(_rows[i].pos, context.t('f_position'), keyboard: TextInputType.number)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            children: [
                              _teamPicker(_rows[i]),
                              if (!widget.host) _Field(_rows[i].members, context.t('f_result_members'), hint: 'BBSA-0001, BBSA-0002'),
                              if (!widget.host) TextButton.icon(
                                icon: const Icon(Icons.search),
                                label: Text(context.t('search_players')),
                                onPressed: _busy ? null : () => _pickPlayer(_rows[i]),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => setState(() => _rows.removeAt(i).dispose()),
                          icon: Icon(Icons.remove_circle_outline, color: context.c.grey),
                        ),
                      ],
                    ),
                  ),
                if (edit) OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.c.text,
                    side: BorderSide(color: context.c.border),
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
                  subtitle: Text(context.t('publish_results_sub'), style: roboto(size: 13, color: context.c.grey)),
                ),
              ],
            ),
    );
  }
}

class AnnouncementEditorScreen extends StatefulWidget {
  const AnnouncementEditorScreen({super.key, this.id});

  final String? id;

  @override
  State<AnnouncementEditorScreen> createState() => _AnnouncementEditorScreenState();
}

class _AnnouncementEditorScreenState extends State<AnnouncementEditorScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _body = TextEditingController();
  DateTime _published = malaysiaTime();
  DateTime? _expiry;
  bool _busy = false;
  bool _loading = false;
  bool _loaded = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final id = widget.id;
    if (id == null) {
      _loaded = true;
    } else {
      _loading = true;
      _load(id);
    }
  }

  Future<void> _load(String id) async {
    try {
      final announcement = await _repo(context).announcement(id);
      if (!mounted) return;
      _title.text = announcement.title;
      _body.text = announcement.body;
      _published = announcement.date;
      _expiry = announcement.expiresOn;
      _loaded = true;
    } catch (error) {
      if (mounted) _error = _err(context, error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  String _day(DateTime date) => date.toIso8601String().split('T').first;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await _submit(() => _repo(context).saveAnnouncement(widget.id, {
      'title': _title.text.trim(),
      'body': _body.text.trim(),
      'published_on': _day(_published),
      'expires_on': _expiry == null ? null : _day(_expiry!),
    }));
  }

  Future<void> _delete() async {
    if (!await _confirm(context, context.tr('announcement_delete'), _title.text) || !mounted) return;
    await _submit(() => _repo(context).deleteAnnouncement(widget.id!), deleted: true);
  }

  Future<void> _submit(Future<void> Function() action, {bool deleted = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) {
        showSnack(context, context.tr(deleted ? 'deleted' : 'saved'));
        context.pop(true);
      }
    } catch (error) {
      if (mounted) setState(() => _error = _err(context, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => InnerScaffold(
    title: context.t(widget.id == null ? 'announcement_add' : 'announcement_edit'),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : Form(
            key: _form,
            child: _FormBody(
              error: _error,
              action: RedButton(label: context.t('save'), onPressed: _loaded ? _save : null, loading: _busy),
              children: [
                _Field(_title, context.t('announcement_title'), required: true),
                _Field(_body, context.t('announcement_body'), lines: 6),
                _DateTile(label: context.t('announcement_publish_date'), value: _published, onChanged: (date) {
                  if (date != null) setState(() => _published = date);
                }),
                _DateTile(
                  label: context.t('announcement_expiry'),
                  value: _expiry,
                  optional: true,
                  onChanged: (date) => setState(() => _expiry = date),
                ),
                if (widget.id != null && _loaded)
                  TextButton.icon(
                    onPressed: _busy ? null : _delete,
                    icon: const Icon(Icons.delete_outline, color: C.red),
                    label: Text(context.t('announcement_delete')),
                  ),
              ],
            ),
          ),
  );
}

// ----------------------------------------------------------------- gallery

Future<(String, DateTime?, String?)?> _albumDialog(BuildContext context, {String title = '', DateTime? date, String? tournamentId}) {
  var albumTitle = title;
  var picked = date;
  var missingDate = false;
  final repo = _repo(context);
  final tournaments = Future.wait([repo.adminTournaments(completed: true), repo.adminTournaments(completed: false)]);
  String? linked = tournamentId;
  return showDialog<(String, DateTime?, String?)>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) => AlertDialog(
        backgroundColor: context.c.surface,
        title: Text(c.t(title.isEmpty ? 'add_album' : 'edit_album'), style: roboto(size: 18, weight: FontWeight.w700)),
        content: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: title,
              decoration: filledFieldDecoration(context, label: c.t('f_album_title')),
              onChanged: (value) => albumTitle = value.trim(),
            ),
            _DateTile(label: c.t('f_album_date'), value: picked, onChanged: (d) => setLocal(() {
              picked = d;
              missingDate = false;
            })),
            FutureBuilder<List<List<Tournament>>>(
              future: tournaments,
              builder: (context, snapshot) {
                if (snapshot.hasError) return Text(c.t('error_generic'));
                if (!snapshot.hasData) return const LinearProgressIndicator();
                final options = {for (final t in snapshot.data!.expand((list) => list)) t.id: t};
                return DropdownButtonFormField<String>(
                  initialValue: options.containsKey(linked) ? linked : '', isExpanded: true,
                  decoration: filledFieldDecoration(context, label: c.t('album_tournament')),
                  items: [
                    DropdownMenuItem(value: '', child: Text(c.t('album_unlinked'))),
                    for (final t in options.values)
                      DropdownMenuItem(value: t.id, child: Text(t.title, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (id) => setLocal(() {
                    linked = id == '' ? null : id;
                    if (options[id] case final t?) {
                      picked ??= t.startsOn;
                      missingDate = false;
                    }
                  }),
                );
              },
            ),
            const SizedBox(height: 12),
            Text(c.t('album_retention')),
            if (missingDate) Text(c.t('album_date_required'), style: const TextStyle(color: C.red)),
          ],
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(c.t('cancel'), style: roboto(size: 15, color: context.c.grey))),
          TextButton(
            onPressed: () {
              if (albumTitle.isEmpty) return;
              if (picked == null) {
                setLocal(() => missingDate = true);
                return;
              }
              Navigator.pop(c, (albumTitle, picked, linked));
            },
            child: Text(c.t('save'), style: roboto(size: 15, color: C.red, weight: FontWeight.w700)),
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
  bool _adding = false;

  Future<void> _add() async {
    if (_adding) return;
    setState(() => _adding = true);
    try {
      final r = await _albumDialog(context);
      if (r == null || !mounted) return;
      final id = await _repo(context).saveAlbum(null, title: r.$1, date: r.$2, tournamentId: r.$3);
      if (!mounted) return;
      await context.push('/admin/galeri/$id');
    } catch (e) {
      if (mounted) showSnack(context, _err(context, e));
    } finally {
      if (mounted) {
        setState(() {
          _adding = false;
          _version++;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = _repo(context);
    final upload = context.select((Session s) => s.allows('gallery.upload'));
    return InnerScaffold(
      title: context.t('admin_gallery'),
      body: Column(
        children: [
          Expanded(
            child: AsyncView<List<Album>>(
              refreshable: true,
              key: ValueKey(_version),
              load: repo.albums,
              isEmpty: (l) => l.isEmpty,
              emptyKey: 'no_albums',
              builder: (context, list, _) => ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                itemCount: list.length,
                itemBuilder: (context, index) {
                  final a = list[index];
                  return
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Material(
                        color: context.c.surface,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () async {
                            await context.push('/admin/galeri/${a.id}');
                            if (mounted) setState(() => _version++);
                          },
                          child: Row(
                            children: [
                              SizedBox(
                                width: 86,
                                height: 74,
                                child: BbsaImage(
                                  a.coverUrl,
                                  fallbackUrl: a.coverFullUrl,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(a.title, style: roboto(size: 16, weight: FontWeight.w700)),
                                    const SizedBox(height: 3),
                                    Text(
                                      [if (a.date != null) fmtDate(context.lang, a.date!), context.t('photos_count', {'n': a.count})].join(' · '),
                                      style: roboto(size: 13.5, color: context.c.grey),
                                    ),
                                  ],
                                ),
                              ),
                              Padding(padding: EdgeInsets.only(right: 10), child: Icon(Icons.chevron_right_rounded, color: context.c.grey)),
                            ],
                          ),
                        ),
                      ),
                    );
                },
              ),
            ),
          ),
          if (upload) SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: RedButton(label: context.t('add_album'), onPressed: _adding ? null : _add),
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
      final photos = await repo.adminPhotos(widget.id);
      if (!mounted) return;
      _album = albums.where((a) => a.id == widget.id).firstOrNull;
      _photos = photos;
      _error = _album == null ? context.tr('empty') : null;
    } on AppException catch (e) {
      if (mounted) _error = context.tr(e.code);
    }
    if (mounted) setState(() => _loading = false);
  }

  bool _addingPhotos = false;

  Future<void> _addPhotos() async {
    if (_addingPhotos) return;
    setState(() => _addingPhotos = true);
    try {
      await _pickAndUploadPhotos();
    } catch (error) {
      if (mounted) showSnack(context, _err(context, error));
    } finally {
      if (mounted) setState(() => _addingPhotos = false);
    }
  }

  Future<void> _pickAndUploadPhotos() async {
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
      useRootNavigator: true,
      context: context,
      backgroundColor: context.c.surface,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (session.allows('gallery.upload')) ListTile(
              leading: Icon(Icons.image_outlined, color: context.c.text),
              title: Text(c.t('set_cover'), style: roboto(size: 16)),
              onTap: () => Navigator.pop(c, 'cover'),
            ),
            if (session.allows('gallery.delete')) ListTile(
              leading: const Icon(Icons.delete_outline, color: C.red),
              title: Text(c.t('delete_photo'), style: roboto(size: 16, color: C.red)),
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
        await repo.saveAlbum(widget.id, title: _album!.title, date: _album!.date, coverUrl: p.path, tournamentId: _album!.tournamentId);
        if (mounted) showSnack(context, context.tr('cover_set'));
      } else {
        await repo.deletePhoto(p);
        if (mounted) showSnack(context, context.tr('deleted'));
      }
    } catch (e) {
      if (mounted) showSnack(context, _err(context, e));
    }
    if (mounted) await _load();
  }

  Future<void> _edit() async {
    final a = _album;
    if (a == null) return;
    final r = await _albumDialog(context, title: a.title, date: a.date, tournamentId: a.tournamentId);
    if (r == null || !mounted) return;
    try {
      await _repo(context).saveAlbum(a.id, title: r.$1, date: r.$2, coverUrl: a.coverPath, tournamentId: r.$3);
    } catch (e) {
      if (mounted) showSnack(context, _err(context, e));
    }
    if (mounted) await _load();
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
    final (upload, delete) = context.select(
      (Session s) => (s.allows('gallery.upload'), s.allows('gallery.delete')),
    );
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
                              style: roboto(size: 14, color: context.c.grey),
                            ),
                          ),
                          if (upload) IconButton(onPressed: _edit, icon: Icon(Icons.edit_outlined, color: context.c.text)),
                          if (delete) IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline, color: C.red)),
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
                                        BbsaImage(
                                          p.thumbUrl ?? p.url,
                                          fallbackUrl: p.url,
                                        ),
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
                    if (upload) SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        child: RedButton(
                          label: _progress == null ? context.t('add_photos') : context.t('uploading', {'p': _progress!}),
                          loading: false,
                          onPressed: _addingPhotos ? null : _addPhotos,
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}

// ------------------------------------------------------------------ people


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
  String? _position;
  DateTime? _expires = DateTime(malaysiaTime().year, 12, 31);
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
    if (_busy || !_form.currentState!.validate()) return;
    if (_position == null) {
      setState(() => _error = context.tr('bad_position'));
      return;
    }
    if (_password.text.length < 8) {
      setState(() => _error = context.tr('password_short'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final session = context.read<Session>();
    final input = NewMemberInput(
      fullName: _name.text.trim(),
      phone: _phone.text.trim(),
      email: _email.text.trim(),
      gender: _gender,
      category: _category.text.trim(),
      position: _position,
      expiresOn: _expires,
      password: _password.text,
    );
    try {
      final s = await session.repo.createMember(input);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: context.c.surface,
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
              child: Text(c.t('done'), style: roboto(size: 15, color: C.red)),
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
              context.tr('position_taken', {'holder': holder}),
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
    final canAssign = context.select((Session s) => s.allows('positions.assign'));
    return InnerScaffold(
      title: context.t('create_officer'),
      body: Form(
        key: _form,
        child: _FormBody(
          error: _error,
          action: RedButton(
            label: context.t('create_officer'),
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
                initialValue: _position,
                isExpanded: true,
                decoration: filledFieldDecoration(context, label: context.t('positions')),
                items: [
                  for (final value in positionLabels.keys)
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
              style: roboto(size: 13, color: context.c.grey),
            ),
            _DateTile(
              label: context.t('f_expires'),
              value: _expires,
              optional: true,
              onChanged: (d) => setState(() => _expires = d),
            ),
            const SizedBox(height: 6),
            _Field(_password, context.t('f_temp_password'), required: true),
            Text(
              context.t('temp_password_help'),
              style: roboto(size: 13, color: context.c.grey, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}

String _positionLabel(String? position) => positionLabels[position] ?? 'member_position_none';
