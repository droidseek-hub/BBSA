import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../core/theme.dart';

/// Bottom tabs: Home, Kejohanan, Ranking, Profil.
class TabShell extends StatelessWidget {
  const TabShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    final tabs = <(IconData, IconData, String)>[
      (Icons.home_rounded, Icons.home_outlined, 'tab_home'),
      (Icons.emoji_events, Icons.emoji_events_outlined, 'tab_kejohanan'),
      (Icons.leaderboard, Icons.leaderboard_outlined, 'tab_ranking'),
      (Icons.person, Icons.person_outline_rounded, 'tab_profil'),
    ];
    return Scaffold(
      backgroundColor: C.bg,
      body: shell,
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF07080A),
          border: Border(top: BorderSide(color: Color(0xFF1A1B1D))),
        ),
        child: SafeArea(
          top: false,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < tabs.length; i++)
                Expanded(
                  child: Semantics(
                    selected: shell.currentIndex == i,
                    button: true,
                    child: InkResponse(
                      onTap: () => shell.goBranch(
                        i,
                        initialLocation: i == shell.currentIndex,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 8,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              shell.currentIndex == i ? tabs[i].$1 : tabs[i].$2,
                              size: 27,
                              color: shell.currentIndex == i
                                  ? C.redText
                                  : C.grey,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              context.t(tabs[i].$3),
                              textAlign: TextAlign.center,
                              style: roboto(
                                size: 12.5,
                                weight: shell.currentIndex == i
                                    ? FontWeight.w500
                                    : FontWeight.w400,
                                color: shell.currentIndex == i
                                    ? C.redText
                                    : C.grey,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
