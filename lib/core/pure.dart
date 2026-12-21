// Pure Dart (no Flutter or Supabase imports) so it can be unit tested alone.

/// Splits "food, trip ،gift" into tags; the server lowercases and de-duplicates.
List<String> parseTags(String text) => [
      for (final t in text.split(RegExp(r'[,،]')))
        if (t.trim().isNotEmpty) t.trim(),
    ];

int minorDigits(String currency) =>
    const {'JPY': 0, 'KRW': 0, 'KWD': 3, 'BHD': 3, 'JOD': 3, 'OMR': 3}[currency] ?? 2;

String formatMinor(int value, String currency) {
  final d = minorDigits(currency);
  final s = value.abs().toString().padLeft(d + 1, '0');
  final whole = s.substring(0, s.length - d).replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
  final frac = d == 0 ? '' : '.${s.substring(s.length - d)}';
  return '${value < 0 ? '-' : ''}$whole$frac $currency';
}

String minorToPlain(int value, String currency) {
  final d = minorDigits(currency);
  final s = value.abs().toString().padLeft(d + 1, '0');
  return d == 0
      ? s
      : '${s.substring(0, s.length - d)}.${s.substring(s.length - d)}';
}

/// Parses user input into minor units without floating point.
int parseMinor(String input, String currency) {
  final d = minorDigits(currency);
  // Arabic-Indic digits and the Arabic decimal separator.
  final s = input.trim().replaceAllMapped(RegExp('[٠-٩]'),
      (m) => '${m[0]!.codeUnitAt(0) - 0x0660}').replaceAll('٫', '.');
  final m = RegExp(r'^(\d{1,12})(?:\.(\d*))?$').firstMatch(s);
  final frac = m?[2] ?? '';
  if (m == null || frac.length > d) {
    throw FormatException('Invalid amount', input);
  }
  return int.parse('${m[1]}${frac.padRight(d, '0')}');
}

/// Next date a recurring rule posts; months clamp to the month's last day,
/// matching the server's schedule.
DateTime nextDue(Map<String, dynamic> rule) {
  final start = DateTime.parse(rule['start_on']);
  final n = rule['done'] as int;
  if (rule['every'] == 'week') return start.add(Duration(days: 7 * n));
  final months = rule['every'] == 'year' ? 12 * n : n;
  final first = DateTime(start.year, start.month + months);
  final lastDay = DateTime(first.year, first.month + 1, 0).day;
  return DateTime(first.year, first.month, start.day < lastDay ? start.day : lastDay);
}
