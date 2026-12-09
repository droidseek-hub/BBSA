import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../state/session.dart';
import 'common.dart';

class ClubLogo extends StatelessWidget {
  const ClubLogo({
    super.key,
    required this.name,
    this.path,
    this.size = 24,
    this.bbsa = false,
  });

  final String name;
  final String? path;
  final double size;
  final bool bbsa;

  @override
  Widget build(BuildContext context) {
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .take(2)
        .map((word) => word.characters.first.toUpperCase())
        .join();
    final fallback = CircleAvatar(
      backgroundColor: C.surface2,
      child: Text(
        initials,
        style: TextStyle(color: C.white, fontSize: size * .36),
      ),
    );
    final url = path == null
        ? null
        : context.read<Session>().repo.galleryUrl(path!);
    return SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: bbsa
            ? const BbsaImage('asset:logo', fit: BoxFit.contain)
            : url == null
            ? fallback
            : Image.network(
                url,
                cacheWidth: imageCacheWidth(context, size),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

class HostLabel extends StatelessWidget {
  const HostLabel({
    super.key,
    required this.name,
    this.logoPath,
    this.bbsa = false,
  });

  final String name;
  final String? logoPath;
  final bool bbsa;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      ClubLogo(name: name, path: logoPath, bbsa: bbsa),
      const SizedBox(width: 8),
      Expanded(child: Text(context.t('host_name', {'name': name}))),
    ],
  );
}

class TournamentHost extends StatelessWidget {
  const TournamentHost({super.key, required this.tournament});

  final Tournament tournament;

  @override
  Widget build(BuildContext context) => HostLabel(
    name:
        tournament.hostName ??
        (tournament.hostClubId == null ? 'BBSA' : context.t('club_host')),
    logoPath: tournament.hostLogoPath,
    bbsa: tournament.hostClubId == null,
  );
}

class CancelledStatus extends StatelessWidget {
  const CancelledStatus({super.key, this.reason});

  final String? reason;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Chip(
        backgroundColor: C.red,
        label: Text(
          context.t('cancelled'),
          style: const TextStyle(color: C.white),
        ),
      ),
      if (reason case final text?) Text(text),
    ],
  );
}

class TournamentPhotosButton extends StatelessWidget {
  const TournamentPhotosButton({
    super.key,
    required this.albumId,
    required this.title,
  });

  final String albumId, title;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: () => context.push('/galeri/$albumId', extra: title),
    icon: const Icon(Icons.photo_library_outlined),
    label: Text(context.t('view_photos')),
  );
}
