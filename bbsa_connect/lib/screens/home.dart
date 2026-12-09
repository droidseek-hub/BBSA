import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/breakpoints.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/clubs_api.dart';
import '../data/models.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/tournament_info.dart';
import 'drawer.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.read<Session>();
    final (hasNotices, signedIn, accessPending, accessOffline) = context.select(
      (Session s) =>
          (s.hasNotifications, s.signedIn, s.accessPending, s.accessOffline),
    );
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= Breakpoints.lg
        ? 3
        : width >= Breakpoints.sm
        ? 2
        : 1;

    Widget frame(Widget featured) => SingleChildScrollView(
      physics: alwaysScrollablePhysics(context),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Breakpoints.lg),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Builder(
                      builder: (context) => IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .openAppDrawerTooltip,
                        onPressed: () => Scaffold.of(context).openDrawer(),
                        icon: const Icon(Icons.menu),
                      ),
                    ),
                    const Expanded(child: BrandTitle(size: 22)),
                    if (accessPending)
                      const SizedBox(
                        width: 48,
                        child: Center(
                          child: SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      )
                    else if (hasNotices)
                      IconButton(
                        tooltip: context.t('notif_title'),
                        onPressed: () => context.push('/notifikasi'),
                        icon: const NoticeBadge(
                          child: Icon(Icons.notifications),
                        ),
                      )
                    else if (!signedIn)
                      IconButton(
                        tooltip: context.t('login'),
                        onPressed: () => context.push('/login'),
                        icon: const Icon(Icons.login),
                      )
                    else
                      const SizedBox(width: 48),
                  ],
                ),
                if (accessPending)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      context.t(
                        accessOffline ? 'access_offline' : 'access_connecting',
                      ),
                      textAlign: TextAlign.center,
                      style: roboto(size: 13, color: C.grey),
                    ),
                  ),
                const SizedBox(height: 8),
                const _UpcomingBanner(),
                const SizedBox(height: 20),
                const _Categories(),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: _SectionTitle(context.t('home_featured'))),
                    TextButton(
                      onPressed: () => context.go('/kejohanan'),
                      child: Text(context.t('see_all')),
                    ),
                  ],
                ),
                featured,
                const SizedBox(height: 20),
                const _Shortcuts(),
              ],
            ),
          ),
        ),
      ),
    );

    return Scaffold(
      backgroundColor: C.bg,
      drawer: const BbsaDrawer(),
      body: SafeArea(
        bottom: false,
        child: AsyncView<List<Tournament>>(
          key: ValueKey(hasNotices),
          load: () {
            unawaited(session.refreshNotices());
            return session.repo.tournaments(completed: false);
          },
          beforeRefresh: session.refreshCachedData,
          isEmpty: (list) => list.isEmpty,
          emptyKey: 'home_no_events',
          refreshable: true,
          placeholderFrame: frame,
          builder: (context, list, _) => frame(
            LayoutBuilder(
              builder: (context, constraints) {
                const spacing = 12.0;
                final cardWidth =
                    (constraints.maxWidth - spacing * (columns - 1)) / columns;
                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    for (final tournament in list.take(3))
                      SizedBox(
                        width: cardWidth,
                        child: FeaturedTournamentCard(tournament: tournament),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _UpcomingBanner extends StatelessWidget {
  const _UpcomingBanner();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: C.red,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(context.t('home_banner_title')),
        const SizedBox(height: 6),
        Text(context.t('home_banner_subtitle')),
      ],
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.label);
  final String label;

  @override
  Widget build(BuildContext context) =>
      Text(label, style: roboto(size: 20, weight: FontWeight.w700));
}

class _Categories extends StatelessWidget {
  const _Categories();

  static const _icons = [
    Icons.people_outline,
    Icons.groups_outlined,
    Icons.diversity_3_outlined,
    Icons.military_tech_outlined,
    Icons.workspace_premium_outlined,
    Icons.group_work_outlined,
    Icons.female,
  ];

  @override
  Widget build(BuildContext context) {
    final categories = categorySizes.keys.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(context.t('category')),
        const SizedBox(height: 8),
        SizedBox(
          height: 92,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: categories.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final category = categories[index];
              return SizedBox(
                width: 90,
                child: Material(
                  color: C.red,
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => context.go('/kejohanan?category=$category'),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(_icons[index], color: C.white),
                          const SizedBox(height: 6),
                          Flexible(
                            child: Text(
                              context.t('category_$category'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class FeaturedTournamentCard extends StatelessWidget {
  const FeaturedTournamentCard({super.key, required this.tournament});
  final Tournament tournament;

  @override
  Widget build(BuildContext context) {
    final t = tournament;
    return Material(
      color: C.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/events/${t.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 126,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  BbsaImage(
                    t.imageUrl?.isNotEmpty == true
                        ? t.imageUrl
                        : 'asset:featured',
                  ),
                  Positioned(
                    left: 10,
                    bottom: 8,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: C.red,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        child: Text(
                          context.t(
                            t.cancelled
                                ? 'cancelled'
                                : t.category == null
                                ? 'tile_kejohanan'
                                : 'category_${t.category}',
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: roboto(size: 17, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  _IconLine(
                    icon: Icons.calendar_month_outlined,
                    color: C.white,
                    text: fmtRange(context.lang, t.startsOn, t.endsOn),
                  ),
                  const SizedBox(height: 5),
                  _IconLine(
                    icon: Icons.location_on,
                    color: C.red,
                    text: t.venueShort,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(child: TournamentHost(tournament: t)),
                      if (t.registrationOpen)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: C.red,
                              foregroundColor: C.white,
                            ),
                            onPressed: () =>
                                context.push('/events/${t.id}/daftar'),
                            child: Text(context.t('register_short')),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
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

class _IconLine extends StatelessWidget {
  const _IconLine({
    required this.icon,
    required this.color,
    required this.text,
  });
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 11),
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: roboto(size: 13.5, height: 1.1),
          ),
        ),
      ],
    );
  }
}

class _Shortcuts extends StatelessWidget {
  const _Shortcuts();

  @override
  Widget build(BuildContext context) {
    final isClub = context.select((Session s) => s.isClub);
    final items = <(IconData, String, String)>[
      (Icons.calendar_month, 'takwim', '/takwim'),
      if (isClub)
        (
          Icons.emoji_events_outlined,
          'hosted_tournaments',
          '/kejohanan-anjuran',
        ),
      (Icons.emoji_events, 'tile_kejohanan', '/kejohanan'),
      (Icons.campaign, 'tile_pengumuman', '/pengumuman'),
      (Icons.photo, 'tile_galeri', '/galeri'),
      (Icons.groups, 'tile_ajk', '/ajk'),
      (Icons.call, 'tile_hubungi', '/hubungi'),
      if (isClub) (Icons.credit_card, 'tile_yuran', '/yuran'),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        itemCount: items.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 11,
          crossAxisSpacing: 9,
          mainAxisExtent: 98,
        ),
        itemBuilder: (context, i) {
          final (icon, key, route) = items[i];
          return Material(
            color: C.surface,
            borderRadius: BorderRadius.circular(11),
            child: InkWell(
              borderRadius: BorderRadius.circular(11),
              onTap: () => context.push(route),
              child: Column(
                children: [
                  const SizedBox(height: 15),
                  SizedBox(
                    height: 38,
                    child: Icon(icon, size: 38, color: C.red),
                  ),
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            context.t(key).replaceAll('\n', ' '),
                            maxLines: 1,
                            softWrap: false,
                            textAlign: TextAlign.center,
                            style: roboto(
                              size: 12.8,
                              weight: FontWeight.w500,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
