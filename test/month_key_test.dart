import 'package:finflow/src/utils/month_key.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('daysInMonth', () {
    test('handles 28, 29, 30 and 31-day months', () {
      expect(daysInMonth(DateTime(2027, 2, 10)), 28);
      expect(daysInMonth(DateTime(2028, 2, 10)), 29);
      expect(daysInMonth(DateTime(2026, 4, 10)), 30);
      expect(daysInMonth(DateTime(2026, 12, 10)), 31);
    });
  });

  group('daysLeftInMonth', () {
    test('is 1 on the last day of the month, never 0', () {
      expect(daysLeftInMonth(DateTime(2026, 12, 31)), 1);
      expect(daysLeftInMonth(DateTime(2027, 2, 28)), 1);
    });

    test('counts today on the first day', () {
      expect(daysLeftInMonth(DateTime(2026, 4, 1)), 30);
      expect(daysLeftInMonth(DateTime(2026, 12, 1)), 31);
    });
  });
}
