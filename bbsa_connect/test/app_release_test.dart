import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bbsa_connect/data/app_release.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('compares versions numerically and ignores build metadata', () {
    expect(compareVersions('v0.10.0', '0.9.9'), greaterThan(0));
    expect(compareVersions('0.3.1+2', 'v0.3.1+24'), 0);
    expect(compareVersions('1.0.0-rc.10', '1.0.0-rc.2'), greaterThan(0));
    expect(compareVersions('1.0.0-rc.10', '1.0.0'), lessThan(0));
  });

  test('only reads a standalone minimum version line', () {
    expect(parseMinimumVersion('Notes\r\nmin-version: 0.3.1\r\nMore'), '0.3.1');
    expect(parseMinimumVersion('Notes mention min-version: 9.0.0'), isNull);
    expect(parseMinimumVersion('min-version: 9.0.0 text'), isNull);
  });

  test('fetches the BBSA APK metadata from the latest release', () async {
    final digest = List.filled(64, 'a').join();
    final client = _Client({
      'tag_name': 'v0.3.2',
      'body': 'Release notes\nmin-version: 0.3.1',
      'assets': [
        {'name': 'other.apk'},
        {
          'name': 'BBSA.apk',
          'browser_download_url': 'https://github.com/droidseek-hub/BBSA/releases/download/v0.3.2/BBSA.apk',
          'size': 1234,
          'digest': 'sha256:$digest',
        },
      ],
    });

    final release = await fetchLatestRelease(client);
    expect(
      client.url.toString(),
      'https://api.github.com/repos/droidseek-hub/BBSA/releases/latest',
    );
    expect(client.request.headers.values, {
      'accept': 'application/vnd.github+json',
    });
    expect(release.version, '0.3.2');
    expect(release.notes, startsWith('Release notes'));
    expect(release.apkUrl.path, endsWith('/BBSA.apk'));
    expect(release.size, 1234);
    expect(release.checksum, digest);
    expect(release.requiresUpdate('0.3.0+4'), isTrue);
    expect(release.requiresUpdate('0.3.1'), isFalse);
  });

  test(
    'allows a missing digest and rejects releases without BBSA.apk',
    () async {
      final client = _Client({
        'tag_name': 'v1.0.0',
        'assets': [
          {
            'name': 'BBSA.apk',
            'browser_download_url': 'https://github.com/droidseek-hub/BBSA/releases/download/v1.0.0/BBSA.apk',
            'size': 1234,
          },
        ],
      });
      expect((await fetchLatestRelease(client)).checksum, isNull);
      await expectLater(
        fetchLatestRelease(_Client({'tag_name': 'v1.0.0', 'assets': []})),
        throwsFormatException,
      );
    },
  );

  for (final status in [403, 429]) {
    test('treats GitHub status $status as a failed check', () async {
      await expectLater(
        fetchLatestRelease(_Client({}, status)),
        throwsA(isA<HttpException>()),
      );
    });
  }
}

class _Client extends Fake implements HttpClient {
  _Client(Map<String, dynamic> json, [int status = 200])
    : request = _Request(_Response(json, status));

  final _Request request;
  late Uri url;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    this.url = url;
    return request;
  }
}

class _Request extends Fake implements HttpClientRequest {
  _Request(this.response);
  final _Response response;

  @override
  final _Headers headers = _Headers();

  @override
  Future<HttpClientResponse> close() async => response;
}

class _Headers extends Fake implements HttpHeaders {
  final values = <String, Object>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name] = value;
  }
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.json, this.statusCode);
  final Map<String, dynamic> json;

  @override
  final int statusCode;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(utf8.encode(jsonEncode(json))).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
