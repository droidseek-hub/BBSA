import 'package:bbsa_connect/widgets/net_image.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('signed image cache keys ignore rotating tokens', () {
    expect(
      NetImage.cacheKey(
        'https://example.com/storage/v1/object/sign/payment_qr/a.png?token=abc',
      ),
      'payment_qr/a.png',
    );
    expect(
      NetImage.cacheKey(
        'https://example.com/storage/v1/object/sign/entry_receipts/entry/a.jpg?token=xyz',
      ),
      'entry_receipts/entry/a.jpg',
    );
  });

  for (final (label, width, height, imageHeight, fit, expected) in [
    ('square cover tile', 120.0, 120.0, null, BoxFit.cover, 640),
    ('wide cover tile', 300.0, 100.0, null, BoxFit.cover, 900),
    ('contain tile', 120.0, 120.0, null, BoxFit.contain, 360),
    ('cover with unbounded height', 120.0, null, null, BoxFit.cover, 360),
    ('cover with explicit height', 120.0, null, 120.0, BoxFit.cover, 640),
  ]) {
    testWidgets('$label decodes at $expected pixels', (tester) async {
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              SizedBox(
                width: width,
                height: height,
                child: NetImage(
                  'https://example.com/a.jpg',
                  height: imageHeight,
                  fit: fit,
                ),
              ),
            ],
          ),
        ),
      );
      final image = tester.widget<CachedNetworkImage>(
        find.byType(CachedNetworkImage),
      );
      expect(image.memCacheWidth, expected);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final fallbackUrl in ['https://example.com/full.jpg', null]) {
    testWidgets('thumbnail load error with fallback URL $fallbackUrl', (
      tester,
    ) async {
      const thumbUrl = 'https://example.com/thumb.jpg';
      await tester.pumpWidget(
        MaterialApp(home: NetImage(thumbUrl, fallbackUrl: fallbackUrl)),
      );
      final finder = find.byType(CachedNetworkImage);
      final error = tester.widget<CachedNetworkImage>(finder).errorWidget!(
        tester.element(finder),
        thumbUrl,
        StateError('Load failed'),
      );
      await tester.pumpWidget(MaterialApp(home: error));
      if (fallbackUrl == null) {
        expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
      } else {
        final fallback = tester.widget<NetImage>(find.byType(NetImage));
        expect(fallback.url, fallbackUrl);
        expect(fallback.fallbackUrl, isNull);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('invalid image source shows the broken image icon', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: NetImage('invalid')));
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
  });
}
