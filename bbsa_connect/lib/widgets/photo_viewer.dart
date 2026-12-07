import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import 'common.dart';

class ZoomablePhoto extends StatelessWidget {
  const ZoomablePhoto(
    this.url, {
    super.key,
    this.controller,
    this.panEnabled = true,
  });

  final String? url;
  final TransformationController? controller;
  final bool panEnabled;

  @override
  Widget build(BuildContext context) => InteractiveViewer(
    transformationController: controller,
    panEnabled: panEnabled,
    child: SizedBox.expand(child: BbsaImage(url, fit: BoxFit.contain)),
  );
}

Future<void> showFullScreenPhoto(BuildContext context, String url) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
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

  static const width = 72.0;
  static const height = 88.0;

  final String? url;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: SizedBox(
      width: width,
      height: height,
      child: BbsaImage(url, fit: BoxFit.contain),
    ),
  );
}
