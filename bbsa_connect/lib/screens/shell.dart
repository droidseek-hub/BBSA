import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../core/theme.dart';

/// Public bottom navigation.
class TabShell extends StatelessWidget {
  const TabShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final tabs = <(IconData, IconData, String)>[
      (Icons.home_rounded, Icons.home_outlined, 'tab_home'),
      (Icons.emoji_events, Icons.emoji_events_outlined, 'tab_kejohanan'),
      (Icons.calendar_month, Icons.calendar_month_outlined, 'takwim'),
      (Icons.person, Icons.person_outline, 'tab_profil'),
    ];
    return Scaffold(
      backgroundColor: context.c.bg,
      body: shell,
      bottomNavigationBar: Container(
        key: const ValueKey('main-tabs'),
        height: 62 + bottom,
        decoration: BoxDecoration(
          color: context.c.surface,
          border: Border(top: BorderSide(color: context.c.border)),
        ),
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
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(
                        children: [
                          Icon(
                            shell.currentIndex == i ? tabs[i].$1 : tabs[i].$2,
                            size: 27,
                            color: shell.currentIndex == i
                                ? C.red
                                : context.c.grey,
                          ),
                          const SizedBox(height: 3),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                context.t(tabs[i].$3),
                                maxLines: 1,
                                style: roboto(
                                  size: 12.5,
                                  weight: shell.currentIndex == i
                                      ? FontWeight.w500
                                      : FontWeight.w400,
                                  color: shell.currentIndex == i
                                      ? C.red
                                      : context.c.grey,
                                ),
                              ),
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
    );
  }
}
