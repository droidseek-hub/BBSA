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

/// Home. Positions follow the reference at a 390-wide viewport; the page
/// scrolls on shorter screens.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final top = topInset(context);
    return Scaffold(
      backgroundColor: C.bg,
      drawer: const BbsaDrawer(),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Hero(top: top),
            const _FeaturedCard(),
            const SizedBox(height: 12),
            const _Shortcuts(),
            const SizedBox(height: 22),
          ],
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.top});
  final double top;

  @override
  Widget build(BuildContext context) {
    // Reference: art from y=37 (status bar 47) to 335, title cap top 338,
    // subtitle 388, slogan 417, card at 469.
    final shift = top - 47;
    return SizedBox(
      height: 469 + shift,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF1A1A1C), Color(0xFF111113), C.bg],
                  stops: [0, 0.45, 1],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 30 + shift,
            height: 318,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Colors.black, Colors.black, Colors.transparent],
                stops: [0, 0.06, 0.8, 1],
              ).createShader(r),
              child: const BbsaImage('asset:hero', fit: BoxFit.cover, alignment: Alignment.topCenter),
            ),
          ),
          // Title block
          Positioned(
            left: 0,
            right: 0,
            top: 326 + shift,
            child: Column(
              children: [
                const BrandTitle(size: 45),
                const SizedBox(height: 9),
                Text(
                  'BINTULU BOULES SPORT ASSOCIATION',
                  style: roboto(size: 15, weight: FontWeight.w400, spacing: 2.25),
                ),
                const SizedBox(height: 12),
                Text(context.t('slogan'), style: roboto(size: 19.5, weight: FontWeight.w500)),
              ],
            ),
          ),
          // Hamburger and bell
          Positioned(
            left: 5,
            top: top + 2,
            child: Builder(
              builder: (ctx) => IconButton(
                tooltip: MaterialLocalizations.of(ctx).openAppDrawerTooltip,
                onPressed: () => Scaffold.of(ctx).openDrawer(),
                icon: const _Hamburger(),
              ),
            ),
          ),
          Positioned(
            right: 2,
            top: top - 2,
            child: const _Bell(),
          ),
        ],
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
      TextSpan(children: [
        TextSpan(text: 'BBSA ', style: roboto(size: size, weight: FontWeight.w900, height: 1.0, spacing: 0.2)),
        TextSpan(
          text: 'CONNECT',
          style: roboto(size: size, weight: FontWeight.w900, color: C.red, style: FontStyle.italic, height: 1.0),
        ),
      ]),
      textAlign: TextAlign.center,
    );
  }
}

class _Hamburger extends StatelessWidget {
  const _Hamburger();
  @override
  Widget build(BuildContext context) {
    Widget bar() => Container(
          width: 27,
          height: 3.4,
          decoration: BoxDecoration(color: C.white, borderRadius: BorderRadius.circular(2)),
        );
    return SizedBox(
      width: 30,
      height: 24,
      child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [bar(), bar(), bar()]),
    );
  }
}

class _Bell extends StatelessWidget {
  const _Bell();
  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return IconButton(
      tooltip: context.t('notif_title'),
      onPressed: () => context.push('/notifikasi'),
      icon: FutureBuilder<List<AppNotification>>(
        future: repo.notifications(),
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
                    child: Text('$unread', style: roboto(size: 7.5, weight: FontWeight.w700, height: 1)),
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9),
      child: SizedBox(
        height: 152,
        child: AsyncView<List<Tournament>>(
          load: () => repo.tournaments(completed: false),
          isEmpty: (l) => l.isEmpty,
          emptyKey: 'no_upcoming',
          builder: (context, list, _) => _FeaturedBody(t: list.first),
        ),
      ),
    );
  }
}

class _FeaturedBody extends StatelessWidget {
  const _FeaturedBody({required this.t});
  final Tournament t;

  @override
  Widget build(BuildContext context) {
    final lang = context.lang;
    return Material(
      color: const Color(0xFF0E0F11),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFF2B2B2D)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/events/${t.id}'),
        child: Stack(
          children: [
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: 230,
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (r) => const LinearGradient(
                  colors: [Colors.transparent, Colors.black],
                  stops: [0, 0.55],
                ).createShader(r),
                child: const BbsaImage('asset:featured'),
              ),
            ),
            // Red brush hint at the top edge, as in the reference.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 3,
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(colors: [Color(0xAA7A0811), Colors.transparent], stops: [0, 0.6]),
                ),
              ),
            ),
            Positioned(
              left: 9,
              top: 11,
              child: Container(
                width: 25,
                height: 25,
                decoration: BoxDecoration(color: C.red, borderRadius: BorderRadius.circular(4)),
                child: const Icon(Icons.calendar_month_rounded, size: 18, color: C.white),
              ),
            ),
            Positioned(
              left: 43,
              top: 13,
              child: Text(context.t('upcoming_header'),
                  style: roboto(size: 13.5, weight: FontWeight.w700, color: C.red, height: 1.2)),
            ),
            Positioned(
              right: 4,
              top: 8,
              child: TextButton(
                onPressed: () => context.push('/events'),
                style: TextButton.styleFrom(
                  foregroundColor: C.white,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(context.t('see_all'), style: roboto(size: 12.5)),
                    const SizedBox(width: 5),
                    const Icon(Icons.arrow_forward, size: 15, color: C.white),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 17,
              right: 60,
              top: 43,
              child: Text(
                t.title.replaceFirst('Petanque ', 'Petanque\n'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: roboto(size: 17.5, weight: FontWeight.w700, height: 1.3),
              ),
            ),
            Positioned(
              left: 15,
              top: 97,
              child: _IconLine(icon: Icons.calendar_month_outlined, color: C.white, text: fmtRange(lang, t.startsOn, t.endsOn, long: true)),
            ),
            Positioned(
              left: 15,
              top: 123,
              child: _IconLine(icon: Icons.location_on, color: C.red, text: t.venue),
            ),
            Positioned(
              right: 7,
              top: 95,
              child: Container(
                width: 37,
                height: 37,
                decoration: const BoxDecoration(color: C.red, shape: BoxShape.circle),
                child: const Icon(Icons.arrow_forward, size: 23, color: C.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconLine extends StatelessWidget {
  const _IconLine({required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 11),
        Text(text, style: roboto(size: 13.5, height: 1.1)),
      ],
    );
  }
}

class _Shortcuts extends StatelessWidget {
  const _Shortcuts();

  @override
  Widget build(BuildContext context) {
    final items = <(IconData, String, String)>[
      (Icons.support_agent, 'tile_keahlian', '/keahlian'),
      (Icons.emoji_events, 'tile_kejohanan', '/events'),
      (Icons.signal_cellular_alt, 'tile_ranking', '/rankings'),
      (Icons.credit_card, 'tile_yuran', '/yuran'),
      (Icons.campaign, 'tile_pengumuman', '/pengumuman'),
      (Icons.photo, 'tile_galeri', '/galeri'),
      (Icons.groups, 'tile_ajk', '/ajk'),
      (Icons.call, 'tile_hubungi', '/hubungi'),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        itemCount: items.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          mainAxisSpacing: 11,
          crossAxisSpacing: 9,
          childAspectRatio: 86.5 / 98,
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
                  SizedBox(height: 38, child: Icon(icon, size: 38, color: C.red)),
                  Expanded(
                    child: Center(
                      child: Text(
                        context.t(key),
                        textAlign: TextAlign.center,
                        style: roboto(size: 12.8, weight: FontWeight.w500, height: 1.3),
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
