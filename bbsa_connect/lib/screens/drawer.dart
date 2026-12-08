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
    final session = context.watch<Session>();
    final settings = context.watch<AppSettings>();

    void go(String route) {
      Navigator.of(context).pop();
      context.push(route);
    }

    return Drawer(
      backgroundColor: const Color(0xFF0E0F11),
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: Row(
                children: [
                  ClipOval(child: SizedBox(width: 54, height: 54, child: const BbsaImage('asset:logo'))),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(session.clubNo ?? 'BBSA Connect', style: roboto(size: 16, weight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        if (session.position case final position?)
                          Text(context.t('position_$position'), style: roboto(size: 14, color: C.grey)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(color: C.border, height: 1),
            if (session.isClub) _item(Icons.badge_outlined, context.t('club_card'), () => go('/kad')),
            if (session.isClub) _item(Icons.emoji_events_outlined, context.t('hosted_tournaments'), () => go('/kejohanan-anjuran')),
            if (session.isClub) _item(Icons.payment_rounded, context.t('yuran_title'), () => go('/yuran')),
            _item(Icons.campaign_outlined, context.t('pengumuman_title'), () => go('/pengumuman')),
            if (session.isClub) _item(Icons.lock_outline, context.t('change_password'), () => go('/tukar-kata-laluan')),
            if (session.hasNotifications) _item(Icons.notifications_none_rounded, context.t('notif_title'), () => go('/notifikasi')),
            if (session.allows('card.scan')) _item(Icons.qr_code_scanner_rounded, context.t('menu_scan'), () => go('/imbas')),
            if (session.hasAdminAccess)
              _item(Icons.admin_panel_settings_outlined, context.t('menu_admin'), () => go('/admin')),
            const AppUpdateTile(closeDrawer: true),
            const Divider(color: C.border, height: 24),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Text(context.t('language'), style: roboto(size: 13, color: C.grey, weight: FontWeight.w500)),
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
            const SizedBox(height: 16),
            if (!session.signedIn) _item(Icons.login, context.t('login'), () => go('/login')),
            if (session.signedIn) _item(Icons.logout_rounded, context.t('logout'), () async {
              Navigator.of(context).pop();
              await session.signOut();
            }),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _item(IconData icon, String label, VoidCallback onTap) => ListTile(
        leading: Icon(icon, color: C.red),
        title: Text(label, style: roboto(size: 16, weight: FontWeight.w500)),
        onTap: onTap,
      );
}
