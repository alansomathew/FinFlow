import 'package:finflow/src/features/debt/domain/amortization_engine.dart';
import 'package:finflow/src/features/debt/domain/loan_progress.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final start = DateTime(2026, 5, 15);

  LoanProgress on(DateTime day) => loanProgress(
    principal: 120000,
    annualRate: 12,
    tenureMonths: 12,
    emiAmount: 10661.85,
    start: start,
    asOf: day,
  );

  test('counts EMIs due by the day, including the day itself', () {
    expect(on(DateTime(2026, 6, 14)).paid, 0);
    expect(on(DateTime(2026, 6, 15)).paid, 1);
    expect(on(DateTime(2026, 11, 20)).paid, 6);
    expect(on(DateTime(2026, 11, 20)).remaining, 6);
  });

  test('balance is the schedule\'s closing balance after the paid EMIs', () {
    final p = on(DateTime(2026, 11, 20));
    final schedule = AmortizationEngine.generateSchedule(
      principal: 120000,
      annualRate: 12,
      tenureMonths: 12,
      emiAmount: 10661.85,
    );
    expect(p.outstanding, schedule[5].closingBalance);
    expect(p.principalPaid + p.outstanding, closeTo(120000, 1));
    expect(p.interestPaid, greaterThan(0));
    expect(p.nextDue, DateTime(2026, 12, 15));
    expect(p.lastDue, DateTime(2027, 5, 15));
  });

  test('nothing paid yet: balance is the full amount', () {
    final p = on(DateTime(2026, 5, 20));
    expect(p.paid, 0);
    expect(p.outstanding, 120000);
    expect(p.nextDue, DateTime(2026, 6, 15));
  });

  test('a finished loan owes nothing', () {
    final p = on(DateTime(2027, 6, 1));
    expect(p.isClosed, isTrue);
    expect(p.remaining, 0);
    expect(p.outstanding, 0);
    expect(p.nextDue, isNull);
  });

  group('startDateForPaid', () {
    final today = DateTime(2026, 11, 20);

    test('EMI day already passed this month', () {
      final s = startDateForPaid(paid: 6, day: 15, today: today);
      expect(s, DateTime(2026, 5, 15));
      expect(
        loanProgress(
          principal: 1000,
          annualRate: 0,
          tenureMonths: 12,
          emiAmount: 100,
          start: s,
          asOf: today,
        ).paid,
        6,
      );
    });

    test('EMI day still ahead this month', () {
      expect(
        startDateForPaid(paid: 6, day: 25, today: today),
        DateTime(2026, 4, 25),
      );
    });

    test('none paid: the first EMI is the next EMI day', () {
      final s = startDateForPaid(paid: 0, day: 15, today: today);
      expect(emiDueDate(s, 1), DateTime(2026, 12, 15));
    });

    test('across the year end', () {
      expect(
        startDateForPaid(paid: 14, day: 10, today: today),
        DateTime(2025, 9, 10),
      );
    });
  });
}
