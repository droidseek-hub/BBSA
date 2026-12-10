import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as image;

Future<Uint8List> resizePhoto(Uint8List bytes, int longSide, int quality) =>
    compute(encodePhoto, (bytes, longSide, quality));

Uint8List encodePhoto((Uint8List, int, int) job) {
  final (bytes, longSide, quality) = job;
  final decoded = image.decodeImage(bytes);
  if (decoded == null) throw const FormatException('Unsupported image');
  final oriented = image.bakeOrientation(decoded);
  final landscape = oriented.width >= oriented.height;
  final longest = landscape ? oriented.width : oriented.height;
  final resized = longest <= longSide
      ? oriented
      : image.copyResize(
          oriented,
          width: landscape ? longSide : null,
          height: landscape ? null : longSide,
          interpolation: image.Interpolation.average,
        );
  return image.encodeJpg(resized, quality: quality);
}
