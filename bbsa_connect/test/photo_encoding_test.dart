import 'package:bbsa_connect/data/photo_encoding.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;

void main() {
  test('thumbnail is JPEG and its long side is capped at 480', () async {
    final input = image.encodePng(image.Image(width: 300, height: 800));
    final direct = encodePhoto((input, 480, 75));
    final isolated = await resizePhoto(input, 480, 75);
    expect(isolated, direct);
    final decoded = image.decodeJpg(isolated)!;
    expect(decoded.width, 180);
    expect(decoded.height, 480);
  });
}
