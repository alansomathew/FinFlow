import 'package:finflow/src/features/insights/domain/stability_engine.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

TransactionModel _tx(String category, BudgetBucket bucket) => TransactionModel(
  id: 'x',
  amount: 100,
  category: category,
  bucket: bucket,
  accountId: 'a',
  date: DateTime(2026, 11, 5),
  payee: 'p',
);

void main() {
  group('worked example from the architecture doc', () {
    // ₹15,000 flexible budget, 30-day month (November), ₹2,000 spent on
    // days 1-4, ₹1,400 spent on day 5.
    final day5 = StabilityEngine.dailyBudget(
      flexibleBudget: 15000,
      spentBeforeToday: 2000,
      spentToday: 1400,
      today: DateTime(2026, 11, 5, 18, 30),
    );

    test('starts at ₹500 a day', () {
      expect(day5.startingDailyLimit, 500);
      expect(day5.todayLimit, 500);
    });

    test('day 5 is ₹900 over', () {
      expect(day5.isOverToday, isTrue);
      expect(day5.overToday, 900);
      expect(day5.leftToday, 0);
    });

    test('the next 25 days get ₹464 a day', () {
      expect(day5.daysAfterToday, 25);
      expect(day5.remainingAfterToday, 11600);
      expect(day5.nextDaysLimit, 464);
      expect(day5.isRedZone, isFalse);
    });
  });

  test('underspending raises the next days\' limit', () {
    final b = StabilityEngine.dailyBudget(
      flexibleBudget: 15000,
      spentBeforeToday: 2000,
      spentToday: 100,
      today: DateTime(2026, 11, 5),
    );
    expect(b.isOverToday, isFalse);
    expect(b.leftToday, 400);
    expect(b.nextDaysLimit, 516);
  });

  test('limits round down to the paisa', () {
    final b = StabilityEngine.dailyBudget(
      flexibleBudget: 1000,
      spentBeforeToday: 0,
      spentToday: 0,
      today: DateTime(2026, 11, 1),
    );
    expect(b.todayLimit, 33.33);
  });

  test('a spent-out budget gives ₹0, never negative', () {
    final b = StabilityEngine.dailyBudget(
      flexibleBudget: 15000,
      spentBeforeToday: 16000,
      spentToday: 200,
      today: DateTime(2026, 11, 20),
    );
    expect(b.todayLimit, 0);
    expect(b.nextDaysLimit, 0);
    expect(b.isExhausted, isTrue);
    expect(b.usedFractionToday, 1);
  });

  test('red zone when the new limit is under half the starting one', () {
    final b = StabilityEngine.dailyBudget(
      flexibleBudget: 15000,
      spentBeforeToday: 9000,
      spentToday: 2000,
      today: DateTime(2026, 11, 10),
    );
    // 4,000 left over 20 days = ₹200 < ₹250.
    expect(b.nextDaysLimit, 200);
    expect(b.isRedZone, isTrue);
  });

  test('the last day of the month has no next-days limit', () {
    final b = StabilityEngine.dailyBudget(
      flexibleBudget: 3100,
      spentBeforeToday: 3000,
      spentToday: 0,
      today: DateTime(2026, 12, 31),
    );
    expect(b.daysLeftIncludingToday, 1);
    expect(b.todayLimit, 100);
    expect(b.nextDaysLimit, isNull);
    expect(b.isRedZone, isFalse);
  });

  test('February in a leap year has 29 days', () {
    expect(StabilityEngine.daysInMonth(DateTime(2028, 2, 10)), 29);
    expect(StabilityEngine.daysInMonth(DateTime(2027, 2, 10)), 28);
  });

  group('flexibleBudget', () {
    test('sums Wants and variable Needs envelopes only', () {
      final budget = StabilityEngine.flexibleBudget(
        envelopes: [
          (category: 'Groceries', limit: 6000),
          (category: 'Dining Out', limit: 4000),
          (category: 'Transport', limit: 5000),
          (category: 'Rent', limit: 20000),
          (category: 'Subscriptions', limit: 800),
          (category: 'SIP', limit: 10000),
        ],
      );
      expect(budget, 15000);
    });

    test('falls back to 80% of income minus fixed commitments', () {
      final budget = StabilityEngine.flexibleBudget(
        envelopes: [(category: 'Rent', limit: 20000)],
        monthlyIncome: 60000,
        fixedSpentThisMonth: 22000,
      );
      // 48,000 − max(20,000, 22,000)
      expect(budget, 26000);
    });

    test('is null with no flexible envelope and no income', () {
      expect(StabilityEngine.flexibleBudget(envelopes: const []), isNull);
    });
  });

  group('isFlexible', () {
    test('variable Needs and Wants count', () {
      expect(
        StabilityEngine.isFlexible(_tx('Groceries', BudgetBucket.needs)),
        isTrue,
      );
      expect(
        StabilityEngine.isFlexible(_tx('Dining Out', BudgetBucket.wants)),
        isTrue,
      );
      expect(
        StabilityEngine.isFlexible(_tx('My hobby', BudgetBucket.wants)),
        isTrue,
      );
    });

    test('fixed commitments, savings, income and transfers do not', () {
      expect(
        StabilityEngine.isFlexible(_tx('Rent', BudgetBucket.needs)),
        isFalse,
      );
      expect(
        StabilityEngine.isFlexible(_tx('EMI', BudgetBucket.needs)),
        isFalse,
      );
      expect(
        StabilityEngine.isFlexible(_tx('SIP', BudgetBucket.savings)),
        isFalse,
      );
      expect(
        StabilityEngine.isFlexible(_tx('Salary', BudgetBucket.income)),
        isFalse,
      );
      expect(
        StabilityEngine.isFlexible(_tx('Card Payment', BudgetBucket.transfer)),
        isFalse,
      );
    });
  });
}
