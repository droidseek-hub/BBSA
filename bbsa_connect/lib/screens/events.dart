import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../data/clubs_api.dart';
import '../data/repository.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/photo_viewer.dart';
import '../widgets/team_search.dart';
import '../widgets/tournament_date_filter.dart';
import '../widgets/tournament_info.dart';
import 'entry_payment.dart';
import 'public_registration.dart';

// ---------------------------------------------------------------- list
class EventsScreen extends StatefulWidget {
  const EventsScreen({super.key, this.category});
  final String? category;
  @override
  State<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends State<EventsScreen> {
  final _filters = [const TournamentDates(), const TournamentDates()];
  int _tab = 0;
  String? _category;
  bool _categoryChanged = false;

  @override
  void didUpdateWidget(covariant EventsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.category != null && widget.category != oldWidget.category) {
      _tab = 0;
      _categoryChanged = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    final category = _categoryChanged
        ? _category
        : categorySizes.containsKey(widget.category)
        ? widget.category
        : null;
    final tab = _tab;
    final dates = _filters[tab];
    return InnerScaffold(
      title: context.t('kej_title'),
      showBack:
          GoRouter.maybeOf(context) == null ||
          GoRouterState.of(context).matchedLocation != '/kejohanan',
      action: TournamentDateFilter(
        value: dates,
        compact: true,
        onChanged: (value) => setState(() => _filters[tab] = value),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 5, 16, 0),
            child: PillTabs(
              labels: [context.t('akan_datang'), context.t('telah_selesai')],
              gap: 10,
              fontSize: 18,
              index: _tab,
              onChanged: (i) => setState(() => _tab = i),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            child: Row(
              spacing: 8,
              children: [
                for (final value in [null, ...categorySizes.keys])
                  FilterPill(
                    label: context.t(
                      value == null ? 'dates_all' : 'category_$value',
                    ),
                    selected: category == value,
                    onTap: () => setState(() {
                      _categoryChanged = true;
                      _category = value;
                    }),
                  ),
              ],
            ),
          ),
          Expanded(
            child: AsyncView<List<Tournament>>(
              key: ValueKey((tab, dates, category)),
              beforeRefresh: context.read<Session>().refreshCachedData,
              load: () async {
                final list = await repo.tournaments(
                  completed: tab == 1,
                  from: dates.range?.start,
                  to: dates.range?.end,
                );
                return category == null
                    ? list
                    : list.where((t) => t.category == category).toList();
              },
              isEmpty: (l) => l.isEmpty,
              emptyKey: 'no_events',
              refreshable: true,
              skeleton: true,
              builder: (context, list, _) => ListView.separated(
                key: PageStorageKey(('events', tab, category)),
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(height: 9),
                itemBuilder: (context, i) =>
                    EventCard(key: ValueKey(list[i].id), t: list[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class EventCard extends StatelessWidget {
  const EventCard({super.key, required this.t});
  final Tournament t;

  @override
  Widget build(BuildContext context) {
    final lang = context.lang;
    final fee = formatFee(t.entryFee, lang: lang);
    final full = t.capacity != null && t.entries >= t.capacity!;
    final status = t.cancelled
        ? 'cancelled'
        : full
        ? 'registration_full'
        : t.registrationOpens?.isAfter(DateTime.now()) == true
        ? 'registration_not_yet'
        : 'registration_closed_short';
    void open() => context.push('/events/${t.id}', extra: t);
    return SurfaceCard(
      onTap: open,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 91,
                height: 147,
                child: BbsaImage(
                  t.imageUrl?.isNotEmpty == true
                      ? t.imageUrl
                      : 'asset:featured',
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 7,
                  children: [
                    Text(
                      t.title,
                      style: roboto(size: 17, weight: FontWeight.w700),
                    ),
                    Row(
                      spacing: 6,
                      children: [
                        const Icon(
                          Icons.calendar_month,
                          color: C.red,
                          size: 17,
                        ),
                        Expanded(
                          child: Text(
                            fmtRange(lang, t.startsOn, t.endsOn),
                            style: roboto(size: 13, color: context.c.grey),
                          ),
                        ),
                        const Icon(Icons.arrow_forward, color: C.red, size: 19),
                      ],
                    ),
                    Row(
                      spacing: 6,
                      children: [
                        const Icon(Icons.location_on, color: C.red, size: 17),
                        Expanded(
                          child: Text(
                            t.venueShort,
                            style: roboto(size: 13, color: context.c.grey),
                          ),
                        ),
                      ],
                    ),
                    if (fee != null)
                      Row(
                        spacing: 6,
                        children: [
                          const Icon(Icons.payments_outlined, color: C.red, size: 17),
                          Expanded(child: Text(
                            t.entryFee == 0 ? context.t('entry_fee_free')
                                : context.t('entry_fee_paid', {'amount': fee}),
                            style: roboto(size: 13, color: context.c.grey),
                          )),
                        ],
                      ),
                    TournamentHost(tournament: t),
                    if (t.resultsPublished)
                      RedButton(
                        label: context.t('lihat_keputusan'),
                        height: 44,
                        radius: 24,
                        fontSize: 13,
                        onPressed: () =>
                            context.push('/events/${t.id}/keputusan'),
                      )
                    else if (t.completed && !t.cancelled)
                      Text(
                        context.t('results_pending'),
                        style: roboto(color: context.c.grey),
                      )
                    else if (t.registrationOpen && !full)
                      _RegistrationAction(tournament: t)
                    else
                      Text(context.t(status), style: roboto(color: context.c.grey)),
                    if (t.cancelled && t.cancelReason?.isNotEmpty == true)
                      Text(t.cancelReason!, style: roboto(color: context.c.grey)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RegistrationAction extends StatelessWidget {
  const _RegistrationAction({required this.tournament});
  final Tournament tournament;

  @override
  Widget build(BuildContext context) {
    final capacity = tournament.capacity;
    if (capacity == null) return _registerButton(context);

    final repo = context.read<Session>().repo;
    return AsyncView<bool>(
      key: ObjectKey(tournament),
      load: () async {
        try {
          final entries = await repo.publicEntries(tournament.id);
          return entries.length >= capacity;
        } on AppException {
          // Registration still validates capacity on the server.
          return false;
        }
      },
      placeholderFrame: (_) => const SizedBox(height: 44),
      builder: (context, full, reload) => full
          ? Text(context.t('registration_full'), style: roboto(color: context.c.grey))
          : _registerButton(context, reload),
    );
  }

  Widget _registerButton(BuildContext context, [VoidCallback? reload]) =>
      RedButton(
        label: context.t('register_now'),
        height: 44,
        radius: 24,
        fontSize: 13,
        onPressed: () async {
          final saved = await context.push<RegistrationResult>(
            '/events/${tournament.id}/daftar',
          );
          if (saved != null && context.mounted) {
            if (saved == RegistrationResult.registered) {
              showSnack(context, context.tr('entry_saved'));
            }
            reload?.call();
          }
        },
      );
}

// --------------------------------------------------------------- detail
class EventDetailScreen extends StatefulWidget {
  const EventDetailScreen({super.key, required this.id, this.initial});
  final String id;
  final Tournament? initial;

  @override
  State<EventDetailScreen> createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends State<EventDetailScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _first = true;
  String get id => widget.id;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('event_detail'),
      body: AsyncView<(Tournament, List<PublicEntry>, String?, List<SavedEntry>)>(
        skeleton: true,
        refreshable: true,
        load: () async {
          final initial = _first ? widget.initial : null;
          _first = false;
          final t = initial ?? await repo.tournament(id);
          final entries = await repo.publicEntries(id);
          final album = t.completed
              ? await repo.tournamentAlbum(id, t.startsOn.year)
              : null;
          return (t, entries, album, await SavedEntry.forTournament(id));
        },
        builder: (context, data, reload) {
          final (t, entries, album, savedEntries) = data;
          final searchable = entries.length > 10;
          final query = TeamQuery(searchable ? _search.text : '');
          final shown = entries.indexed.where((row) =>
              query.matches([row.$2.name, ...row.$2.players])).toList();
          final lang = context.lang;
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                sliver: SliverList.list(
                  children: [
                    if (t.imageUrl case final poster? when poster.isNotEmpty)
                      Material(
                        borderRadius: BorderRadius.circular(15),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => showFullScreenPhoto(context, poster),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight:
                                  MediaQuery.sizeOf(context).height * .45,
                            ),
                            child: BbsaImage(poster, fit: BoxFit.contain),
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      t.title,
                      style: roboto(
                        size: 21,
                        weight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TournamentHost(tournament: t),
                    if (t.cancelled) CancelledStatus(reason: t.cancelReason),
                    _Info(
                      icon: Icons.calendar_month_outlined,
                      label: context.t('f_date'),
                      value: fmtRange(lang, t.startsOn, t.endsOn, long: true),
                    ),
                    _Info(
                      icon: Icons.location_on,
                      label: context.t('f_venue'),
                      value: t.venue,
                      iconColor: C.red,
                    ),
                    if (formatFee(t.entryFee, lang: lang) case final fee?)
                      _Info(
                        icon: Icons.payments_outlined,
                        label: context.t('entry_fee'),
                        value: fee,
                        iconColor: C.red,
                      ),
                    if (t.category case final category?)
                      _Info(
                        icon: Icons.groups_outlined,
                        label: context.t('category'),
                        value: context.t('category_$category'),
                      ),
                    _Info(
                      icon: Icons.confirmation_number_outlined,
                      label: context.t('f_capacity'),
                      value: t.capacity == null
                          ? context.t('unlimited')
                          : '${entries.isNotEmpty ? '${entries.length} / ' : ''}${context.t('capacity_value', {'n': t.capacity!})}',
                    ),
                    if (t.category case final category?)
                      Text(context.t('rule_$category')),
                    if (t.description.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        t.description,
                        style: roboto(
                          size: 15,
                          color: context.isLight ? context.c.grey : const Color(0xFFD0D0D0),
                          height: 1.45,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    if (!t.completed && !t.cancelled) ...[
                      Row(
                        children: [
                          Icon(
                            t.registrationOpen
                                ? Icons.lock_open_rounded
                                : Icons.lock_outline_rounded,
                            size: 18,
                            color: t.registrationOpen ? C.green : context.c.grey,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              context.t(
                                t.registrationOpen ? 'reg_open' : 'reg_closed',
                              ),
                              style: roboto(size: 15, weight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      RedButton(
                        label: context.t('register_team'),
                        height: 52,
                        onPressed: t.registrationOpen
                            ? () async {
                                final saved = await context.push<RegistrationResult>(
                                  '/events/${t.id}/daftar',
                                );
                                if (saved != null && context.mounted) {
                                  if (saved == RegistrationResult.registered) {
                                    showSnack(context, context.tr('entry_saved'));
                                  }
                                  reload();
                                }
                              }
                            : null,
                      ),
                    ],
                    const SizedBox(height: 16),
                  ],
                ),
              ),
              if (savedEntries.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  sliver: DecoratedSliver(
                    decoration: BoxDecoration(
                      color: context.c.surface,
                      border: Border.all(color: context.c.border),
                      borderRadius: BorderRadius.circular(15),
                    ),
                    sliver: SliverList.builder(
                      itemCount: savedEntries.length + 1,
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          return ListTile(title: Text(local(context, 'Pendaftaran saya', 'My registrations')));
                        }
                        final entry = savedEntries[index - 1];
                        return ListTile(
                          key: ValueKey(entry.id),
                          title: Text(entry.team),
                          subtitle: AsyncView<String>(
                            load: () async {
                              try {
                                final payment = await repo.entryPayment('entry_payment_details', entry.id, entry.code);
                                return payment['cancelled'] == true ? 'cancelled' : '';
                              } on AppException catch (error) {
                                if (error.code != 'not_found') rethrow;
                                await entry.remove();
                                return 'not_found';
                              }
                            },
                            builder: (context, status, _) => Text(switch (status) {
                              'cancelled' => cancelledRegistrationMessage(context),
                              'not_found' => paymentError(context, const AppException('not_found')),
                              _ => local(context, 'Bayar / Lihat status', 'Pay / View status'),
                            }),
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.push(entry.route),
                        );
                      },
                    ),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                sliver: SliverList.list(
                  children: [
                    Text(
                      context.t('registered_teams'),
                      style: roboto(size: 18, weight: FontWeight.w700),
                    ),
                    if (entries.isEmpty) Text(context.t('empty')),
                    if (searchable)
                      TeamSearch(
                        public: true,
                        controller: _search,
                        count: shown.length,
                        onChanged: () => setState(() {}),
                      ),
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                sliver: SliverList.builder(
                  itemCount: shown.length,
                  itemBuilder: (context, index) {
                    final (original, entry) = shown[index];
                    return ListTile(
                      leading: Text('${original + 1}.'),
                      title: Text(entry.name),
                      subtitle: Text(entry.players.join(', ')),
                    );
                  },
                ),
              ),
              if (t.completed || t.resultsPublished)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  sliver: SliverList.list(
                    children: [
                      if (album != null)
                        TournamentPhotosButton(albumId: album, title: t.title),
                      if (t.resultsPublished)
                        RedButton(
                          label: context.t('lihat_keputusan'),
                          onPressed: () =>
                              context.push('/events/$id/keputusan'),
                        )
                      else
                        Text(
                          context.t('results_pending'),
                          style: roboto(color: context.c.grey),
                        ),
                    ],
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          );
        },
      ),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info({
    required this.icon,
    required this.label,
    required this.value,
    this.iconColor,
  });
  final IconData icon;
  final String label;
  final String value;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: iconColor ?? context.c.text),
          const SizedBox(width: 12),
          SizedBox(
            width: 96,
            child: Text(label, style: roboto(size: 15, color: context.c.grey)),
          ),
          Expanded(
            child: Text(
              value,
              style: roboto(size: 15, weight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

class _Medal extends StatelessWidget {
  const _Medal({required this.position});
  final int position;

  @override
  Widget build(BuildContext context) {
    final color = switch (position) {
      1 => C.gold,
      2 => C.silver,
      3 => C.bronze,
      _ => null,
    };
    return Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color ?? Colors.transparent,
        shape: BoxShape.circle,
      ),
      child: Text(
        '$position',
        style: roboto(
          size: 15,
          weight: FontWeight.w800,
          color: color == null ? context.c.text : const Color(0xFF3A2A06),
        ),
      ),
    );
  }
}

Color _placeColor(int place) => switch (place) {
  1 => C.gold,
  2 => C.silver,
  _ => C.bronze,
};

class TournamentResultsScreen extends StatelessWidget {
  const TournamentResultsScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('results_title'),
      body: AsyncView<(Tournament, List<TournamentResult>)>(
        refreshable: true,
        skeleton: true,
        load: () async {
          final t = await repo.tournament(id);
          final rows = t.resultsPublished
              ? await repo.results(id)
              : <TournamentResult>[];
          return (
            t,
            [...rows]..sort((a, b) => a.position.compareTo(b.position)),
          );
        },
        builder: (context, data, _) {
          final (t, rows) = data;
          final places = {for (final row in rows) row.position: row};
          return CustomScrollView(
            physics: alwaysScrollablePhysics(context),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    spacing: 10,
                    children: [
                      if (rows.isNotEmpty)
                        Text(
                          context.t('winners_congrats'),
                          textAlign: TextAlign.center,
                          style: roboto(
                            size: 19,
                            color: C.gold,
                            weight: FontWeight.w800,
                          ),
                        ),
                      Text(
                        t.title,
                        textAlign: TextAlign.center,
                        style: roboto(size: 15, color: context.c.grey),
                      ),
                      if (rows.isEmpty)
                        Text(context.t('results_pending'))
                      else ...[
                        const SizedBox(height: 10),
                        Row(
                          spacing: 8,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (final place in [2, 1, 3])
                              if (places[place] case final row?)
                                Expanded(
                                  child: SurfaceCard(
                                    key: ValueKey('podium-$place'),
                                    color: Color.alphaBlend(
                                      _placeColor(place).withValues(alpha: .19),
                                      context.c.surface,
                                    ),
                                    border: _placeColor(place),
                                    child: Padding(
                                      padding: EdgeInsets.fromLTRB(
                                        6,
                                        place == 1 ? 27 : 14,
                                        6,
                                        14,
                                      ),
                                      child: Column(
                                        spacing: 12,
                                        children: [
                                          _Medal(position: place),
                                          Text(
                                            row.label,
                                            textAlign: TextAlign.center,
                                            style: roboto(
                                              size: 14,
                                              weight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SurfaceCard(
                          child: ListTile(
                            title: SectionLabel(context.t('full_results')),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverList.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    final place = row.position <= 4
                        ? context.t('result_place_${row.position}')
                        : context.t('result_place_n', {'n': row.position});
                    return ColoredBox(
                      color: context.c.surface,
                      child: Column(
                        children: [
                          ListTile(
                            leading: _Medal(position: row.position),
                            title: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: row.label,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  TextSpan(
                                    text: ' ($place)',
                                    style: TextStyle(color: context.c.grey),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (index < rows.length - 1)
                            Divider(height: 1, color: context.c.border),
                        ],
                      ),
                    );
                  },
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverToBoxAdapter(
                  child: RedButton(
                    label: context.t('back_to_events'),
                    onPressed: () => context.go('/kejohanan'),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
