import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../data/clubs_api.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/tournament_info.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  int? _year;
  bool _completed = false;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    final now = DateTime.now().year;
    return InnerScaffold(
      title: context.t('takwim'),
      showBack: false,
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PillTabs(
              labels: [
                context.t('calendar_upcoming'),
                context.t('calendar_completed'),
              ],
              index: _completed ? 1 : 0,
              onChanged: (i) => setState(() => _completed = i == 1),
            ),
            DropdownButton<int>(
              isExpanded: true,
              value: _year ?? 0,
              onChanged: (year) =>
                  setState(() => _year = year == 0 ? null : year),
              items: [
                DropdownMenuItem(value: 0, child: Text(context.t('dates_all'))),
                for (var year = now; year < now + 5; year++)
                  DropdownMenuItem(value: year, child: Text('$year')),
              ],
            ),
            Expanded(
              child: AsyncView<(List<CalendarTournament>, Map<String, String?>)>(
                key: ValueKey(_year),
                refreshable: true,
                skeleton: true,
                beforeRefresh: context.read<Session>().refreshCachedData,
                load: () async {
                  final rows = await repo.takwim(_year);
                  final clubs = rows.any((row) => row.hostName != 'BBSA')
                      ? await repo.publicClubs()
                      : const <PublicClub>[];
                  final logos = <String, String?>{};
                  for (final club in clubs) {
                    // Takwim supplies a name only. Use initials for ambiguous names.
                    logos.update(
                      club.name,
                      (_) => null,
                      ifAbsent: () => club.logoPath,
                    );
                  }
                  return (rows, logos);
                },
                builder: (context, data, _) {
                  final (rows, logos) = data;
                  final filtered = rows
                      .where((row) => row.completed == _completed)
                      .toList();
                  if (filtered.isEmpty) {
                    return ListView(
                      children: [
                        MessageView(
                          icon: Icons.inbox_outlined,
                          text: context.t('empty'),
                        ),
                      ],
                    );
                  }
                  return ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final row = filtered[index];
                      return Card(
                        child: ListTile(
                          title: Text(row.title),
                          onTap: () => context.push('/events/${row.id}'),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                [
                                  fmtRange(context.lang, row.start, row.end),
                                  row.venue,
                                  if (row.category case final category?)
                                    context.t('category_$category'),
                                  for (final winner in row.winners)
                                    "${context.t('calendar_place', {'n': winner.position})} · ${winner.label}",
                                ].join('\n'),
                              ),
                              HostLabel(
                                name: row.hostName,
                                logoPath: logos[row.hostName],
                                bbsa: row.hostName == 'BBSA',
                              ),
                              if (row.cancelled)
                                CancelledStatus(reason: row.note),
                              if (row.completed && row.albumId != null)
                                TournamentPhotosButton(
                                  albumId: row.albumId!,
                                  title: row.title,
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
