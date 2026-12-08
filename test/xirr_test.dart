import 'package:finflow/src/features/investments/domain/sip.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('xirr', () {
    test('₹1,000 that becomes ₹1,100 after a year is 10%', () {
      final r = xirr([
        (date: DateTime(2025, 1, 1), amount: -1000),
        (date: DateTime(2026, 1, 1), amount: 1100),
      ]);
      expect(r, closeTo(0.10, 0.0001));
    });

    test('a year of ₹5,000 SIPs worth ₹64,000 is about 12.8%', () {
      final r = xirr([
        for (var m = 1; m <= 12; m++)
          (date: DateTime(2025, m, 5), amount: -5000.0),
        (date: DateTime(2025, 12, 31), amount: 64000),
      ]);
      expect(r, closeTo(0.1282, 0.001));
    });

    test('a loss gives a negative rate', () {
      final r = xirr([
        (date: DateTime(2025, 1, 1), amount: -1000),
        (date: DateTime(2026, 1, 1), amount: 900),
      ]);
      expect(r, closeTo(-0.10, 0.0001));
    });

    test('null without money both paid in and received', () {
      expect(xirr([(date: DateTime(2025, 1, 1), amount: -1000)]), isNull);
      expect(
        xirr([
          (date: DateTime(2025, 1, 1), amount: -1000),
          (date: DateTime(2025, 6, 1), amount: -1000),
        ]),
        isNull,
      );
    });
  });

  group('steppedInstalment', () {
    test('stays the same for the first 12 instalments', () {
      expect(steppedInstalment(5000, 10, 0), 5000);
      expect(steppedInstalment(5000, 10, 11), 5000);
    });

    test('goes up every 12 instalments, compounding', () {
      expect(steppedInstalment(5000, 10, 12), 5500);
      expect(steppedInstalment(5000, 10, 24), 6050);
    });

    test('no step-up keeps the base', () {
      expect(steppedInstalment(5000, null, 40), 5000);
      expect(steppedInstalment(5000, 0, 40), 5000);
    });
  });

  test('sipSummary counts money paid before tracking from the start', () {
    final s = sipSummary(
      paid: [(date: DateTime(2026, 1, 5), amount: 5000)],
      invested: 15000,
      value: 16000,
      start: DateTime(2025, 11, 5),
      today: DateTime(2026, 2, 5),
    );
    expect(s.invested, 15000);
    expect(s.instalments, 1);
    expect(s.gain, 1000);
    expect(s.xirr, isNotNull);
    expect(s.xirr!, greaterThan(0));
  });
}
