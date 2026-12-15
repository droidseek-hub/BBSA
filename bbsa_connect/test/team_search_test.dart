import 'package:bbsa_connect/widgets/team_search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool matches(String text) => TeamQuery(text).matches(
    ['Harimau 2027', 'Pemain 8'],
    phone: '0132223333',
    reference: 'AbCd5678',
  );

  test('short words only match names', () {
    expect(matches('Pemain 5'), isFalse);
    expect(matches('Pemain 3'), isFalse);
    expect(matches('Pemain 8'), isTrue);
    expect(matches('333'), isFalse);
    expect(matches('abc'), isFalse);
    expect(matches('2027'), isTrue);
  });

  test('formatted phone must match as one number', () {
    for (final query in ['013 222 3333', '+60 13-222 3333', '3333']) {
      expect(matches(query), isTrue, reason: query);
    }
    expect(matches('3333 013'), isFalse);
    expect(
      TeamQuery('0132223333').matches([], phone: '+60 13-222 3333'),
      isTrue,
    );
  });

  test('references and mixed searches', () {
    expect(matches('abcd'), isTrue);
    expect(matches('ABCD5678'), isTrue);
    expect(matches('harimau 0132223333'), isTrue);
    expect(matches('harimau 333'), isFalse);
    expect(matches('other 3333'), isFalse);
  });
}
