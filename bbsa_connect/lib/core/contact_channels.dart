import 'package:material_ui/material_ui.dart';

import '../data/models.dart';

const contactKinds = [
  'phone',
  'whatsapp',
  'email',
  'facebook',
  'address',
  'website',
];

IconData contactIcon(String kind) => switch (kind) {
  'phone' => Icons.call,
  'whatsapp' => Icons.chat,
  'email' => Icons.mail,
  'facebook' => Icons.facebook,
  'website' => Icons.public,
  _ => Icons.location_on,
};

final _phone = RegExp(r'^[0-9 +\-]+$');
final _nonDigit = RegExp(r'\D');
final _email = RegExp(
  r'^[^\s@.]+(?:\.[^\s@.]+)*@(?:[a-zA-Z0-9](?:[a-zA-Z0-9-]*[a-zA-Z0-9])?\.)+[a-zA-Z]{2,}$',
);
final _webPrefix = RegExp(
  r'^(?:[a-z][a-z0-9+.-]*://|https?:|//|www\.)',
  caseSensitive: false,
);
final _whitespace = RegExp(r'\s');

bool _httpsLink(String value) {
  if (!value.startsWith('https://') || value.contains(_whitespace)) {
    return false;
  }
  return Uri.tryParse(value)?.host.isNotEmpty ?? false;
}

String? contactValueError(String kind, String input) {
  final value = input.trim();
  if (value.isEmpty) return 'required';
  return switch (kind) {
    'phone' || 'whatsapp' =>
      _phone.hasMatch(value) && value.replaceAll(_nonDigit, '').length >= 9
          ? null
          : 'contact_invalid_phone',
    'email' => _email.hasMatch(value) ? null : 'contact_invalid_email',
    'facebook' =>
      _httpsLink(value) || !_webPrefix.hasMatch(value)
          ? null
          : 'contact_invalid_facebook',
    'website' => _httpsLink(value) ? null : 'contact_invalid_website',
    _ => null,
  };
}

String _whatsappNumber(String value) {
  final digits = value.replaceAll(_nonDigit, '');
  return digits.startsWith('01') ? '60${digits.substring(1)}' : digits;
}

Uri contactUri(ContactChannel channel) {
  final value = channel.value;
  return switch (channel.kind) {
    'phone' => Uri(scheme: 'tel', path: value.replaceAll(' ', '')),
    'whatsapp' => Uri.https('wa.me', _whatsappNumber(value)),
    'email' => Uri(scheme: 'mailto', path: value),
    'facebook' =>
      _httpsLink(value) || Uri.tryParse(value)?.scheme == 'http'
          ? Uri.parse(value)
          : Uri.parse(
              'https://www.facebook.com/search/top?q=${Uri.encodeComponent(value)}',
            ),
    'website' => Uri.parse(value),
    _ => Uri.parse('https://maps.google.com/?q=${Uri.encodeComponent(value)}'),
  };
}
