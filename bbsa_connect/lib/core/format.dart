import 'l10n.dart';

/// Malaysia wall-clock fields only. Keep the original instant for comparisons and writes.
DateTime malaysiaTime([DateTime? instant]) =>
    (instant ?? DateTime.now()).toUtc().add(const Duration(hours: 8));

String fmtMalaysiaDateTime(Lang lang, DateTime instant) {
  final date = malaysiaTime(instant);
  return '${fmtDateShort(lang, date)}, ${_dd(date.hour)}:${_dd(date.minute)}';
}

const _msShort = ['Jan', 'Feb', 'Mac', 'Apr', 'Mei', 'Jun', 'Jul', 'Ogo', 'Sep', 'Okt', 'Nov', 'Dis'];
const _msLong = [
  'Januari', 'Februari', 'Mac', 'April', 'Mei', 'Jun',
  'Julai', 'Ogos', 'September', 'Oktober', 'November', 'Disember',
];
const _enShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _enLong = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

String _month(Lang lang, int m, {bool long = false}) => switch ((lang, long)) {
      (Lang.ms, false) => _msShort[m - 1],
      (Lang.ms, true) => _msLong[m - 1],
      (Lang.en, false) => _enShort[m - 1],
      (Lang.en, true) => _enLong[m - 1],
    };

String fmtMonthShort(Lang lang, DateTime date) =>
    lang == Lang.ms && date.month == 8 ? 'Ogos' : _month(lang, date.month);

String _dd(int d) => d.toString().padLeft(2, '0');

/// 31 Dis 2026
String fmtDate(Lang lang, DateTime d) => '${_dd(d.day)} ${_month(lang, d.month)} ${d.year}';

/// 12 Sep 2026 (no leading zero, used in lists)
String fmtDateShort(Lang lang, DateTime d) => '${d.day} ${_month(lang, d.month)} ${d.year}';

/// 14 - 15 November 2026 / 14 - 15 Nov 2026
String fmtRange(Lang lang, DateTime a, DateTime b, {bool long = false}) {
  if (a.year == b.year && a.month == b.month) {
    if (a.day == b.day) return '${a.day} ${_month(lang, a.month, long: long)} ${a.year}';
    return '${a.day} - ${b.day} ${_month(lang, a.month, long: long)} ${a.year}';
  }
  return '${a.day} ${_month(lang, a.month, long: long)} - '
      '${b.day} ${_month(lang, b.month, long: long)} ${b.year}';
}

String? formatFee(double? fee, {Lang lang = Lang.ms}) => switch (fee) {
  null => null,
  0 => lang == Lang.ms ? 'Percuma' : 'Free',
  _ => fmtMoney(fee),
};

String fmtMoney(num v) => 'RM${v.toStringAsFixed(2)}';
