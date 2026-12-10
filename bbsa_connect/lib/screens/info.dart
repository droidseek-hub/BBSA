import 'dart:typed_data';

import 'package:gal/gal.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/contact_channels.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/photo_viewer.dart';
import 'about_editor.dart';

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
    final manage = context.select((Session s) => s.allows('announcements.manage'));
    return Scaffold(
      backgroundColor: (context.isLight ? context.c.bg : const Color(0xFF090909)),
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
                if (!manage) TextButton(
                  onPressed: () => setState(() => _all = !_all),
                  style: TextButton.styleFrom(foregroundColor: context.isLight ? context.c.grey : const Color(0xFFCFCFCF)),
                  child: Text(context.t('see_all'), style: roboto(size: 14.5, color: context.isLight ? context.c.grey : const Color(0xFFCFCFCF))),
                ),
              ],
            ),
          ),
          if (manage) Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: RedButton(label: context.t('announcement_add'), onPressed: () => context.push('/admin/pengumuman/baru')),
          ),
          Expanded(
            child: AsyncView<List<Announcement>>(
              load: repo.announcements,
              refreshable: true,
              isEmpty: (l) => l.isEmpty,
              builder: (context, list, _) {
                final shown = manage || _all ? list : list.take(2).toList();
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(19, 0, 16, 24),
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, i) => AnnouncementTile(a: shown[i], markExpired: manage),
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
  const AnnouncementTile({super.key, required this.a, this.markExpired = false});
  final Announcement a;
  final bool markExpired;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: (context.isLight ? context.c.surface : const Color(0xFF141416)),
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
                      Flexible(child: Text(fmtDateShort(context.lang, a.date), style: roboto(size: 14.5, color: context.isLight ? context.c.grey : const Color(0xFFD6D6D6)))),
                    ]),
                    if (markExpired && a.expired) Chip(
                      backgroundColor: context.c.surface2,
                      label: Text(context.t('announcement_expired')),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: context.c.text, size: 30),
            ],
          ),
        ),
      ),
    );
  }
}

class AnnouncementDetailScreen extends StatelessWidget {
  const AnnouncementDetailScreen({super.key, required this.id, this.initial});
  final String id;
  final Announcement? initial;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('pengumuman_title'),
      body: AsyncView<Announcement>(
        load: () async => initial ?? await repo.announcement(id),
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
                Text(fmtDateShort(context.lang, a.date), style: roboto(size: 15, color: context.isLight ? context.c.grey : const Color(0xFFD6D6D6))),
              ]),
            ]),
            const SizedBox(height: 18),
            Text(a.title, style: roboto(size: 22, weight: FontWeight.w700, height: 1.3)),
            const SizedBox(height: 14),
            Text(a.body, style: roboto(size: 16, height: 1.55, color: context.isLight ? context.c.grey : const Color(0xFFE0E0E0))),
            if (context.select((Session s) => s.allows('announcements.manage')))
              OutlinedButton.icon(
                onPressed: () => context.push('/admin/pengumuman/$id'),
                icon: const Icon(Icons.edit_outlined),
                label: Text(context.t('announcement_edit')),
              ),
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
        refreshable: true,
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
              color: n.read ? context.c.surface : (context.isLight ? const Color(0xFFFFEBEB) : const Color(0xFF221214)),
              borderRadius: BorderRadius.circular(14),
              child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                contentPadding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                leading: Icon(_icon(n.linkType), color: C.red, size: 28),
                title: Text(n.title, style: roboto(size: 16, weight: n.read ? FontWeight.w500 : FontWeight.w700)),
                subtitle: Text('${n.body}\n${fmtDateShort(context.lang, n.createdAt)}',
                    style: roboto(size: 13.5, color: context.isLight ? context.c.grey : const Color(0xFFBDBDBD), height: 1.4)),
                isThreeLine: true,
                trailing: Icon(Icons.chevron_right_rounded, color: context.c.text),
                onTap: () async {
                  var readFailed = false;
                  if (!n.read) {
                    try {
                      await repo.markRead(n.id);
                    } catch (_) {
                      readFailed = true;
                    }
                  }
                  if (!context.mounted) return;
                  final route = switch (n.linkType) {
                    'tournament' => '/events/${n.linkId}',
                    'entries' => context.read<Session>().allows('tournaments.manage')
                        ? '/admin/kejohanan/${n.linkId}/penyertaan'
                        : null,
                    'results' => context.read<Session>().allows('results.publish')
                        ? '/admin/kejohanan/${n.linkId}/keputusan'
                        : '/events/${n.linkId}/keputusan',
                    'announcement' => '/pengumuman/${n.linkId}',
                    'payment' => context.read<Session>().allows('payments.confirm')
                        ? '/admin/kewangan'
                        : '/yuran',
                    'gallery' => '/galeri',
                    _ => null,
                  };
                  Object? item;
                  if (!readFailed && (n.linkType == 'tournament' || n.linkType == 'announcement')) {
                    try {
                      final id = n.linkId;
                      if (id != null && id.isNotEmpty) {
                        item = n.linkType == 'tournament'
                            ? await repo.tournament(id)
                            : await repo.announcement(id);
                      }
                    } catch (_) {
                      // A missing or unreachable target is handled below.
                    }
                    if (!context.mounted) return;
                    if (item == null) {
                      showSnack(context, context.tr('notice_deleted'));
                      setState(() => _v++);
                      return;
                    }
                  }
                  if (route != null) await context.push(route, extra: item);
                  if (mounted && !readFailed) setState(() => _v++);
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
        'results' => Icons.leaderboard_outlined,
        'announcement' => Icons.campaign,
        'payment' => Icons.payment_rounded,
        'gallery' => Icons.image_outlined,
        _ => Icons.notifications,
      };
}

// ---------------------------------------------------------------- gallery
class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key});

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  final _search = TextEditingController();
  final _focus = FocusNode();
  String _query = '';
  int? _year;

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('gallery_title'),
      action: IconButton(
        tooltip: context.t('gallery_search'),
        onPressed: _focus.requestFocus,
        icon: const Icon(Icons.search),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 5, 14, 6),
            child: TextField(
              controller: _search,
              focusNode: _focus,
              decoration: filledFieldDecoration(
                context,
                hint: context.t('gallery_search'),
              ).copyWith(prefixIcon: const Icon(Icons.search)),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: AsyncView<List<Album>>(
              skeleton: true,
              refreshable: true,
              load: repo.albums,
              builder: (context, albums, _) {
                final years =
                    albums.map((a) => a.date?.year).nonNulls.toSet().toList()
                      ..sort((a, b) => b.compareTo(a));
                final year = years.contains(_year) ? _year : null;
                final matches = albums
                    .where(
                      (a) =>
                          (year == null || a.date?.year == year) &&
                          (a.title.toLowerCase().contains(_query) ||
                              (a.tournamentTitle?.toLowerCase().contains(
                                    _query,
                                  ) ??
                                  false)),
                    )
                    .toList();
                return CustomScrollView(
                  physics: alwaysScrollablePhysics(context),
                  slivers: [
                    if (albums.isNotEmpty)
                      SliverToBoxAdapter(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 5,
                          ),
                          child: Row(
                            spacing: 8,
                            children: [
                              for (final value in [null, ...years])
                                FilterPill(
                                  label: value == null
                                      ? context.t('dates_all')
                                      : context.t('gallery_year', {
                                          'year': value,
                                        }),
                                  selected: year == value,
                                  onTap: () => setState(() => _year = value),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (matches.isEmpty)
                      SliverToBoxAdapter(
                        child: MessageView(
                          icon: Icons.photo_library_outlined,
                          text: context.t(
                            albums.isEmpty ? 'no_albums' : 'gallery_no_matches',
                          ),
                        ),
                      ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                      sliver: SliverList.separated(
                        itemCount: matches.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final album = matches[index];
                          void open() => context.push(
                            '/galeri/${album.id}',
                            extra: album.title,
                          );
                          return SurfaceCard(
                            onTap: open,
                            child: Row(
                              spacing: 11,
                              children: [
                                SizedBox(
                                  width: 92,
                                  height: 126,
                                  child: BbsaImage(
                                    album.coverUrl,
                                    fallbackUrl: album.coverFullUrl,
                                  ),
                                ),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      0,
                                      10,
                                      10,
                                      10,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      spacing: 5,
                                      children: [
                                        Text(
                                          album.title,
                                          style: roboto(
                                            size: 16,
                                            weight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          [
                                            context.t('gallery_photo_count', {
                                              'n': album.count,
                                            }),
                                            if (album.date case final date?)
                                              fmtDate(context.lang, date),
                                          ].join(' · '),
                                          style: roboto(
                                            size: 13,
                                            color: context.c.grey,
                                          ),
                                        ),
                                        RedButton(
                                          width: 126,
                                          height: 38,
                                          fontSize: 13,
                                          label: context.t('view_album'),
                                          onPressed: open,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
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
    final albumTitle = title.isEmpty ? context.t('galeri_title') : title;
    return AsyncView<List<Photo>>(
      refreshable: true,
      key: ValueKey(id),
      load: () => repo.photos(id),
      builder: (context, photos, reload) => _AlbumGrid(
        title: albumTitle,
        photos: photos,
      ),
      isEmpty: (photos) => photos.isEmpty,
      // Keep the album's back button available while loading or retrying.
      placeholderFrame: (body) => InnerScaffold(
        title: albumTitle,
        body: ListView(children: [body]),
      ),
    );
  }
}

class _AlbumGrid extends StatefulWidget {
  const _AlbumGrid({required this.title, required this.photos});
  final String title;
  final List<Photo> photos;

  @override
  State<_AlbumGrid> createState() => _AlbumGridState();
}

class _AlbumGridState extends State<_AlbumGrid> {
  final _selected = <String>{};
  bool _saving = false;

  void _toggle(String path) => setState(() {
    if (!_selected.add(path)) _selected.remove(path);
  });

  @override
  void didUpdateWidget(covariant _AlbumGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photos != widget.photos) {
      _selected.retainAll(widget.photos.map((photo) => photo.path));
    }
  }

  Future<void> _download(List<Photo> photos) async {
    if (_saving) return;
    final repo = context.read<Session>().repo;
    setState(() => _saving = true);
    try {
      final access = await _requestAlbumAccess();
      if (!mounted) return;
      if (!access) {
        showSnack(context, context.tr('gallery_access_denied'));
        return;
      }
      final result = await showDialog<(int, int)>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _AlbumDownloadDialog(
          photos: photos,
          download: (photo) => repo.downloadPhoto(photo.path),
        ),
      );
      if (!mounted || result == null) return;
      final (saved, failed) = result;
      showSnack(
        context,
        failed == 0
            ? context.tr('gallery_saved', {'n': saved})
            : context.tr('gallery_saved_with_errors', {
                'saved': saved,
                'failed': failed,
              }),
      );
    } catch (_) {
      if (mounted) showSnack(context, context.tr('photo_download_failed'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selecting = _selected.isNotEmpty;
    final photos = widget.photos;
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && selecting) setState(_selected.clear);
      },
      child: Scaffold(
        backgroundColor: C.black,
        appBar: AppBar(
          leading: selecting
              ? IconButton(
                  tooltip: context.t('cancel'),
                  onPressed: () => setState(_selected.clear),
                  icon: const Icon(Icons.close),
                )
              : null,
          title: Text(selecting
              ? context.t('gallery_selected', {'n': _selected.length})
              : widget.title),
          actions: selecting
              ? [
                  IconButton(
                    tooltip: context.t('gallery_select_all'),
                    onPressed: () => setState(
                      () => _selected.addAll(photos.map((photo) => photo.path)),
                    ),
                    icon: const Icon(Icons.select_all),
                  ),
                  IconButton(
                    tooltip: context.t('download_photo'),
                    onPressed: _saving
                        ? null
                        : () => _download([
                            for (final photo in photos)
                              if (_selected.contains(photo.path)) photo,
                          ]),
                    icon: const Icon(Icons.download),
                  ),
                ]
              : [
                  PopupMenuButton<void>(
                    enabled: !_saving,
                    itemBuilder: (_) => [
                      PopupMenuItem<void>(
                        onTap: () => _download(photos),
                        child: Text(context.t('gallery_download_all')),
                      ),
                    ],
                  ),
                ],
        ),
        body: GridView.builder(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 24),
          itemCount: photos.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
          ),
          itemBuilder: (context, index) {
            final path = photos[index].path;
            final selected = _selected.contains(path);
            return Semantics(
              selected: selecting ? selected : null,
              child: Material(
                borderRadius: BorderRadius.circular(8),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey('album-photo-$index'),
                  onLongPress: () => _toggle(path),
                  onTap: () {
                    if (selecting) {
                      _toggle(path);
                      return;
                    }
                    Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => _AlbumPhotoViewer(
                          photos: photos,
                          initialIndex: index,
                        ),
                      ),
                    );
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      BbsaImage(
                        photos[index].thumbUrl ?? photos[index].url,
                        fallbackUrl: photos[index].url,
                      ),
                      if (selected) ...[
                        const ColoredBox(color: Colors.black45),
                        const Positioned(
                          top: 6,
                          right: 6,
                          child: Icon(Icons.check_circle, color: Colors.white),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

Future<bool> _requestAlbumAccess() async =>
    await Gal.hasPermission(toAlbum: true) ||
    await Gal.requestPermission(toAlbum: true);

class _AlbumDownloadDialog extends StatefulWidget {
  const _AlbumDownloadDialog({required this.photos, required this.download});
  final List<Photo> photos;
  final Future<Uint8List> Function(Photo) download;

  @override
  State<_AlbumDownloadDialog> createState() => _AlbumDownloadDialogState();
}

class _AlbumDownloadDialogState extends State<_AlbumDownloadDialog> {
  int _current = 1;
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _download();
    });
  }

  Future<void> _download() async {
    int saved = 0;
    int failed = 0;
    for (final photo in widget.photos) {
      if (_cancelled || !mounted) break;
      try {
        final bytes = await widget.download(photo);
        if (_cancelled || !mounted) break;
        await Gal.putImageBytes(bytes, album: 'BBSA');
        saved++;
      } catch (_) {
        if (!_cancelled) failed++;
      }
      if (mounted && !_cancelled && saved + failed < widget.photos.length) {
        setState(() => _current = saved + failed + 1);
      }
    }
    if (mounted) Navigator.of(context).pop((saved, failed));
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: AlertDialog(
      content: Text(context.t('gallery_download_progress', {
        'current': _current,
        'total': widget.photos.length,
      })),
      actions: [
        TextButton(
          onPressed: _cancelled ? null : () => setState(() => _cancelled = true),
          child: Text(context.t('cancel')),
        ),
      ],
    ),
  );
}

class _AlbumPhotoViewer extends StatefulWidget {
  const _AlbumPhotoViewer({required this.photos, required this.initialIndex});
  final List<Photo> photos;
  final int initialIndex;

  @override
  State<_AlbumPhotoViewer> createState() => _AlbumPhotoViewerState();
}

class _AlbumPhotoViewerState extends State<_AlbumPhotoViewer> {
  late int _index = widget.initialIndex;
  late final _pages = PageController(initialPage: widget.initialIndex);
  final _transform = TransformationController();
  bool _zoomed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_updateZoom);
    WidgetsBinding.instance.addPostFrameCallback((_) => _preloadNeighbors());
  }

  void _preloadNeighbors() {
    if (!mounted) return;
    final width = MediaQuery.sizeOf(context).width;
    for (final index in [_index - 1, _index + 1]) {
      if (index >= 0 && index < widget.photos.length) {
        NetImage.preload(context, widget.photos[index].url, width);
      }
    }
  }

  void _updateZoom() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.001;
    if (_zoomed != zoomed) setState(() => _zoomed = zoomed);
  }

  @override
  void dispose() {
    _pages.dispose();
    _transform.dispose();
    super.dispose();
  }

  Future<void> _download() async {
    final repo = context.read<Session>().repo;
    final photo = widget.photos[_index];
    setState(() => _saving = true);
    try {
      final access = await _requestAlbumAccess();
      if (!mounted) return;
      if (!access) {
        showSnack(context, context.tr('gallery_access_denied'));
        return;
      }
      final bytes = await repo.downloadPhoto(photo.path);
      await Gal.putImageBytes(bytes, album: 'BBSA');
      if (mounted) showSnack(context, context.tr('photo_downloaded'));
    } catch (_) {
      if (mounted) showSnack(context, context.tr('photo_download_failed'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      centerTitle: true,
      title: Text('${_index + 1} / ${widget.photos.length}'),
      actions: [
        IconButton(
          tooltip: context.t('download_photo'),
          onPressed: _saving ? null : _download,
          icon: const Icon(Icons.download),
        ),
      ],
    ),
    body: SafeArea(
      child: PageView.builder(
        controller: _pages,
        physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
        itemCount: widget.photos.length,
        onPageChanged: (index) {
          setState(() => _index = index);
          _preloadNeighbors();
        },
        itemBuilder: (context, index) {
          final photo = widget.photos[index];
          final caption = photo.caption;
          return Column(
            children: [
              Expanded(
                child: ZoomablePhoto(
                  photo.url,
                  thumbnail: photo.thumbUrl,
                  controller: index == _index ? _transform : null,
                  panEnabled: index == _index && _zoomed,
                ),
              ),
              if (caption != null && caption.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    caption,
                    textAlign: TextAlign.center,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
            ],
          );
        },
      ),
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
      title: context.t('about_us'),
      action: context.select((Session s) => s.allows('association.manage'))
          ? IconButton(
              tooltip: context.t('about_manage'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => context.push('/admin/tentang'),
            )
          : null,
      body: AsyncView<(Map<String, dynamic>, List<CommitteeMember>)>(
        refreshable: true,
        load: () async => (await repo.aboutPage(), await repo.committee()),
        skeleton: true,
        builder: (context, data, _) {
          final (about, list) = data;
          return ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
          itemCount: list.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            if (index == 0) {
              return AboutPortfolio(about: about);
            }
            final i = index - 1;
            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.c.surface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  ClipOval(
                    child: SizedBox(
                      width: 56,
                      height: 56,
                      child: list[i].photoUrl == null
                          ? Container(
                              color: context.c.surface2,
                              child: Icon(
                                Icons.person,
                                color: context.c.grey,
                                size: 30,
                              ),
                            )
                          : BbsaImage(list[i].photoUrl),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          list[i].name,
                          style: roboto(size: 16.5, weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          context.t('position_${list[i].role}'),
                          style: roboto(
                            size: 14,
                            color: C.red,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
        },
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
        key: ValueKey(context.select((Session s) => s.contactsVersion)),
        refreshable: true,
        load: repo.contacts,
        isEmpty: (l) => l.isEmpty,
        builder: (context, list, _) => ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final c = list[i];
            return Material(
              color: context.c.surface,
              borderRadius: BorderRadius.circular(14),
              child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: C.red, borderRadius: BorderRadius.circular(10)),
                  child: Icon(contactIcon(c.kind), color: C.white),
                ),
                title: Text(context.t('contact_${c.kind}'), style: roboto(size: 14, color: context.c.grey)),
                subtitle: Text(c.value, style: roboto(size: 16, weight: FontWeight.w600)),
                trailing: Icon(Icons.open_in_new_rounded, color: context.c.grey, size: 20),
                onTap: () async {
                  try {
                    if (await launchUrl(contactUri(c), mode: LaunchMode.externalApplication)) return;
                  } catch (_) {
                    // The platform may have no handler for the link.
                  }
                  if (context.mounted) showSnack(context, context.tr('contact_link_failed'));
                },
              ),
            );
          },
        ),
      ),
    );
  }
}
