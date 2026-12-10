import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/clubs_api.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/tournament_info.dart';
import 'auth.dart';
import 'clubs.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final (club, officer, pending, offline, position, signedIn) = context
        .select(
          (Session s) => (
            s.isClub,
            s.hasAdminAccess,
            s.accessPending,
            s.accessOffline,
            s.position,
            s.signedIn,
          ),
        );
    final session = context.read<Session>();
    return InnerScaffold(
      title: context.t('tab_profil'),
      showBrandStreak: true,
      showBack: false,
      body: Column(
        children: [
          const ThemeSetting(),
          Expanded(
            child: switch ((club, officer, pending, signedIn)) {
              (_, _, true, _) => Align(
                alignment: Alignment.topCenter,
                child: AccessBanner(offline: offline),
              ),
              (true, _, _, _) => AsyncView<Club?>(
                load: session.repo.myClub,
                refreshable: true,
                skeleton: true,
                builder: (context, data, reload) => ListView(
                  key: const PageStorageKey('profile-club'),
                  padding: const EdgeInsets.all(14),
                  children: [
                    if (data != null) ...[
                      ClubIdentityCard(club: data, onLogoChanged: reload),
                      const SizedBox(height: 12),
                      _link(
                        context,
                        Icons.badge_outlined,
                        'digital_card',
                        '/kad',
                      ),
                      _link(context, Icons.credit_card, 'tile_yuran', '/yuran'),
                      AsyncView<bool>(
                        load: () async =>
                            (await session.repo.hostedTournaments()).isNotEmpty,
                        builder: (context, hosted, _) => hosted
                            ? _link(
                                context,
                                Icons.emoji_events_outlined,
                                'hosted_tournaments',
                                '/kejohanan-anjuran',
                              )
                            : const SizedBox.shrink(),
                      ),
                    ] else
                      Text(context.t('club_not_found')),
                    _link(
                      context,
                      Icons.lock_outline,
                      'change_password',
                      '/tukar-kata-laluan',
                    ),
                    _signOut(context),
                  ],
                ),
              ),
              (_, true, _, _) => ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  if (position != null)
                    AsyncView<String?>(
                      load: () async => (await session.repo.committee())
                          .where((member) => member.role == position)
                          .firstOrNull
                          ?.name,
                      builder: (context, name, _) => ListTile(
                        title: Text(name ?? context.t('position_$position')),
                        subtitle: name == null
                            ? null
                            : Text(context.t('position_$position')),
                      ),
                    ),
                  _link(
                    context,
                    Icons.admin_panel_settings_outlined,
                    'administration',
                    '/admin',
                  ),
                  _link(
                    context,
                    Icons.lock_outline,
                    'change_password',
                    '/tukar-kata-laluan',
                  ),
                  _signOut(context),
                ],
              ),
              (_, _, _, true) => ListView(
                children: [
                  if (session.allows('card.scan'))
                    _link(
                      context,
                      Icons.qr_code_scanner,
                      'scan_title',
                      '/imbas',
                    ),
                  _signOut(context),
                ],
              ),
              _ => const LoginScreen(embedded: true),
            },
          ),
        ],
      ),
    );
  }

  Widget _link(
    BuildContext context,
    IconData icon,
    String label,
    String route,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: SurfaceCard(
      onTap: () => context.push(route),
      child: ListTile(
        leading: Icon(icon, color: C.red),
        title: Text(context.t(label).replaceAll('\n', ' ')),
        trailing: const Icon(Icons.chevron_right),
      ),
    ),
  );

  Widget _signOut(BuildContext context) => SurfaceCard(
    child: ListTile(
      onTap: context.read<Session>().signOut,
      leading: const Icon(Icons.logout, color: C.red),
      title: Text(context.t('logout')),
    ),
  );
}

class ClubIdentityCard extends StatelessWidget {
  const ClubIdentityCard({
    super.key,
    required this.club,
    this.digital = false,
    this.onLogoChanged,
  });
  final Club club;
  final bool digital;
  final VoidCallback? onLogoChanged;

  @override
  Widget build(BuildContext context) {
    final active = club.state == 'aktif';
    final status = context.t(switch ((digital, club.state)) {
      (false, 'aktif') => 'active_club',
      (true, 'ditamatkan') => 'card_terminated',
      _ => 'club_${club.state}',
    });
    final textColor = digital ? context.c.text : C.ink;
    final expiry = club.expiresOn == null
        ? '—'
        : fmtDate(context.lang, club.expiresOn!);
    final logo = ClubLogo(name: club.name, path: club.logoPath, size: 104);
    return SurfaceCard(
      color: digital || context.isLight ? context.c.surface : C.panel,
      border: digital || context.isLight ? context.c.border : C.divider,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (digital)
            DecoratedBox(
              key: const ValueKey('card-header-streak'),
              decoration: context.isLight
                  ? BoxDecoration(color: AppColors.dark.bg)
                  : brandStreak(context, darkBand: true),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 18, 14, 38),
                child: Column(
                  spacing: 10,
                  children: [
                    const LightBrandStreak(
                      darkBand: true,
                      child: SizedBox.square(
                        dimension: 83,
                        child: BbsaImage('asset:logo'),
                      ),
                    ),
                    Text.rich(
                      TextSpan(
                        style: roboto(
                          size: 26,
                          weight: FontWeight.w900,
                          color: C.white,
                        ),
                        children: [
                          TextSpan(
                            text: context.t('card_word_one'),
                            style: const TextStyle(color: C.red),
                          ),
                          TextSpan(text: ' ${context.t('card_word_two')}'),
                        ],
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            child: Column(
              crossAxisAlignment: digital
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Center(
                  child: Transform.translate(
                    offset: Offset(0, digital ? -22 : 0),
                    child: Padding(
                      padding: EdgeInsets.only(top: digital ? 0 : 16),
                      child: Stack(
                        children: [
                          logo,
                          if (onLogoChanged != null &&
                              club.state != 'ditamatkan')
                            Positioned(
                              bottom: 0,
                              right: 0,
                              child: ClubLogoActions(
                                club: club,
                                own: true,
                                onChanged: onLogoChanged!,
                                compact: true,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                Text(
                  club.name,
                  textAlign: digital ? TextAlign.center : null,
                  style: roboto(
                    size: 24,
                    color: textColor,
                    weight: FontWeight.w800,
                  ),
                ),
                Text(
                  club.number,
                  style: roboto(
                    size: 17,
                    color: textColor,
                    weight: FontWeight.w600,
                  ),
                ),
                if (digital)
                  Text(
                    context.t('affiliated_club'),
                    style: roboto(color: context.c.grey),
                  ),
                Align(
                  alignment: digital ? Alignment.center : Alignment.centerLeft,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: digital
                          ? (active
                                ? const Color(0xFF17652F)
                                : const Color(0xFFB51D26))
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: digital ? 12 : 0,
                        vertical: 5,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            active ? Icons.check_circle : Icons.info_outline,
                            color: digital
                                ? context.c.text
                                : (active
                                      ? const Color(0xFF17652F)
                                      : const Color(0xFFB51D26)),
                            size: 19,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              digital ? status.toUpperCase() : status,
                              style: roboto(
                                color: digital
                                    ? context.c.text
                                    : (active
                                          ? const Color(0xFF17652F)
                                          : const Color(0xFFB51D26)),
                                weight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (!digital) ...[
                  _row(context, Icons.phone, 'f_phone', club.phone1 ?? '—'),
                  _row(
                    context,
                    Icons.person_outline,
                    'representative',
                    club.contact1,
                  ),
                  if (club.contact2 != null || club.phone2 != null)
                    _row(
                      context,
                      Icons.people_outline,
                      'representative_two',
                      [club.contact2, club.phone2].nonNulls.join(' · '),
                    ),
                  _row(context, Icons.calendar_month, 'f_expires', expiry),
                  _row(
                    context,
                    Icons.badge_outlined,
                    'category',
                    context.t('affiliated_club'),
                  ),
                ],
                Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: QrImageView(
                      data: club.number,
                      size: 144,
                      backgroundColor: C.white,
                    ),
                  ),
                ),
                Center(
                  child: Text(
                    digital
                        ? context.t('card_valid_until', {'date': expiry})
                        : club.number,
                    style: roboto(color: digital ? context.c.grey : C.ink),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    IconData icon,
    String label,
    String value,
  ) => Column(
    children: [
      const Divider(height: 1, color: C.divider),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(icon, size: 18, color: C.ink),
            const SizedBox(width: 8),
            Expanded(
              child: Text(context.t(label), style: roboto(color: C.inkSoft)),
            ),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: roboto(color: C.ink),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
