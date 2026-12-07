import 'dart:convert';
import 'dart:io';

final _versionPattern = RegExp(
  r'^v?(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+[0-9A-Za-z.-]+)?$',
);

int compareVersions(String left, String right) {
  final a = _versionPattern.firstMatch(left.trim());
  final b = _versionPattern.firstMatch(right.trim());
  if (a == null || b == null) throw const FormatException('Invalid version');

  for (var i = 1; i <= 3; i++) {
    final order = BigInt.parse(a[i]!).compareTo(BigInt.parse(b[i]!));
    if (order != 0) return order;
  }

  final preA = a[4]?.split('.');
  final preB = b[4]?.split('.');
  if (preA == null || preB == null) {
    return (preA == null ? 1 : 0) - (preB == null ? 1 : 0);
  }
  for (var i = 0; i < preA.length && i < preB.length; i++) {
    final x = preA[i];
    final y = preB[i];
    final nx = BigInt.tryParse(x);
    final ny = BigInt.tryParse(y);
    final order = switch ((nx, ny)) {
      (final BigInt n, final BigInt m) => n.compareTo(m),
      (null, final BigInt _) => 1,
      (final BigInt _, null) => -1,
      _ => x.compareTo(y),
    };
    if (order != 0) return order;
  }
  return preA.length.compareTo(preB.length);
}

String? parseMinimumVersion(String notes) => RegExp(
  r'^[ \t]*min-version:[ \t]*(\d+\.\d+\.\d+)[ \t]*\r?$',
  multiLine: true,
).firstMatch(notes)?.group(1);

class AppRelease {
  const AppRelease._(
    this.version,
    this.notes,
    this.apkUrl,
    this.size,
    this.checksum,
  );

  final String version;
  final String notes;
  final Uri apkUrl;
  final int size;
  final String? checksum;

  bool requiresUpdate(String installedVersion) {
    final minimum = parseMinimumVersion(notes);
    return minimum != null && compareVersions(installedVersion, minimum) < 0;
  }

  factory AppRelease.fromJson(Map<String, dynamic> json) {
    final tag = json['tag_name'] as String;
    final version = tag.startsWith('v') ? tag.substring(1) : tag;
    if (!_versionPattern.hasMatch(version)) {
      throw const FormatException('Invalid release tag');
    }
    for (final asset in json['assets'] as List) {
      if (asset['name'] != 'BBSA.apk') continue;
      final url = Uri.parse(asset['browser_download_url'] as String);
      final size = asset['size'] as int;
      final digest = asset['digest'] as String?;
      final checksum = digest == null
          ? null
          : RegExp(r'^sha256:([0-9a-fA-F]{64})$').firstMatch(digest)?.group(1);
      if (url.scheme != 'https' ||
          url.host != 'github.com' ||
          size <= 0 ||
          (digest != null && checksum == null)) {
        throw const FormatException('Invalid BBSA.apk asset');
      }
      return AppRelease._(
        version,
        json['body'] as String? ?? '',
        url,
        size,
        checksum?.toLowerCase(),
      );
    }
    throw const FormatException('Missing BBSA.apk asset');
  }
}

Future<AppRelease> fetchLatestRelease(HttpClient client) async {
  final request = await client.getUrl(
    Uri.parse(
      'https://api.github.com/repos/droidseek-hub/BBSA/releases/latest',
    ),
  );
  request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
  final response = await request.close();
  if (response.statusCode != HttpStatus.ok) {
    throw HttpException('GitHub returned ${response.statusCode}');
  }
  final body = await utf8.decoder.bind(response).join();
  return AppRelease.fromJson(jsonDecode(body) as Map<String, dynamic>);
}
