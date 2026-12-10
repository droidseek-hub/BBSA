import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import 'drawer.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _posterPreloaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final width = MediaQuery.sizeOf(context).width - 28;
      precacheImage(
        ResizeImage(
          const AssetImage('assets/images/home_banner.jpg'),
          width: imageCacheWidth(context, width),
        ),
        context,
        onError: (_, _) {},
      );
    });
  }

  void _preloadPoster(String? url) {
    if (_posterPreloaded ||
        url == null ||
        url.isEmpty ||
        url.startsWith('asset:')) {
      return;
    }
    _posterPreloaded = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        NetImage.preload(context, url, MediaQuery.sizeOf(context).width - 78);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = context.read<Session>();
    final (notices, pending, offline) = context.select(
      (Session s) => (s.hasNotifications, s.accessPending, s.accessOffline),
    );
    return Scaffold(
      drawer: const BbsaDrawer(),
      body: SafeArea(
        bottom: false,
        child: AsyncView<List<Tournament>>(
          key: ValueKey(notices),
          load: () async {
            unawaited(session.refreshNotices());
            final tournaments = await session.repo.tournaments(
              completed: false,
            );
            final now = DateTime.now().toUtc().add(const Duration(hours: 8));
            final today = DateTime.utc(now.year, now.month, now.day);
            return tournaments
                .where(
                  (t) =>
                      !t.cancelled &&
                      !t.completed &&
                      !DateTime.utc(
                        t.endsOn.year,
                        t.endsOn.month,
                        t.endsOn.day,
                      ).isBefore(today),
                )
                .toList()
              ..sort((a, b) => a.startsOn.compareTo(b.startsOn));
          },
          refreshable: true,
          skeleton: true,
          beforeRefresh: session.refreshCachedData,
          placeholderFrame: (body) => _frame(
            context,
            body is SkeletonCards ? const SkeletonCards(count: 1) : body,
            notices,
            pending,
            offline,
          ),
          builder: (context, list, _) {
            _preloadPoster(list.firstOrNull?.imageUrl);
            return _frame(
              context,
              _Upcoming(tournament: list.firstOrNull),
              notices,
              pending,
              offline,
            );
          },
        ),
      ),
    );
  }

  Widget _frame(
    BuildContext context,
    Widget upcoming,
    bool notices,
    bool pending,
    bool offline,
  ) => ListView(
    key: const PageStorageKey('home-scroll'),
    physics: alwaysScrollablePhysics(context),
    padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
    children: [
      DecoratedBox(
        key: const ValueKey('home-header-streak'),
        decoration: context.isLight
            ? const BoxDecoration()
            : brandStreak(context),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Builder(
                  builder: (context) => IconButton(
                    tooltip: MaterialLocalizations.of(context)
                        .openAppDrawerTooltip,
                    onPressed: () => Scaffold.of(context).openDrawer(),
                    icon: const Icon(Icons.menu),
                  ),
                ),
                if (pending)
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else
                  IconButton(
                    tooltip: context.t('notif_title'),
                    onPressed: notices
                        ? () => context.push('/notifikasi')
                        : null,
                    icon: notices
                        ? const NoticeBadge(child: Icon(Icons.notifications))
                        : const Icon(Icons.notifications),
                  ),
              ],
            ),
            if (pending) AccessBanner(offline: offline),
            const LightBrandStreak(
              child: SizedBox.square(
                dimension: 148,
                child: BbsaImage('asset:logo', fit: BoxFit.contain),
              ),
            ),
            const SizedBox(height: 10),
            const BrandTitle(size: 34),
            const Text(
              'BINTULU BOULES SPORT ASSOCIATION',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) => AspectRatio(
                aspectRatio: 16 / 9,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: context.c.border),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.asset(
                      'assets/images/home_banner.jpg',
                      cacheWidth: imageCacheWidth(
                        context,
                        constraints.maxWidth,
                      ),
                      fit: BoxFit.cover,
                      semanticLabel: context.t('home_banner_image'),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 22),
          ],
        ),
      ),
      upcoming,
      const SizedBox(height: 12),
      const _Shortcuts(),
    ],
  );
}

class BrandTitle extends StatelessWidget {
  const BrandTitle({super.key, this.size = 42});
  final double size;
  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text.rich(
      TextSpan(
        style: roboto(size: size, weight: FontWeight.w900),
        children: const [
          TextSpan(text: 'BBSA '),
          TextSpan(
            text: 'CONNECT',
            style: TextStyle(color: C.red),
          ),
        ],
      ),
    ),
  );
}

class _Upcoming extends StatelessWidget {
  const _Upcoming({required this.tournament});
  final Tournament? tournament;

  @override
  Widget build(BuildContext context) {
    final t = tournament;
    void open() => context.push('/events/${t!.id}', extra: t);
    return SurfaceCard(
      child: Stack(
        children: [
          if (t != null)
            Positioned.fill(
              left: 50,
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => const LinearGradient(
                  colors: [Colors.transparent, Colors.black],
                  stops: [.22, 1],
                ).createShader(bounds),
                child: ColorFiltered(
                  colorFilter: ColorFilter.mode(
                    context.isLight
                        ? context.c.surface.withValues(alpha: .75)
                        : Colors.transparent,
                    BlendMode.srcOver,
                  ),
                  child: BbsaImage(
                    t.imageUrl?.isNotEmpty == true
                        ? t.imageUrl
                        : 'asset:featured',
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.calendar_month, color: C.red, size: 19),
                    const SizedBox(width: 6),
                    Expanded(
                      child: SectionLabel(
                        context.t('home_upcoming_label'),
                        color: C.red,
                      ),
                    ),
                    TextButton(
                      onPressed: () => context.go('/kejohanan'),
                      child: Text(
                        '${context.t('see_all')} →',
                        style: roboto(size: 12, color: context.c.grey),
                      ),
                    ),
                  ],
                ),
                if (t == null) ...[
                  Text(
                    context.t('home_no_events'),
                    style: roboto(size: 17, weight: FontWeight.w700),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => context.go('/takwim'),
                      child: Text(context.t('takwim')),
                    ),
                  ),
                ] else ...[
                  Text(
                    t.title,
                    style: roboto(size: 19, weight: FontWeight.w800),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _metadata(
                              context,
                              Icons.calendar_today,
                              fmtRange(context.lang, t.startsOn, t.endsOn),
                            ),
                            _metadata(context, Icons.location_on, t.venueShort),
                          ],
                        ),
                      ),
                      IconButton.filled(
                        onPressed: open,
                        tooltip: context.t('event_detail'),
                        icon: const Icon(Icons.arrow_forward),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metadata(BuildContext context, IconData icon, String value) =>
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: [
            Icon(icon, size: 16, color: C.red),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                value,
                style: roboto(size: 13, color: context.c.grey),
              ),
            ),
          ],
        ),
      );
}

class _Shortcuts extends StatelessWidget {
  const _Shortcuts();

  @override
  Widget build(BuildContext context) {
    final (club, officer) = context.select(
      (Session s) => (s.isClub, s.hasAdminAccess),
    );
    final items = [
      (
        Icons.groups_outlined,
        'membership',
        club
            ? '/kad'
            : officer
            ? '/admin/kelab'
            : null,
      ),
      (Icons.emoji_events, 'tile_kejohanan', '/kejohanan'),
      (Icons.calendar_month, 'takwim', '/takwim'),
      (
        Icons.credit_card,
        'tile_yuran',
        club
            ? '/yuran'
            : officer
            ? '/admin/kewangan'
            : null,
      ),
      (Icons.campaign, 'tile_pengumuman', '/pengumuman'),
      (Icons.photo, 'tile_galeri', '/galeri'),
      (Icons.info, 'about_us', '/ajk'),
      (Icons.call, 'tile_hubungi', '/hubungi'),
    ];
    return Column(
      key: const ValueKey('home-shortcuts'),
      spacing: 9,
      children: [
        for (var row = 0; row < 2; row++)
          Row(
            spacing: 7,
            children: [
              for (final (icon, label, route) in items.skip(row * 4).take(4))
                Expanded(
                  child: SurfaceCard(
                    onTap: () {
                      if (route == null) {
                        _join(context);
                      } else if (route == '/kejohanan' || route == '/takwim') {
                        context.go(route);
                      } else {
                        context.push(route);
                      }
                    },
                    child: SizedBox(
                      height: 88,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(icon, size: 28, color: C.red),
                            const SizedBox(height: 5),
                            Flexible(
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    context.t(label),
                                    textAlign: TextAlign.center,
                                    style: roboto(size: 12),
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
      ],
    );
  }

  void _join(BuildContext context) {
    final repo = context.read<Session>().repo;
    showModalBottomSheet<void>(
      useRootNavigator: true,
      context: context,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: AsyncView<double>(
            load: repo.annualFee,
            skeleton: true,
            placeholderFrame: (body) =>
                body is SkeletonCards ? const SkeletonCards(count: 1) : body,
            builder: (context, fee, _) => Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                Text(
                  context.t('join_club_info', {
                    'fee': fee.toStringAsFixed(
                      fee == fee.roundToDouble() ? 0 : 2,
                    ),
                  }),
                ),
                RedButton(
                  label: context.t('tile_hubungi'),
                  onPressed: () {
                    Navigator.pop(sheet);
                    context.push('/hubungi');
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
