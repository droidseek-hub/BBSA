import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../state/session.dart';
import '../widgets/common.dart';

class RankingScreen extends StatefulWidget {
  const RankingScreen({super.key});
  @override
  State<RankingScreen> createState() => _RankingScreenState();
}

class _RankingScreenState extends State<RankingScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('ranking_title'),
      centerY: 38,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: PillTabs(
              labels: [context.t('lelaki'), context.t('wanita')],
              index: _tab,
              onChanged: (i) => setState(() => _tab = i),
            ),
          ),
          Container(
            height: 72,
            padding: const EdgeInsets.only(bottom: 14),
            alignment: Alignment.bottomCenter,
            child: Row(
              children: [
                const SizedBox(width: 38, child: SizedBox()),
                SizedBox(
                  width: 41,
                  child: Text(
                    '#',
                    style: roboto(size: 17.5, weight: FontWeight.w500),
                  ),
                ),
                Expanded(
                  child: Text(
                    context.t('nama_pemain'),
                    style: roboto(size: 17.5, weight: FontWeight.w500),
                  ),
                ),
                Text(
                  context.t('mata'),
                  style: roboto(size: 17.5, weight: FontWeight.w500),
                ),
                const SizedBox(width: 23),
              ],
            ),
          ),
          Expanded(
            child: AsyncView<List<RankingEntry>>(
              key: ValueKey(_tab),
              load: () => repo.rankings(_tab == 0 ? 'L' : 'W'),
              isEmpty: (items) => items.isEmpty,
              builder: (context, list, reload) => RefreshIndicator(
                onRefresh: () async => reload(),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  children: [
                    ListTile(
                      title: Text(
                        context.t('ranking_season', {
                          'year':
                              list.firstOrNull?.season ?? DateTime.now().year,
                        }),
                      ),
                    ),
                    Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: C.surface,
                        borderRadius: BorderRadius.circular(Ui.radius),
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < list.length; i++) ...[
                            if (i > 0)
                              const Divider(
                                height: 1,
                                thickness: 1,
                                color: Color(0xFF262626),
                              ),
                            _Row(e: list[i]),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.e});
  final RankingEntry e;

  @override
  Widget build(BuildContext context) {
    final medal = switch (e.rank) {
      1 => C.gold,
      2 => C.silver,
      3 => C.bronze,
      _ => null,
    };
    return SizedBox(
      height: 60,
      child: Row(
        children: [
          SizedBox(
            width: 57,
            child: Center(
              child: medal == null
                  ? Text(
                      '${e.rank}',
                      style: roboto(size: 18, weight: FontWeight.w600),
                    )
                  : Container(
                      width: 35,
                      height: 35,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: medal,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: medal.withValues(alpha: 0.35),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                      child: Text(
                        '${e.rank}',
                        style: roboto(
                          size: 15,
                          weight: FontWeight.w800,
                          color: C.ink,
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              e.name,
              overflow: TextOverflow.ellipsis,
              style: roboto(size: 18.8, weight: FontWeight.w600),
            ),
          ),
          Text(
            '${e.points}',
            style: roboto(size: 18.8, weight: FontWeight.w700),
          ),
          const SizedBox(width: 21),
        ],
      ),
    );
  }
}
