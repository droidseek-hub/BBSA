import 'package:gal/gal.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../state/session.dart';
import '../widgets/common.dart';

// ------------------------------------------------------------ Pengumuman
/// Compact dark list from the reference: large title, "Lihat Semua", red
/// megaphone tiles, dates and chevrons.
class AnnouncementsScreen extends StatefulWidget {
  const AnnouncementsScreen({super.key});
  @override
  State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends State<AnnouncementsScreen> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return Scaffold(
      backgroundColor: const Color(0xFF090909),
      body: Column(
        children: [
          SizedBox(height: topInset(context)),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 4, top: 4),
              child: IconButton(
                onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 21),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 4, 10, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: Text(context.t('pengumuman_title'), style: roboto(size: 28, weight: FontWeight.w700))),
                TextButton(
                  onPressed: () => setState(() => _all = !_all),
                  style: TextButton.styleFrom(foregroundColor: const Color(0xFFCFCFCF)),
                  child: Text(context.t('see_all'), style: roboto(size: 14.5, color: const Color(0xFFCFCFCF))),
                ),
              ],
            ),
          ),
          Expanded(
            child: AsyncView<List<Announcement>>(
              load: repo.announcements,
              isEmpty: (l) => l.isEmpty,
              builder: (context, list, _) {
                final shown = _all ? list : list.take(2).toList();
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(19, 0, 16, 24),
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, i) => AnnouncementTile(a: shown[i]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class AnnouncementTile extends StatelessWidget {
  const AnnouncementTile({super.key, required this.a});
  final Announcement a;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF141416),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => context.push('/pengumuman/${a.id}'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(13, 16, 10, 16),
          child: Row(
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(color: C.red, borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.campaign, color: C.white, size: 38),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: roboto(size: 17, weight: FontWeight.w700, height: 1.4)),
                    const SizedBox(height: 4),
                    Row(children: [
                      const Icon(Icons.calendar_month_outlined, size: 15, color: C.red),
                      const SizedBox(width: 8),
                      Text(fmtDateShort(context.lang, a.date), style: roboto(size: 14.5, color: const Color(0xFFD6D6D6))),
                    ]),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: C.white, size: 30),
            ],
          ),
        ),
      ),
    );
  }
}

class AnnouncementDetailScreen extends StatelessWidget {
  const AnnouncementDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('pengumuman_title'),
      body: AsyncView<Announcement>(
        load: () => repo.announcement(id),
        builder: (context, a, _) => ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            Row(children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: C.red, borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.campaign, color: C.white, size: 30),
              ),
              const SizedBox(width: 14),
              Row(children: [
                const Icon(Icons.calendar_month_outlined, size: 16, color: C.red),
                const SizedBox(width: 8),
                Text(fmtDateShort(context.lang, a.date), style: roboto(size: 15, color: const Color(0xFFD6D6D6))),
              ]),
            ]),
            const SizedBox(height: 18),
            Text(a.title, style: roboto(size: 22, weight: FontWeight.w700, height: 1.3)),
            const SizedBox(height: 14),
            Text(a.body, style: roboto(size: 16, height: 1.55, color: const Color(0xFFE0E0E0))),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------- notifications
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  int _v = 0;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('notif_title'),
      body: AsyncView<List<AppNotification>>(
        key: ValueKey(_v),
        load: repo.notifications,
        isEmpty: (l) => l.isEmpty,
        emptyKey: 'no_notif',
        builder: (context, list, _) => ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final n = list[i];
            return Material(
              color: n.read ? C.surface : const Color(0xFF221214),
              borderRadius: BorderRadius.circular(14),
              child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                contentPadding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                leading: Icon(_icon(n.linkType), color: C.red, size: 28),
                title: Text(n.title, style: roboto(size: 16, weight: n.read ? FontWeight.w500 : FontWeight.w700)),
                subtitle: Text('${n.body}\n${fmtDateShort(context.lang, n.createdAt)}',
                    style: roboto(size: 13.5, color: const Color(0xFFBDBDBD), height: 1.4)),
                isThreeLine: true,
                trailing: const Icon(Icons.chevron_right_rounded, color: C.white),
                onTap: () async {
                  await repo.markRead(n.id);
                  if (!context.mounted) return;
                  final route = switch (n.linkType) {
                    'tournament' => '/events/${n.linkId}',
                    'announcement' => '/pengumuman/${n.linkId}',
                    'payment' => '/yuran',
                    'gallery' => '/galeri',
                    _ => null,
                  };
                  if (route != null) await context.push(route);
                  if (mounted) setState(() => _v++);
                },
              ),
            );
          },
        ),
      ),
    );
  }

  IconData _icon(String? type) => switch (type) {
        'tournament' => Icons.emoji_events,
        'announcement' => Icons.campaign,
        'payment' => Icons.payment_rounded,
        'gallery' => Icons.image_outlined,
        _ => Icons.notifications,
      };
}

// ---------------------------------------------------------------- gallery
class GalleryScreen extends StatelessWidget {
  const GalleryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('galeri_title'),
      body: AsyncView<List<Album>>(
        load: repo.albums,
        isEmpty: (l) => l.isEmpty,
        builder: (context, list, _) => GridView.builder(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
          itemCount: list.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.8,
          ),
          itemBuilder: (context, i) {
            final a = list[i];
            return Material(
              color: C.surface,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => context.push('/galeri/${a.id}', extra: a.title),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: SizedBox(width: double.infinity, child: BbsaImage(a.coverUrl))),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                              style: roboto(size: 14.5, weight: FontWeight.w700, height: 1.25)),
                          const SizedBox(height: 3),
                          Text(context.t('photos_count', {'n': a.count}), style: roboto(size: 12.5, color: C.grey)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class AlbumScreen extends StatelessWidget {
  const AlbumScreen({super.key, required this.id, required this.title});
  final String id;
  final String title;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: title.isEmpty ? context.t('galeri_title') : title,
      body: AsyncView<List<Photo>>(
        load: () => repo.photos(id),
        isEmpty: (l) => l.isEmpty,
        builder: (context, list, _) => GridView.builder(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 24),
          itemCount: list.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 6, crossAxisSpacing: 6),
          itemBuilder: (context, i) => GestureDetector(
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => _AlbumPhoto(photo: list[i]),
            ),
            child: ClipRRect(borderRadius: BorderRadius.circular(8), child: BbsaImage(list[i].url)),
          ),
        ),
      ),
    );
  }
}

class _AlbumPhoto extends StatefulWidget {
  const _AlbumPhoto({required this.photo});
  final Photo photo;

  @override
  State<_AlbumPhoto> createState() => _AlbumPhotoState();
}

class _AlbumPhotoState extends State<_AlbumPhoto> {
  bool _saving = false;

  Future<void> _download() async {
    final repo = context.read<Session>().repo;
    setState(() => _saving = true);
    try {
      final bytes = await repo.downloadPhoto(widget.photo.path);
      await Gal.putImageBytes(bytes);
      if (mounted) showSnack(context, context.tr('photo_downloaded'));
    } catch (_) {
      if (mounted) showSnack(context, context.tr('photo_download_failed'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Colors.black,
    insetPadding: const EdgeInsets.all(12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: InteractiveViewer(child: BbsaImage(widget.photo.url, fit: BoxFit.contain))),
        if (widget.photo.caption case final caption?) Text(caption),
        TextButton.icon(
          onPressed: _saving ? null : _download,
          icon: const Icon(Icons.download),
          label: Text(context.t('download_photo')),
        ),
      ],
    ),
  );
}

// --------------------------------------------------------------- AJK BBSA
class CommitteeScreen extends StatelessWidget {
  const CommitteeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('ajk_title'),
      body: AsyncView<List<CommitteeMember>>(
        load: repo.committee,
        isEmpty: (l) => l.isEmpty,
        builder: (context, list, _) => ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, i) => Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              ClipOval(
                child: SizedBox(
                  width: 56,
                  height: 56,
                  child: list[i].photoUrl == null
                      ? Container(color: C.surface2, child: const Icon(Icons.person, color: C.grey, size: 30))
                      : BbsaImage(list[i].photoUrl),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(list[i].name, style: roboto(size: 16.5, weight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text(context.t('position_${list[i].role}'), style: roboto(size: 14, color: C.red, weight: FontWeight.w600)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------- Hubungi Kami
class ContactScreen extends StatelessWidget {
  const ContactScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('hubungi_title'),
      body: AsyncView<List<ContactChannel>>(
        load: repo.contacts,
        isEmpty: (l) => l.isEmpty,
        builder: (context, list, _) => ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final c = list[i];
            final (icon, uri) = switch (c.kind) {
              'phone' => (Icons.call, Uri(scheme: 'tel', path: c.value.replaceAll(' ', ''))),
              'whatsapp' => (Icons.chat, Uri.parse('https://wa.me/${c.value.replaceAll(RegExp(r'\D'), '')}')),
              'email' => (Icons.mail, Uri(scheme: 'mailto', path: c.value)),
              'facebook' || 'website' => (Icons.public, Uri.parse(c.value)),
              _ => (Icons.location_on, Uri.parse('https://maps.google.com/?q=${Uri.encodeComponent(c.value)}')),
            };
            return Material(
              color: C.surface,
              borderRadius: BorderRadius.circular(14),
              child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: C.red, borderRadius: BorderRadius.circular(10)),
                  child: Icon(icon, color: C.white),
                ),
                title: Text(context.t('contact_${c.kind}'), style: roboto(size: 14, color: C.grey)),
                subtitle: Text(c.value, style: roboto(size: 16, weight: FontWeight.w600)),
                trailing: const Icon(Icons.open_in_new_rounded, color: C.grey, size: 20),
                onTap: () => launchUrl(uri, mode: LaunchMode.externalApplication),
              ),
            );
          },
        ),
      ),
    );
  }
}
