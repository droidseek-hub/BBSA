import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
// JPEG encoding uses the image package already resolved by crop_your_image.
// ignore: depend_on_referenced_packages
import 'package:image/image.dart' as image;

import '../core/l10n.dart';
import 'common.dart';

/// Returns cropped bytes, the original bytes when skipped, or null on cancel.
Future<Uint8List?> cropPhoto(
  BuildContext context,
  Uint8List bytes, {
  bool profile = false,
  bool lossless = false,
  bool allowSkip = true,
}) {
  return Navigator.of(context).push<Uint8List>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _PhotoCropScreen(bytes: bytes, profile: profile, lossless: lossless, allowSkip: allowSkip),
    ),
  );
}

class _PhotoCropScreen extends StatefulWidget {
  const _PhotoCropScreen({required this.bytes, required this.profile, required this.lossless, required this.allowSkip});

  final Uint8List bytes;
  final bool profile;
  final bool lossless, allowSkip;

  @override
  State<_PhotoCropScreen> createState() => _PhotoCropScreenState();
}

class _PhotoCropScreenState extends State<_PhotoCropScreen> {
  final _controller = CropController();
  Uint8List? _preview;
  bool _ready = false;
  bool _saving = false;
  bool _decodeFailed = false;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    try {
      // Give the editor a consistent orientation and a supported format.
      final codec = await ui.instantiateImageCodec(widget.bytes);
      try {
        final frame = await codec.getNextFrame();
        try {
          final png = await frame.image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (png == null) throw const FormatException();
          if (mounted) setState(() => _preview = png.buffer.asUint8List());
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } catch (_) {
      if (mounted) setState(() => _decodeFailed = true);
    }
  }

  Future<void> _useCrop(CropResult result) async {
    try {
      if (result is! CropSuccess) throw const FormatException();
      final bytes = widget.lossless
          ? result.croppedImage
          : await compute(_encodeCrop, (result.croppedImage, widget.profile));
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, bytes);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSnack(context, context.tr('crop_error'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(context.t('crop_title')),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: _decodeFailed
                  ? Center(child: Text(context.t('crop_error')))
                  : preview == null
                  ? const Center(child: CircularProgressIndicator())
                  : Crop(
                      image: preview,
                      controller: _controller,
                      aspectRatio: widget.profile ? 1 : 4 / 5,
                      withCircleUi: widget.profile,
                      interactive: true,
                      fixCropRect: true,
                      baseColor: Colors.black,
                      maskColor: Colors.black54,
                      progressIndicator: const Center(
                        child: CircularProgressIndicator(),
                      ),
                      onStatusChanged: (status) {
                        final ready = status == CropStatus.ready;
                        if (mounted && _ready != ready) {
                          setState(() => _ready = ready);
                        }
                      },
                      onCropped: _useCrop,
                    ),
            ),
            OverflowBar(
              alignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(context.t('cancel')),
                ),
                if (!widget.profile && widget.allowSkip)
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => Navigator.pop(context, widget.bytes),
                    child: Text(context.t('crop_skip')),
                  ),
                FilledButton(
                  onPressed: !_ready || _saving
                      ? null
                      : () {
                          setState(() => _saving = true);
                          // The circle is a guide. The uploaded avatar is square.
                          _controller.crop();
                        },
                  child: Text(context.t('crop_use')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Uint8List _encodeCrop((Uint8List, bool) input) {
  final (bytes, profile) = input;
  var cropped = image.decodeImage(bytes);
  if (cropped == null) throw const FormatException();
  if (profile) {
    final side = math.min(1024, math.min(cropped.width, cropped.height));
    if (cropped.width != side || cropped.height != side) {
      cropped = image.copyResizeCropSquare(
        cropped,
        size: side,
        interpolation: image.Interpolation.average,
      );
    }
  }
  return image.encodeJpg(cropped, quality: 85);
}
