import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../state/session.dart';
import '../widgets/app_update.dart';
import '../widgets/common.dart';

/// Side menu opened by the Home hamburger. Holds the language switch.
class BbsaDrawer extends StatelessWidget {
  const BbsaDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.read<Session>();
    final (
      clubNo,
      position,
      isClub,
      hasNotices,
      scan,
      admin,
      signedIn,
      accessPending,
    ) = context.select(
      (Session s) => (
        s.clubNo,
        s.position,
        s.isClub,
        s.hasNotifications,
        s.allows('card.scan'),
        s.hasAdminAccess,
        s.signedIn,
        s.accessPending,
      ),
    );
    final settings = context.watch<AppSettings>();
    final updater = context.read<AppUpdateController?>();

    void go(String route) {
      Navigator.of(context).pop();
      context.push(route);
    }

    return Drawer(
      backgroundColor: context.c.drawer,
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: Row(
                children: [
                  ClipOval(
                    child: SizedBox(
                      width: 54,
                      height: 54,
                      child: const BbsaImage('asset:logo'),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          clubNo ?? 'BBSA Connect',
                          style: roboto(size: 16, weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        if (position != null)
                          Text(
                            context.t('position_$position'),
                            style: roboto(size: 14, color: context.c.grey),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Divider(color: context.c.border, height: 1),
            if (isClub)
              _item(
                Icons.badge_outlined,
                context.t('club_card'),
                () => go('/kad'),
              ),
            if (isClub)
              _item(
                Icons.emoji_events_outlined,
                context.t('hosted_tournaments'),
                () => go('/kejohanan-anjuran'),
              ),
            if (isClub)
              _item(
                Icons.payment_rounded,
                context.t('yuran_title'),
                () => go('/yuran'),
              ),
            _item(
              Icons.campaign_outlined,
              context.t('pengumuman_title'),
              () => go('/pengumuman'),
            ),
            if (isClub)
              _item(
                Icons.lock_outline,
                context.t('change_password'),
                () => go('/tukar-kata-laluan'),
              ),
            _item(Icons.calendar_month, context.t('takwim'), () {
              Navigator.of(context).pop();
              context.go('/takwim');
            }),
            if (hasNotices)
              _item(
                Icons.notifications_none_rounded,
                context.t('notif_title'),
                () => go('/notifikasi'),
                notice: true,
              ),
            if (scan)
              _item(
                Icons.qr_code_scanner_rounded,
                context.t('menu_scan'),
                () => go('/imbas'),
              ),
            if (admin)
              _item(
                Icons.admin_panel_settings_outlined,
                context.t('menu_admin'),
                () => go('/admin'),
              ),
            Divider(color: context.c.border, height: 24),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Text(
                context.t('language'),
                style: roboto(
                  size: 13,
                  color: context.c.grey,
                  weight: FontWeight.w500,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: PillTabs(
                labels: const ['Bahasa Melayu', 'English'],
                index: settings.lang.index,
                height: 44,
                fontSize: 15,
                onChanged: (i) => settings.setLang(Lang.values[i]),
              ),
            ),
            const ThemeSetting(),
            if (accessPending)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: Text(context.t('access_connecting')),
              )
            else if (!signedIn)
              _item(Icons.login, context.t('login'), () => go('/login')),
            if (signedIn)
              _item(Icons.logout_rounded, context.t('logout'), () async {
                Navigator.of(context).pop();
                await session.signOut();
              }),
            if (updater != null)
              ListTile(
                dense: true,
                title: FutureBuilder<String>(
                  future: updater.installedVersion,
                  builder: (context, snapshot) => Text(
                    context.t('update_installed_version', {
                      'version': snapshot.data ?? '…',
                    }),
                    style: roboto(size: 12, color: context.c.grey),
                  ),
                ),
                onTap: () {
                  final root = Navigator.of(context, rootNavigator: true).context;
                  Scaffold.of(context).closeDrawer();
                  updater.check(root, manual: true);
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _item(
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool notice = false,
  }) => ListTile(
    leading: notice
        ? NoticeBadge(child: Icon(icon, color: C.red))
        : Icon(icon, color: C.red),
    title: Text(label, style: roboto(size: 16, weight: FontWeight.w500)),
    onTap: onTap,
  );
}

class NoticeBadge extends StatelessWidget {
  const NoticeBadge({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: context.read<Session>().unreadNotices,
    child: child,
    builder: (context, count, icon) => Badge(
      isLabelVisible: count > 0,
      backgroundColor: C.red,
      textColor: C.white,
      largeSize: 18,
      offset: const Offset(5, -5),
      textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
      label: Text(count > 9 ? '9+' : '$count'),
      child: icon,
    ),
  );
}
