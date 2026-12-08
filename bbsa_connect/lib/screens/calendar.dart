import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../data/clubs_api.dart';
import '../state/session.dart';
import '../widgets/common.dart';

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
                for (var year = now + 5; year >= 2000; year--)
                  DropdownMenuItem(value: year, child: Text('$year')),
              ],
            ),
            Expanded(
              child: AsyncView<List<CalendarTournament>>(
                key: ValueKey(_year),
                load: () => repo.takwim(_year),
                builder: (context, rows, _) {
                  final filtered = rows
                      .where((row) => row.completed == _completed)
                      .toList();
                  if (filtered.isEmpty) {
                    return MessageView(
                      icon: Icons.inbox_outlined,
                      text: context.t('empty'),
                    );
                  }
                  return ListView(
                    children: [
                      for (final row in filtered)
                        Card(
                          child: ListTile(
                            title: Text(row.title),
                            onTap: () => context.push('/events/${row.id}'),
                            subtitle: Text(
                              [
                                fmtRange(context.lang, row.start, row.end),
                                row.venue,
                                if (row.category case final category?)
                                  context.t('category_$category'),
                                for (final winner in row.winners)
                                  "${context.t('calendar_place', {'n': winner.position})} · ${winner.label}",
                              ].join('\n'),
                            ),
                          ),
                        ),
                    ],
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
