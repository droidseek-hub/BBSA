import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/l10n.dart';
import 'screens/admin.dart';
import 'screens/administration.dart';
import 'screens/auth.dart';
import 'screens/events.dart';
import 'screens/home.dart';
import 'screens/info.dart';
import 'screens/member.dart';
import 'screens/ranking.dart';
import 'screens/shell.dart';
import 'state/session.dart';

final _rootKey = GlobalKey<NavigatorState>();

const _public = {'/language', '/login', '/daftar', '/lupa', '/kata-laluan-baharu'};

GoRouter buildRouter(Session session, AppSettings settings) {
  return GoRouter(
    navigatorKey: _rootKey,
    initialLocation: '/home',
    refreshListenable: Listenable.merge([session, settings]),
    redirect: (context, state) {
      final loc = state.matchedLocation;
      if (!settings.languageChosen) return loc == '/language' ? null : '/language';
      if (session.recovering) return loc == '/kata-laluan-baharu' ? null : '/kata-laluan-baharu';
      if (!session.signedIn) return _public.contains(loc) && loc != '/language' ? null : '/login';
      if (_public.contains(loc)) return '/home';
      final permissions = switch (loc) {
        '/imbas' => ['card.scan'],
        '/admin/permohonan' => ['applications.review'],
        '/admin/ahli' => ['members.view'],
        '/admin/ahli/baru' => ['members.create'],
        '/admin/jawatan' || '/admin/jawatan/peranan' => ['positions.assign'],
        '/admin/kewangan' => ['payments.view'],
        '/admin/mata' => ['rankings.adjust'],
        '/admin/log' => ['audit.read'],
        '/admin/kejohanan' => ['tournaments.manage', 'results.enter', 'results.publish'],
        _ when loc.startsWith('/admin/galeri') => ['gallery.upload', 'gallery.delete'],
        _ when loc.endsWith('/keputusan') => ['results.enter', 'results.publish'],
        _ when loc.startsWith('/admin/kejohanan/') => ['tournaments.manage'],
        _ => <String>[],
      };
      if (loc == '/admin' && !session.hasAdminAccess) return '/home';
      if (permissions.isNotEmpty && !permissions.any(session.allows)) return '/home';
      return null;
    },
    routes: [
      GoRoute(path: '/language', builder: (_, _) => const LanguageScreen()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/daftar', builder: (_, _) => const ApplyScreen()),
      GoRoute(path: '/lupa', builder: (_, _) => const ForgotScreen()),
      GoRoute(path: '/kata-laluan-baharu', builder: (_, _) => const NewPasswordScreen()),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => TabShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/home', builder: (_, _) => const HomeScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/kejohanan', builder: (_, _) => const EventsScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/ranking', builder: (_, _) => const RankingScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/profil', builder: (_, _) => const ProfileScreen())]),
        ],
      ),
      // Full-screen pages opened from Home shortcuts and links.
      GoRoute(path: '/keahlian', builder: (_, _) => const ProfileScreen()),
      GoRoute(path: '/kad', builder: (_, _) => const CardScreen()),
      GoRoute(path: '/events', builder: (_, _) => const EventsScreen()),
      GoRoute(
        path: '/events/:id',
        builder: (_, s) => EventDetailScreen(id: s.pathParameters['id']!),
        routes: [
          GoRoute(path: 'daftar', builder: (_, s) => EventRegisterScreen(id: s.pathParameters['id']!)),
        ],
      ),
      GoRoute(path: '/rankings', builder: (_, _) => const RankingScreen()),
      GoRoute(path: '/yuran', builder: (_, _) => const FeesScreen()),
      GoRoute(path: '/pengumuman', builder: (_, _) => const AnnouncementsScreen()),
      GoRoute(path: '/pengumuman/:id', builder: (_, s) => AnnouncementDetailScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/notifikasi', builder: (_, _) => const NotificationsScreen()),
      GoRoute(path: '/galeri', builder: (_, _) => const GalleryScreen()),
      GoRoute(path: '/galeri/:id', builder: (_, s) => AlbumScreen(id: s.pathParameters['id']!, title: s.extra as String? ?? '')),
      GoRoute(path: '/ajk', builder: (_, _) => const CommitteeScreen()),
      GoRoute(path: '/hubungi', builder: (_, _) => const ContactScreen()),
      GoRoute(path: '/imbas', builder: (_, _) => const ScanScreen()),
      // Staff routes follow the permissions returned by my_access.
      GoRoute(path: '/admin', builder: (_, _) => const AdminHomeScreen()),
      GoRoute(path: '/admin/permohonan', builder: (_, _) => const AdminApplicationsScreen()),
      GoRoute(path: '/admin/kejohanan', builder: (_, _) => const AdminTournamentsScreen()),
      GoRoute(path: '/admin/kejohanan/baru', builder: (_, _) => const TournamentEditorScreen()),
      GoRoute(
        path: '/admin/kejohanan/:id',
        builder: (_, s) => TournamentEditorScreen(id: s.pathParameters['id']!),
        routes: [
          GoRoute(path: 'penyertaan', builder: (_, s) => TournamentEntriesScreen(id: s.pathParameters['id']!)),
          GoRoute(path: 'keputusan', builder: (_, s) => ResultsEditorScreen(id: s.pathParameters['id']!)),
        ],
      ),
      GoRoute(path: '/admin/galeri', builder: (_, _) => const AdminGalleryScreen()),
      GoRoute(path: '/admin/galeri/:id', builder: (_, s) => AdminAlbumScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/admin/ahli', builder: (_, _) => const MembersDirectoryScreen()),
      GoRoute(path: '/admin/jawatan', builder: (_, _) => const PositionsScreen()),
      GoRoute(path: '/admin/jawatan/peranan', builder: (_, _) => const AdminPeopleScreen()),
      GoRoute(path: '/admin/kewangan', builder: (_, _) => const TreasuryScreen()),
      GoRoute(path: '/admin/mata', builder: (_, _) => const PointsRulesScreen()),
      GoRoute(path: '/admin/log', builder: (_, _) => const AuditScreen()),
      GoRoute(path: '/admin/ahli/baru', builder: (_, _) => const NewMemberScreen()),
    ],
  );
}
