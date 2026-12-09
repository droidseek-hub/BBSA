import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../data/clubs_api.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/photo_viewer.dart';
import '../widgets/tournament_date_filter.dart';
import '../widgets/tournament_info.dart';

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

  @override
  void didUpdateWidget(covariant EventsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.category != null && widget.category != oldWidget.category) {
      _tab = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    final category = categorySizes.containsKey(widget.category)
        ? widget.category
        : null;
    final tab = _tab;
    final dates = _filters[tab];
    return InnerScaffold(
      title: context.t('kej_title'),
      centerY: 38,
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
          TournamentDateFilter(
            value: dates,
            onChanged: (value) => setState(() => _filters[tab] = value),
          ),
          if (category != null)
            InputChip(
              label: Text(context.t('category_$category')),
              onDeleted: () => context.go('/kejohanan'),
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
              builder: (context, list, _) => ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(height: 9),
                itemBuilder: (context, i) => EventCard(t: list[i]),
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
    return Material(
      color: const Color(0xFF121212),
      borderRadius: BorderRadius.circular(15),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/events/${t.id}'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 3, 8),
          child: Stack(
            children: [
              Positioned(top: 0, left: 0, child: PosterThumbnail(t.imageUrl)),
              Padding(
                padding: const EdgeInsets.only(left: 108),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 13),
                    Padding(
                      padding: EdgeInsets.zero,
                      child: Text(
                        t.title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: roboto(
                          size: 20,
                          weight: FontWeight.w700,
                          height: 1.4,
                        ),
                      ),
                    ),
                    const SizedBox(height: 13),
                    Row(
                      children: [
                        const Icon(
                          Icons.calendar_month_outlined,
                          size: 19,
                          color: C.white,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            fmtRange(lang, t.startsOn, t.endsOn),
                            style: roboto(size: 17),
                          ),
                        ),
                        Transform.translate(
                          offset: const Offset(5, 0),
                          child: const Icon(
                            Icons.arrow_forward,
                            size: 25,
                            color: C.red,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(Icons.location_on, size: 20, color: C.red),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(
                            t.venueShort,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: roboto(size: 16.5),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TournamentHost(tournament: t),
                    if (t.cancelled) CancelledStatus(reason: t.cancelReason),
                    if (!t.cancelled) const SizedBox(height: 17),
                    if (!t.cancelled) Padding(
                      padding: const EdgeInsets.only(left: 8, right: 27),
                      child: t.completed
                          ? _ResultsButton(t: t)
                          : RedButton(
                              label: context.t('register_team'),
                              height: 44,
                              radius: 22,
                              fontSize: 17,
                              onPressed: t.registrationOpen
                                  ? () => context.push('/events/${t.id}')
                                  : null,
                            ),
                    ),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResultsButton extends StatelessWidget {
  const _ResultsButton({required this.t});
  final Tournament t;

  @override
  Widget build(BuildContext context) {
    if (!t.resultsPublished) {
      return Container(
        height: 42,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: C.surface2, borderRadius: BorderRadius.circular(21)),
        child: Text(context.t('results_pending'), style: roboto(size: 13.5, color: C.grey)),
      );
    }
    return RedButton(
      label: context.t('lihat_keputusan'),
      height: 42,
      radius: 21,
      fontSize: 16.5,
      onPressed: () => context.push('/events/${t.id}'),
    );
  }
}

// --------------------------------------------------------------- detail
class EventDetailScreen extends StatelessWidget {
  const EventDetailScreen({super.key, required this.id, this.initial});
  final String id;
  final Tournament? initial;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('event_detail'),
      body:
          AsyncView<
            (Tournament, List<TournamentResult>, List<PublicEntry>, String?)
          >(
            load: () async {
              final t = initial ?? await repo.tournament(id);
              final results = t.resultsPublished
                  ? await repo.results(id)
                  : const <TournamentResult>[];
              final entries = await repo.publicEntries(id);
              final album = t.completed
                  ? await repo.tournamentAlbum(id, t.startsOn.year)
                  : null;
              return (t, results, entries, album);
            },
            builder: (context, data, reload) {
              final (t, results, entries, album) = data;
              final lang = context.lang;
              return CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                    sliver: SliverList.list(
                      children: [
                        if (t.imageUrl case final poster?
                            when poster.isNotEmpty)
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
                        if (t.cancelled)
                          CancelledStatus(reason: t.cancelReason),
                        _Info(
                          icon: Icons.calendar_month_outlined,
                          label: context.t('f_date'),
                          value: fmtRange(
                            lang,
                            t.startsOn,
                            t.endsOn,
                            long: true,
                          ),
                        ),
                        _Info(
                          icon: Icons.location_on,
                          label: context.t('f_venue'),
                          value: t.venue,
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
                              color: const Color(0xFFD0D0D0),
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
                                color: t.registrationOpen ? C.green : C.grey,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                context.t(
                                  t.registrationOpen
                                      ? 'reg_open'
                                      : 'reg_closed',
                                ),
                                style: roboto(
                                  size: 15,
                                  weight: FontWeight.w600,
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
                                    final saved = await context.push<bool>(
                                      '/events/${t.id}/daftar',
                                    );
                                    if (saved == true && context.mounted) {
                                      showSnack(
                                        context,
                                        context.tr('entry_saved'),
                                      );
                                      reload();
                                    }
                                  }
                                : null,
                          ),
                        ],
                        const SizedBox(height: 16),
                        Text(
                          context.t('registered_teams'),
                          style: roboto(size: 18, weight: FontWeight.w700),
                        ),
                        if (entries.isEmpty) Text(context.t('empty')),
                      ],
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    sliver: SliverList.builder(
                      itemCount: entries.length,
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        return ListTile(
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
                            TournamentPhotosButton(
                              albumId: album,
                              title: t.title,
                            ),
                          Text(
                            context.t('results'),
                            style: roboto(size: 18, weight: FontWeight.w700),
                          ),
                          const SizedBox(height: 10),
                          if (results.isEmpty)
                            Text(
                              context.t('results_pending'),
                              style: roboto(size: 15, color: C.grey),
                            )
                          else
                            Container(
                              decoration: BoxDecoration(
                                color: C.surface,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Column(
                                children: [
                                  for (var i = 0; i < results.length; i++) ...[
                                    if (i > 0)
                                      const Divider(height: 1, color: C.border),
                                    ListTile(
                                      leading: _Medal(
                                        position: results[i].position,
                                      ),
                                      title: Text(
                                        results[i].label,
                                        style: roboto(
                                          size: 16,
                                          weight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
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
  const _Info({required this.icon, required this.label, required this.value, this.iconColor = C.white});
  final IconData icon;
  final String label;
  final String value;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(width: 12),
          SizedBox(width: 96, child: Text(label, style: roboto(size: 15, color: C.grey))),
          Expanded(child: Text(value, style: roboto(size: 15, weight: FontWeight.w500))),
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
    final color = switch (position) { 1 => C.gold, 2 => C.silver, 3 => C.bronze, _ => null };
    return Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color ?? C.surface2, shape: BoxShape.circle),
      child: Text('$position', style: roboto(size: 15, weight: FontWeight.w800, color: color == null ? C.white : const Color(0xFF3A2A06))),
    );
  }
}
