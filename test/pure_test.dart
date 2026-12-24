// Run with: dart run test/pure_test.dart   (no packages needed)
import '../lib/core/pure.dart';

var _failed = 0;
void check(bool ok, String name) {
  if (!ok) {
    _failed++;
    print('FAIL: $name');
  }
}

bool throws(void Function() f) {
  try {
    f();
    return false;
  } catch (_) {
    return true;
  }
}

void main() {
  // Parsing: exact decimal text to minor units, never through floating point.
  check(parseMinor('12.34', 'USD') == 1234, 'parse 12.34');
  check(parseMinor('12', 'USD') == 1200, 'parse whole');
  check(parseMinor('0.5', 'USD') == 50, 'parse 0.5');
  check(parseMinor('12.', 'USD') == 1200, 'parse trailing dot');
  check(parseMinor('0.1', 'USD') + parseMinor('0.2', 'USD') == parseMinor('0.3', 'USD'), '0.1+0.2');
  check(parseMinor('5', 'JPY') == 5, 'JPY has no decimals');
  check(parseMinor('1.234', 'KWD') == 1234, 'KWD has 3 decimals');
  check(parseMinor('١٢٫٣٤', 'USD') == 1234, 'Arabic-Indic digits and separator');
  check(parseMinor(' 7.00 ', 'USD') == 700, 'trims spaces');
  check(parseMinor('999999999999.99', 'USD') == 99999999999999, 'largest accepted');
  check(throws(() => parseMinor('12.345', 'USD')), 'too many decimals');
  check(throws(() => parseMinor('5.5', 'JPY')), 'JPY rejects decimals');
  check(throws(() => parseMinor('', 'USD')), 'empty');
  check(throws(() => parseMinor('-5', 'USD')), 'negative');
  check(throws(() => parseMinor('1,5', 'USD')), 'comma');
  check(throws(() => parseMinor('abc', 'USD')), 'letters');
  check(throws(() => parseMinor('1e5', 'USD')), 'exponent');
  check(throws(() => parseMinor('1234567890123', 'USD')), '13 digits');

  // Formatting.
  check(formatMinor(123456, 'USD') == '1,234.56 USD', 'format grouping');
  check(formatMinor(-5, 'USD') == '-0.05 USD', 'format small negative');
  check(formatMinor(0, 'USD') == '0.00 USD', 'format zero');
  check(formatMinor(1234567, 'JPY') == '1,234,567 JPY', 'format JPY');
  check(formatMinor(1234, 'KWD') == '1.234 KWD', 'format KWD');
  check(formatMinor(100000000, 'USD') == '1,000,000.00 USD', 'format millions');
  check(minorToPlain(1234, 'USD') == '12.34', 'plain');
  check(minorToPlain(-1234, 'USD') == '12.34', 'plain is unsigned');
  check(minorToPlain(7, 'USD') == '0.07', 'plain small');
  check(minorToPlain(5, 'JPY') == '5', 'plain JPY');
  for (final v in [0, 1, 99, 100, 123456, 99999999999]) {
    for (final c in ['USD', 'JPY', 'KWD']) {
      check(parseMinor(minorToPlain(v, c), c) == v, 'round trip $v $c');
    }
  }

  // Tags.
  check(parseTags('a, b ،c ,, ').join('|') == 'a|b|c', 'tags split on , and ،');
  check(parseTags('   ').isEmpty, 'blank tags');

  // Recurring schedule (must match the server: clamp to month end from the start date).
  DateTime due(String start, String every, int done) =>
      nextDue({'start_on': start, 'every': every, 'done': done});
  check(due('2026-01-31', 'month', 0) == DateTime(2026, 1, 31), 'month 0');
  check(due('2026-01-31', 'month', 1) == DateTime(2026, 2, 28), 'month clamps to Feb 28');
  check(due('2026-01-31', 'month', 2) == DateTime(2026, 3, 31), 'month returns to the 31st');
  check(due('2026-01-31', 'month', 3) == DateTime(2026, 4, 30), 'month clamps to Apr 30');
  check(due('2026-01-01', 'week', 2) == DateTime(2026, 1, 15), 'week');
  check(due('2024-02-29', 'year', 1) == DateTime(2025, 2, 28), 'year clamps leap day');
  check(due('2024-02-29', 'year', 4) == DateTime(2028, 2, 29), 'year keeps leap day');
  check(due('2026-11-30', 'month', 3) == DateTime(2027, 2, 28), 'month crosses year');

  print(_failed == 0 ? 'ALL PURE TESTS PASSED' : '$_failed FAILED');
  if (_failed != 0) throw 'tests failed';
}
