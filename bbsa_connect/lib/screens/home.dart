import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/photo_viewer.dart';
import 'drawer.dart';
import 'info.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final repo = session.repo;
    return Scaffold(
      drawer: const BbsaDrawer(),
      appBar: AppBar(
        title: const Text('BBSA Connect'),
        actions: const [_Bell()],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: Ui.pagePadding,
          children: [
            if (session.member case final member?) ...[
              _Membership(member: member),
              const SizedBox(height: 24),
            ],
            const _SectionTitle('home_next_tournament', route: '/events'),
            const _FeaturedCard(),
            const SizedBox(height: 24),
            const _SectionTitle('latest_announcements', route: '/pengumuman'),
            AsyncView<List<Announcement>>(
              load: repo.announcements,
              emptyKey: 'no_announcements',
              isEmpty: (items) => items.isEmpty,
              builder: (context, items, _) => Column(
                children: [
                  for (final announcement in items.take(2))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AnnouncementTile(a: announcement),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const _SectionTitle('quick_actions'),
            const _Shortcuts(),
          ],
        ),
      ),
    );
  }
}

class _Membership extends StatelessWidget {
  const _Membership({required this.member});
  final Member member;

  @override
  Widget build(BuildContext context) {
    final expiry = member.expiresOn;
    final status = member.status;
    final now = DateUtils.dateOnly(DateTime.now());
    final renewalDue =
        status == MemberStatus.tamat ||
        (expiry != null &&
            !expiry.isAfter(DateTime(now.year, now.month, now.day + 30)));
    final (label, icon, color) = switch (status) {
      MemberStatus.aktif => (
        'status_aktif',
        Icons.check_circle_outline,
        C.green,
      ),
      MemberStatus.tamat => (
        'status_tamat',
        Icons.event_busy_outlined,
        C.amber,
      ),
      MemberStatus.tidakAktif => (
        'status_tidak_aktif',
        Icons.info_outline,
        C.white,
      ),
    };
    return Container(
      padding: Ui.pagePadding,
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(Ui.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.t('membership'),
            style: roboto(size: 18, weight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Chip(
                avatar: Icon(icon, color: color, size: 18),
                label: Text(context.t(label)),
              ),
              if (expiry != null)
                Text(
                  '${context.t('f_expires')} ${fmtDate(context.lang, expiry)}',
                  style: roboto(color: C.white),
                ),
            ],
          ),
          if (renewalDue) ...[
            const SizedBox(height: 8),
            RedButton(
              label: context.t('renew_membership'),
              onPressed: () => context.push('/yuran'),
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.label, {this.route});
  final String label;
  final String? route;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          context.t(label),
          style: roboto(size: 18, weight: FontWeight.w600),
        ),
        if (route != null)
          TextButton(
            onPressed: () => context.push(route!),
            child: Text(context.t('see_all')),
          ),
      ],
    ),
  );
}

/// "BBSA CONNECT" wordmark: white heavy + red heavy italic.
class BrandTitle extends StatelessWidget {
  const BrandTitle({super.key, this.size = 46});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: 'BBSA ',
            style: roboto(
              size: size,
              weight: FontWeight.w900,
              height: 1.0,
              spacing: 0.2,
            ),
          ),
          TextSpan(
            text: 'CONNECT',
            style: roboto(
              size: size,
              weight: FontWeight.w900,
              color: C.red,
              style: FontStyle.italic,
              height: 1.0,
            ),
          ),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}

class _Bell extends StatefulWidget {
  const _Bell();

  @override
  State<_Bell> createState() => _BellState();
}

class _BellState extends State<_Bell> {
  late Future<List<AppNotification>> _notifications = context
      .read<Session>()
      .repo
      .notifications();

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: context.t('notif_title'),
      onPressed: () async {
        await context.push('/notifikasi');
        if (mounted) {
          setState(
            () => _notifications = context.read<Session>().repo.notifications(),
          );
        }
      },
      icon: FutureBuilder<List<AppNotification>>(
        future: _notifications,
        builder: (context, snap) {
          final unread = snap.data?.where((n) => !n.read).length ?? 0;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              const Icon(Icons.notifications, size: 30, color: C.white),
              if (unread > 0)
                Positioned(
                  right: -1,
                  top: -3,
                  child: Container(
                    width: 13,
                    height: 13,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: C.red,
                      shape: BoxShape.circle,
                      border: Border.all(color: C.white, width: 1.2),
                    ),
                    child: Text(
                      '$unread',
                      style: roboto(
                        size: 7.5,
                        weight: FontWeight.w700,
                        height: 1,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _FeaturedCard extends StatelessWidget {
  const _FeaturedCard();

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return AsyncView<List<Tournament>>(
      load: () => repo.tournaments(completed: false),
      isEmpty: (items) => items.isEmpty,
      emptyKey: 'no_upcoming',
      builder: (context, items, _) {
        final tournament = items.first;
        return Material(
          color: C.surface,
          borderRadius: BorderRadius.circular(Ui.radius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => context.push('/events/${tournament.id}'),
            child: Padding(
              padding: Ui.pagePadding,
              child: Row(
                children: [
                  if (tournament.imageUrl?.isNotEmpty == true) ...[
                    PosterThumbnail(tournament.imageUrl),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tournament.title,
                          style: roboto(size: 17, weight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          fmtRange(
                            context.lang,
                            tournament.startsOn,
                            tournament.endsOn,
                          ),
                        ),
                        if (tournament.venue.isNotEmpty)
                          Text(tournament.venue, style: roboto(color: C.grey)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Shortcuts extends StatelessWidget {
  const _Shortcuts();

  @override
  Widget build(BuildContext context) {
    const items = [
      (Icons.badge_outlined, 'member_card_short', '/kad'),
      (Icons.payments_outlined, 'tile_yuran', '/yuran'),
      (Icons.photo_library_outlined, 'tile_galeri', '/galeri'),
      (Icons.leaderboard_outlined, 'tile_ranking', '/rankings'),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 600 ? 4 : 2;
        final width = (constraints.maxWidth - 8 * (columns - 1)) / columns;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (icon, label, route) in items)
              SizedBox(
                width: width,
                child: BbsaTile(
                  icon: icon,
                  label: context.t(label),
                  onTap: () => context.push(route),
                ),
              ),
          ],
        );
      },
    );
  }
}
