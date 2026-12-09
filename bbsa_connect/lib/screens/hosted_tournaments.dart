import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../data/clubs_api.dart';
import '../data/models.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/tournament_info.dart';

class HostedTournamentsScreen extends StatelessWidget {
  const HostedTournamentsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('hosted_tournaments'),
      body: AsyncView<List<Tournament>>(
        load: repo.hostedTournaments,
        refreshable: true,
        isEmpty: (rows) => rows.isEmpty,
        emptyKey: 'hosted_empty',
        beforeRefresh: context.read<Session>().refreshCachedData,
        builder: (context, rows, _) => ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          itemCount: rows.length,
          itemBuilder: (context, index) {
            final tournament = rows[index];
            return Card(
              child: ListTile(
                title: Text(tournament.title),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fmtRange(
                        context.lang,
                        tournament.startsOn,
                        tournament.endsOn,
                      ),
                    ),
                    if (tournament.cancelled)
                      CancelledStatus(reason: tournament.cancelReason)
                    else
                      Chip(
                        label: Text(
                          context.t(
                            tournament.completed
                                ? 'calendar_completed'
                                : 'calendar_upcoming',
                          ),
                        ),
                      ),
                  ],
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    context.push('/kejohanan-anjuran/${tournament.id}'),
              ),
            );
          },
        ),
      ),
    );
  }
}

class HostedTournamentScreen extends StatelessWidget {
  const HostedTournamentScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('hosted_tournaments'),
      body: AsyncView<(Tournament, Club?)>(
        load: () async => (await repo.tournament(id), await repo.myClub()),
        builder: (context, data, _) {
          final (tournament, club) = data;
          final active = club?.state == 'aktif' || club?.state == 'tamat';
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              ListTile(
                title: Text(tournament.title),
                subtitle: Text(
                  fmtRange(
                    context.lang,
                    tournament.startsOn,
                    tournament.endsOn,
                  ),
                ),
              ),
              if (tournament.cancelled)
                CancelledStatus(reason: tournament.cancelReason),
              if (!active) ListTile(title: Text(context.t('host_inactive'))),
              if (active)
                ListTile(
                  leading: const Icon(Icons.groups_outlined),
                  title: Text(context.t('entries_title')),
                  onTap: () =>
                      context.push('/kejohanan-anjuran/$id/penyertaan'),
                ),
              if (active)
                ListTile(
                  leading: const Icon(Icons.leaderboard_outlined),
                  title: Text(context.t('results_title')),
                  onTap: () => context.push('/kejohanan-anjuran/$id/keputusan'),
                ),
            ],
          );
        },
      ),
    );
  }
}
