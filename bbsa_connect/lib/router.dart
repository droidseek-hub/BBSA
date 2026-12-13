import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/l10n.dart';
import 'data/models.dart';
import 'screens/admin.dart';
import 'screens/administration.dart';
import 'screens/auth.dart';
import 'screens/contact_editor.dart';
import 'screens/events.dart';
import 'screens/entry_payment.dart';
import 'screens/about_editor.dart';
import 'screens/home.dart';
import 'screens/hosted_tournaments.dart';
import 'screens/info.dart';
import 'screens/member.dart';
import 'screens/public_registration.dart';
import 'screens/calendar.dart';
import 'screens/clubs.dart';
import 'screens/complaints.dart';
import 'screens/shell.dart';
import 'screens/profile.dart';
import 'state/session.dart';

final _rootKey = GlobalKey<NavigatorState>();

const _public = {'/language', '/login', '/lupa', '/kata-laluan-baharu'};

GoRouter buildRouter(Session session, AppSettings settings, {List<NavigatorObserver> observers = const []}) {
  var signOutVersion = session.signOutVersion;
  return GoRouter(
    navigatorKey: _rootKey,
    observers: observers,
    initialLocation: '/home',
    refreshListenable: Listenable.merge([session, settings]),
    redirect: (context, state) {
      final loc = state.matchedLocation;
      if (!settings.languageChosen) {
        return loc == '/language' ? null : '/language';
      }
      if (signOutVersion != session.signOutVersion) {
        signOutVersion = session.signOutVersion;
        if (loc != '/home') return '/home';
      }
      if (session.recovering) {
        return loc == '/kata-laluan-baharu' ? null : '/kata-laluan-baharu';
      }
      if (loc == '/language' ||
          ((session.signedIn || session.accessPending) &&
              _public.contains(loc))) {
        return '/home';
      }
      if ((loc == '/kad' || loc == '/yuran' || loc == '/tukar-kata-laluan') &&
          !(session.isClub ||
              (loc == '/tukar-kata-laluan' && session.hasAdminAccess))) {
        return '/home';
      }
      if ((loc == '/kejohanan-anjuran' ||
              loc.startsWith('/kejohanan-anjuran/')) &&
          !session.isClub) {
        return '/home';
      }
      if (loc == '/notifikasi' && !session.hasNotifications) return '/home';
      final permissions = switch (loc) {
        '/imbas' => ['card.scan'],
        '/admin/kelab' => ['members.view'],
        '/admin/kelab/baru' => ['members.create'],
        '/admin/ahli/baru' => ['members.create'],
        '/admin/jawatan' => ['positions.assign'],
        '/admin/kewangan' => ['payments.view'],
        '/admin/log' => ['audit.read'],
        '/admin/tentang' => ['association.manage'],
        '/admin/hubungi' => ['association.manage'],
        _ when loc.startsWith('/admin/pengumuman/') => ['announcements.manage'],
        '/admin/kejohanan' => [
          'tournaments.manage',
          'results.enter',
          'results.publish',
        ],
        _ when loc.startsWith('/admin/galeri') => [
          'gallery.upload',
          'gallery.delete',
        ],
        _ when loc.startsWith('/admin/') && loc.endsWith('/keputusan') => [
          'results.enter',
          'results.publish',
        ],
        _ when loc.startsWith('/admin/kejohanan/') => ['tournaments.manage'],
        _ => <String>[],
      };
      if ((loc == '/admin' || loc.startsWith('/admin/')) &&
          !session.hasAdminAccess) {
        return '/home';
      }
      if (permissions.isNotEmpty && !permissions.any(session.allows)) {
        return '/home';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/language', builder: (_, _) => const LanguageScreen()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/lupa', builder: (_, _) => const ForgotScreen()),
      GoRoute(
        path: '/kata-laluan-baharu',
        builder: (_, _) => const NewPasswordScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => TabShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/home', builder: (_, _) => const HomeScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/kejohanan',
                builder: (_, state) => EventsScreen(
                  category: state.uri.queryParameters['category'],
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/takwim',
                builder: (_, _) => const CalendarScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profil',
                builder: (_, _) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
      // Full-screen pages opened from Home shortcuts and links.
      GoRoute(path: '/admin/kelab', builder: (_, _) => const ClubsScreen()),
      GoRoute(
        path: '/admin/kelab/baru',
        builder: (_, _) => const CreateClubScreen(),
      ),
      GoRoute(path: '/kad', builder: (_, _) => const CardScreen()),
      GoRoute(
        path: '/kejohanan-anjuran',
        builder: (_, _) => const HostedTournamentsScreen(),
      ),
      GoRoute(
        path: '/kejohanan-anjuran/:id',
        builder: (_, s) => HostedTournamentScreen(id: s.pathParameters['id']!),
        routes: [
          GoRoute(
            path: 'penyertaan',
            builder: (_, s) =>
                TournamentEntriesScreen(id: s.pathParameters['id']!, host: true),
          ),
          GoRoute(
            path: 'keputusan',
            builder: (_, s) =>
                ResultsEditorScreen(id: s.pathParameters['id']!, host: true),
          ),
        ],
      ),
      GoRoute(path: '/events', builder: (_, _) => const EventsScreen()),
      GoRoute(
        path: '/events/:id',
        builder: (_, s) => EventDetailScreen(
          id: s.pathParameters['id']!,
          initial: s.extra is Tournament ? s.extra as Tournament : null,
        ),
        routes: [
          GoRoute(
            path: 'keputusan',
            builder: (_, s) =>
                TournamentResultsScreen(id: s.pathParameters['id']!),
          ),
          GoRoute(
            path: 'bayar/:entryId',
            builder: (_, s) => EntryPaymentScreen(
              tournamentId: s.pathParameters['id']!, entryId: s.pathParameters['entryId']!,
            ),
          ),
          GoRoute(
            path: 'daftar',
            builder: (_, s) => EventRegisterScreen(id: s.pathParameters['id']!),
          ),
        ],
      ),
      GoRoute(
        path: '/tukar-kata-laluan',
        builder: (_, _) => const NewPasswordScreen(recovery: false),
      ),
      GoRoute(path: '/aduan', builder: (_, s) => ComplaintsScreen(id: s.uri.queryParameters['id'])),
      GoRoute(path: '/yuran', builder: (_, _) => const FeesScreen()),
      GoRoute(
        path: '/pengumuman',
        builder: (_, _) => const AnnouncementsScreen(),
      ),
      GoRoute(
        path: '/pengumuman/:id',
        builder: (_, s) => AnnouncementDetailScreen(
          id: s.pathParameters['id']!,
          initial: s.extra is Announcement ? s.extra as Announcement : null,
        ),
      ),
      GoRoute(
        path: '/notifikasi',
        builder: (_, _) => const NotificationsScreen(),
      ),
      GoRoute(path: '/galeri', builder: (_, _) => const GalleryScreen()),
      GoRoute(
        path: '/galeri/:id',
        builder: (_, s) => AlbumScreen(
          id: s.pathParameters['id']!,
          title: s.extra as String? ?? '',
        ),
      ),
      GoRoute(
        path: '/ajk',
        builder: (_, _) => const CommitteeScreen(),
      ),
      GoRoute(path: '/hubungi', builder: (_, _) => const ContactScreen()),
      GoRoute(path: '/imbas', builder: (_, _) => const ScanScreen()),
      // Staff routes follow the permissions returned by my_access.
      GoRoute(path: '/admin', builder: (_, _) => const AdminHomeScreen()),
      GoRoute(
        path: '/admin/pengumuman/baru',
        builder: (_, _) => const AnnouncementEditorScreen(),
      ),
      GoRoute(
        path: '/admin/pengumuman/:id',
        builder: (_, s) =>
            AnnouncementEditorScreen(id: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/admin/kejohanan',
        builder: (_, _) => const AdminTournamentsScreen(),
      ),
      GoRoute(
        path: '/admin/kejohanan/baru',
        builder: (_, _) => const TournamentEditorScreen(),
      ),
      GoRoute(
        path: '/admin/kejohanan/:id',
        builder: (_, s) => TournamentEditorScreen(id: s.pathParameters['id']!),
        routes: [
          GoRoute(
            path: 'penyertaan',
            builder: (_, s) =>
                TournamentEntriesScreen(id: s.pathParameters['id']!),
          ),
          GoRoute(
            path: 'keputusan',
            builder: (_, s) => ResultsEditorScreen(id: s.pathParameters['id']!),
          ),
        ],
      ),
      GoRoute(
        path: '/admin/galeri',
        builder: (_, _) => const AdminGalleryScreen(),
      ),
      GoRoute(
        path: '/admin/galeri/:id',
        builder: (_, s) => AdminAlbumScreen(id: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/admin/jawatan',
        builder: (_, _) => const PositionsScreen(),
      ),
      GoRoute(
        path: '/admin/kewangan',
        builder: (_, _) => const TreasuryScreen(),
      ),
      GoRoute(path: '/admin/log', builder: (_, _) => const AuditScreen()),
      GoRoute(
        path: '/admin/tentang',
        builder: (_, _) => const AboutEditorScreen(),
      ),
      GoRoute(
        path: '/admin/hubungi',
        builder: (_, _) => const ContactEditorScreen(),
      ),
      GoRoute(
        path: '/admin/ahli/baru',
        builder: (_, _) => const NewMemberScreen(),
      ),
    ],
  );
}
