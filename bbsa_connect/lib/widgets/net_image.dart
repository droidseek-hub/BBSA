import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

class NetImage extends StatelessWidget {
  const NetImage(
    this.url, {
    super.key,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.thumbnail,
    this.fallbackUrl,
  });

  final String url;
  final double? width, height;
  final BoxFit fit;
  final Alignment alignment;
  final String? thumbnail, fallbackUrl;

  static String cacheKey(String url) {
    final path = Uri.tryParse(url)?.path ?? '';
    const marker = '/object/sign/';
    final start = path.indexOf(marker);
    return start < 0
        ? url
        : Uri.decodeComponent(path.substring(start + marker.length));
  }

  static int decodeWidth(
    BuildContext context,
    double width, {
    double? height,
    BoxFit fit = BoxFit.cover,
  }) {
    final decodeWidth = fit == BoxFit.cover && height != null && height.isFinite
        ? math.max(width, height * 16 / 9)
        : width;
    return (decodeWidth * MediaQuery.devicePixelRatioOf(context)).round().clamp(
      1,
      8192,
    );
  }

  static Future<void> preload(
    BuildContext context,
    String url,
    double width, {
    double? height,
    BoxFit fit = BoxFit.cover,
  }) => precacheImage(
    ResizeImage.resizeIfNeeded(
      decodeWidth(context, width, height: height, fit: fit),
      null,
      CachedNetworkImageProvider(url, cacheKey: cacheKey(url)),
    ),
    context,
    onError: (_, _) {},
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final available = constraints.hasBoundedWidth
          ? constraints.maxWidth
          : MediaQuery.sizeOf(context).width;
      final laidOutWidth = constraints.constrainWidth(width ?? available);
      final laidOutHeight = height != null || constraints.hasBoundedHeight
          ? constraints.constrainHeight(height ?? constraints.maxHeight)
          : null;
      Widget error() {
        final fallback = fallbackUrl;
        if (fallback != null && fallback.isNotEmpty && fallback != url) {
          return NetImage(
            fallback,
            width: width,
            height: height,
            fit: fit,
            alignment: alignment,
          );
        }
        return ColoredBox(
          color: context.c.surface2,
          child: const Center(
            child: Icon(Icons.broken_image_outlined, size: 18),
          ),
        );
      }

      final uri = Uri.tryParse(url);
      if (uri == null ||
          !uri.hasAuthority ||
          !['http', 'https'].contains(uri.scheme)) {
        return error();
      }
      return CachedNetworkImage(
        imageUrl: url,
        cacheKey: cacheKey(url),
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
        memCacheWidth: decodeWidth(
          context,
          laidOutWidth,
          height: laidOutHeight,
          fit: fit,
        ),
        fadeInDuration: const Duration(milliseconds: 150),
        placeholder: (_, _) => thumbnail == null || thumbnail == url
            ? ColoredBox(color: context.c.surface2)
            : NetImage(thumbnail!, fit: fit, alignment: alignment),
        errorWidget: (_, _, _) => error(),
      );
    },
  );
}
