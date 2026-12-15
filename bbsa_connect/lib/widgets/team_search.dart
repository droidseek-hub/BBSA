import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import 'common.dart';

class TeamQuery {
  TeamQuery(String text)
    : _text = text.trim().toLowerCase(),
      _number = _phoneText.hasMatch(text) ? _digits(text) : null,
      words = text
          .toLowerCase()
          .split(RegExp(r'\s+'))
          .where((s) => s.isNotEmpty && s != '-')
          .toList();

  final List<String> words;
  final String _text;
  final String? _number;
  static final _phoneText = RegExp(r'^[\d\s+-]+$');
  static String _digits(String value) => value.replaceAll(RegExp(r'\D'), '');

  bool matches(Iterable<String> fields, {String? phone, String? reference}) {
    if (words.isEmpty) return true;
    final names = fields.join(' ').toLowerCase();
    final ref = reference?.toLowerCase() ?? '';
    final local = _digits(phone ?? '').replaceFirst(RegExp(r'^60'), '0');
    final international = local.replaceFirst(RegExp(r'^0'), '60');
    bool byPhone(String part) =>
        part.length >= 4 &&
        (local.contains(part) || international.contains(part));
    bool byNameOrRef(String word) =>
        names.contains(word) || (word.length >= 4 && ref.contains(word));

    if (_number case final number?) {
      return byPhone(number) || words.every(byNameOrRef);
    }
    // Keep a formatted phone together when followed by a reference.
    bool matchesWord(String word) =>
        byNameOrRef(word) ||
        (_phoneText.hasMatch(word) && byPhone(_digits(word)));
    if (words.every(matchesWord)) return true;
    final parts = _text.replaceAllMapped(
      RegExp(r'(?<!\S)\+?\d+\s*-\s*\d+(?:\s+\d+)*(?!\S)'),
      (match) => _digits(match[0]!),
    );
    return parts != _text && parts.split(RegExp(r'\s+')).every(matchesWord);
  }
}

class TeamSearch extends StatelessWidget {
  const TeamSearch({
    super.key,
    required this.controller,
    required this.count,
    required this.onChanged,
    this.public = false,
  });

  final TextEditingController controller;
  final int count;
  final VoidCallback onChanged;
  final bool public;

  @override
  Widget build(BuildContext context) {
    final ms = context.lang == Lang.ms;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DarkField(
          controller: controller,
          hint: public
              ? (ms ? 'Cari pasukan atau pemain' : 'Search team or player')
              : (ms
                    ? 'Cari pasukan, pemain, telefon atau rujukan'
                    : 'Search team, player, phone or reference'),
          icon: Icons.search,
          onChanged: (_) => onChanged(),
          suffix: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: ms ? 'Kosongkan carian' : 'Clear search',
                  icon: const Icon(Icons.clear),
                  onPressed: () {
                    controller.clear();
                    onChanged();
                  },
                ),
        ),
        const SizedBox(height: 6),
        Text(
          count == 0
              ? (ms ? 'Tiada pasukan sepadan' : 'No matching teams')
              : (ms
                    ? '$count pasukan'
                    : count == 1
                    ? '1 team'
                    : '$count teams'),
        ),
      ],
    );
  }
}
