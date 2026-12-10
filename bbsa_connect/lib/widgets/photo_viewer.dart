import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import 'common.dart';

class ZoomablePhoto extends StatelessWidget {
  const ZoomablePhoto(
    this.url, {
    super.key,
    this.controller,
    this.thumbnail,
    this.panEnabled = true,
  });

  final String? url, thumbnail;
  final TransformationController? controller;
  final bool panEnabled;

  @override
  Widget build(BuildContext context) => InteractiveViewer(
    transformationController: controller,
    panEnabled: panEnabled,
    child: SizedBox.expand(
      child: url == null || url!.startsWith('asset:')
          ? BbsaImage(url, fit: BoxFit.contain)
          : NetImage(url!, fit: BoxFit.contain, thumbnail: thumbnail),
    ),
  );
}

Future<void> showFullScreenPhoto(
  BuildContext context,
  String url, {
  WidgetBuilder? action,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          actions: [if (action != null) action(context)],
          leading: IconButton(
            tooltip: context.t('close'),
            icon: const Icon(Icons.close, color: Colors.white),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        body: SafeArea(child: ZoomablePhoto(url)),
      ),
    ),
  );
}

class PosterThumbnail extends StatelessWidget {
  const PosterThumbnail(this.url, {super.key});

  final String? url;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: SizedBox(
      width: 96,
      height: 120,
      child: BbsaImage(url, fit: BoxFit.cover),
    ),
  );
}
