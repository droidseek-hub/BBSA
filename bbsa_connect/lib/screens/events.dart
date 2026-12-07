import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/photo_viewer.dart';
import '../widgets/tournament_date_filter.dart';

// ---------------------------------------------------------------- list
class EventsScreen extends StatefulWidget {
  const EventsScreen({super.key});
  @override
  State<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends State<EventsScreen> {
  final _filters = [const TournamentDates(), const TournamentDates()];
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    final tab = _tab;
    final dates = _filters[tab];
    return InnerScaffold(
      title: context.t('kej_title'),
      centerY: 38,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: PillTabs(
              labels: [context.t('akan_datang'), context.t('telah_selesai')],
              gap: 10,
              fontSize: 18,
              index: _tab,
              onChanged: (i) => setState(() => _tab = i),
            ),
          ),
          const SizedBox(height: 8),
          TournamentDateFilter(
            value: dates,
            onChanged: (value) => setState(() => _filters[tab] = value),
          ),
          Expanded(
            child: AsyncView<List<Tournament>>(
              key: ValueKey((tab, dates)),
              load: () => repo.tournaments(
                completed: tab == 1,
                from: dates.range?.start,
                to: dates.range?.end,
              ),
              isEmpty: (l) => l.isEmpty,
              emptyKey: 'no_events',
              builder: (context, list, reload) => RefreshIndicator(
                onRefresh: () async => reload(),
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 9),
                  itemBuilder: (context, i) => _EventCard(t: list[i]),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EventCard extends StatelessWidget {
  const _EventCard({required this.t});
  final Tournament t;

  @override
  Widget build(BuildContext context) {
    final lang = context.lang;
    return Material(
      color: C.surface,
      borderRadius: BorderRadius.circular(Ui.radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/events/${t.id}'),
        child: Padding(
          padding: Ui.pagePadding,
          child: Stack(
            children: [
              Positioned(top: 0, left: 0, child: PosterThumbnail(t.imageUrl)),
              Padding(
                padding: const EdgeInsets.only(
                  left: PosterThumbnail.width + 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 8),
                    Padding(
                      padding: EdgeInsets.zero,
                      child: Text(
                        t.title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: roboto(
                          size: 17,
                          weight: FontWeight.w600,
                          height: 1.4,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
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
                    const SizedBox(height: 17),
                    Padding(
                      padding: const EdgeInsets.only(left: 8, right: 27),
                      child: t.completed
                          ? _ResultsButton(t: t)
                          : RedButton(
                              label: context.t('daftar_sekarang'),
                              height: 44,
                              radius: 22,
                              fontSize: 17,
                              onPressed: t.registrationOpen
                                  ? () => context.push('/events/${t.id}/daftar')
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
        decoration: BoxDecoration(
          color: C.surface2,
          borderRadius: BorderRadius.circular(21),
        ),
        child: Text(
          context.t('results_pending'),
          style: roboto(size: 13.5, color: C.grey),
        ),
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
  const EventDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('event_detail'),
      body: AsyncView<(Tournament, List<TournamentResult>, bool)>(
        load: () async {
          final t = await repo.tournament(id);
          final results = t.completed
              ? await repo.results(id)
              : const <TournamentResult>[];
          final registered = t.completed ? false : await repo.isRegistered(id);
          return (t, results, registered);
        },
        builder: (context, data, _) {
          final (t, results, registered) = data;
          final lang = context.lang;
          final format = t.format == 'individu'
              ? context.t('format_individu')
              : context.t('format_beregu', {'n': t.teamSize});
          final elig = [
            if (t.activeMemberOnly)
              context.t('elig_active')
            else
              context.t('elig_all'),
            if (t.gender == 'L') context.t('elig_men'),
            if (t.gender == 'W') context.t('elig_women'),
          ].join(' · ');
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
            children: [
              if (t.imageUrl case final poster? when poster.isNotEmpty)
                Material(
                  borderRadius: BorderRadius.circular(Ui.radius),
                  clipBehavior: Clip.antiAlias,
                  child: Semantics(
                    button: true,
                    label: context.t('view_poster'),
                    child: InkWell(
                      onTap: () => showFullScreenPhoto(context, poster),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: (MediaQuery.sizeOf(context).height * .3)
                              .clamp(Ui.target, 240.0),
                        ),
                        child: BbsaImage(poster, fit: BoxFit.contain),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Text(
                t.title,
                style: roboto(size: 21, weight: FontWeight.w700, height: 1.3),
              ),
              const SizedBox(height: 14),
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
              _Info(
                icon: Icons.groups_outlined,
                label: context.t('f_format'),
                value: format,
              ),
              _Info(
                icon: Icons.confirmation_number_outlined,
                label: context.t('f_capacity'),
                value: t.capacity == null
                    ? context.t('unlimited')
                    : '${t.entries > 0 ? '${t.entries} / ' : ''}${context.t('capacity_value', {'n': t.capacity!})}',
              ),
              _Info(
                icon: Icons.verified_outlined,
                label: context.t('f_eligibility'),
                value: elig,
              ),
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
              if (!t.completed) ...[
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
                      context.t(t.registrationOpen ? 'reg_open' : 'reg_closed'),
                      style: roboto(size: 15, weight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (registered)
                  Container(
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0x221CCE61),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.check_circle, color: C.green),
                        const SizedBox(width: 8),
                        Text(
                          context.t('reg_success'),
                          style: roboto(size: 16, weight: FontWeight.w700),
                        ),
                      ],
                    ),
                  )
                else
                  RedButton(
                    label: context.t('daftar_sekarang'),
                    height: 52,
                    onPressed: t.registrationOpen
                        ? () => context.push('/events/${t.id}/daftar')
                        : null,
                  ),
              ],
              if (t.completed) ...[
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
                          if (i > 0) const Divider(height: 1, color: C.border),
                          ListTile(
                            leading: _Medal(position: results[i].position),
                            title: Text(
                              results[i].label,
                              style: roboto(size: 16, weight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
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
    this.iconColor = C.white,
  });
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
          SizedBox(
            width: 96,
            child: Text(label, style: roboto(size: 15, color: C.grey)),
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
        color: color ?? C.surface2,
        shape: BoxShape.circle,
      ),
      child: Text(
        '$position',
        style: roboto(
          size: 15,
          weight: FontWeight.w800,
          color: color == null ? C.white : const Color(0xFF3A2A06),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------- registration
class EventRegisterScreen extends StatefulWidget {
  const EventRegisterScreen({super.key, required this.id});
  final String id;
  @override
  State<EventRegisterScreen> createState() => _EventRegisterScreenState();
}

class _EventRegisterScreenState extends State<EventRegisterScreen> {
  final _team = TextEditingController();
  final _mates = <TextEditingController>[];
  bool _busy = false;
  RegistrationResult? _result;

  @override
  void dispose() {
    _team.dispose();
    for (final c in _mates) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit(Tournament t) async {
    setState(() => _busy = true);
    try {
      final r = await context.read<Session>().repo.register(
        t.id,
        teamName: t.teamSize > 1 ? _team.text.trim() : null,
        teammates: [for (final c in _mates) c.text.trim()],
      );
      if (mounted) setState(() => _result = r);
    } on AppException catch (error) {
      if (mounted) {
        setState(
          () => _result = RegistrationResult(ok: false, code: error.code),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _result = const RegistrationResult(
            ok: false,
            code: 'error_generic',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _message(RegistrationResult r) {
    final no = r.memberNo ?? '';
    return switch (r.code) {
      'closed' => context.t('reg_closed_msg'),
      'full' => context.t('reg_full'),
      'inactive' => context.t('reg_inactive', {'no': no}),
      'gender' => context.t('reg_gender', {'no': no}),
      'already_registered' => context.t('reg_already', {'no': no}),
      'team_size' => context.t('reg_team_size', {'n': r.teamSize ?? 0}),
      'teammate_not_found' => context.t('reg_teammate_nf', {'no': no}),
      'duplicate_player' => context.t('reg_duplicate', {'no': no}),
      'error_network' => context.t('error_network'),
      _ => appErrorMessage(context, AppException(r.code ?? 'error_generic')),
    };
  }

  @override
  Widget build(BuildContext context) {
    final session = context.read<Session>();
    final me = context.watch<Session>().member!;
    return InnerScaffold(
      title: context.t('register_title'),
      body: AsyncView<Tournament>(
        load: () => session.repo.tournament(widget.id),
        builder: (context, t, _) {
          while (_mates.length < t.teamSize - 1) {
            _mates.add(TextEditingController());
          }
          final r = _result;
          if (r != null && r.ok) {
            return MessageView(
              icon: Icons.check_circle,
              color: C.green,
              text:
                  '${context.t('reg_success')}\n\n${context.t('reg_success_body', {'event': t.title})}',
              actionLabel: context.t('done'),
              onAction: () => context.pop(),
            );
          }
          return FormLayout(
            fields: ListView(
              padding: Ui.pagePadding,
              children: [
                Text(
                  t.title,
                  style: roboto(size: 19, weight: FontWeight.w700, height: 1.3),
                ),
                const SizedBox(height: 6),
                Text(
                  t.format == 'individu'
                      ? context.t('format_individu')
                      : context.t('format_beregu', {'n': t.teamSize}),
                  style: roboto(size: 15, color: C.grey),
                ),
                const SizedBox(height: 20),
                if (t.teamSize > 1) ...[
                  DarkField(
                    controller: _team,
                    hint: context.t('team_name'),
                    icon: Icons.flag_outlined,
                  ),
                  const SizedBox(height: 12),
                ],
                Container(
                  height: 60,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    color: C.surface,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.person, color: C.red),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          '${context.t('player_you')}: ${me.memberNo}',
                          style: roboto(size: 16, weight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
                for (var i = 0; i < _mates.length; i++) ...[
                  const SizedBox(height: 12),
                  DarkField(
                    controller: _mates[i],
                    hint: context.t('teammate', {'n': i + 2}),
                    icon: Icons.person_outline,
                  ),
                ],
                if (r != null && !r.ok) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0x33E00F14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: C.red.withValues(alpha: 0.6)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.t('reg_failed'),
                          style: roboto(size: 15, weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(_message(r), style: roboto(size: 14)),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            actions: RedButton(
              label: context.t('confirm_register'),
              loading: _busy,
              onPressed: () => _submit(t),
            ),
          );
        },
      ),
    );
  }
}
