import 'package:finflow/src/features/insights/domain/simple_tips.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

TransactionModel _tx(
  double amount,
  String category,
  BudgetBucket bucket,
  DateTime date, {
  String payee = 'Shop',
}) {
  return TransactionModel(
    id: '$category-$amount-${date.toIso8601String()}',
    amount: amount,
    category: category,
    bucket: bucket,
    accountId: 'acc1',
    date: date,
    payee: payee,
  );
}

String _money(double v) => 'Rs${v.round()}';

void main() {
  final now = DateTime(2026, 12, 20);

  test('asks the user to log spending when this month has none', () {
    final tip = buildSimpleTip(
      transactions: [
        _tx(500, 'Groceries', BudgetBucket.needs, DateTime(2026, 11, 3)),
      ],
      monthlyBudget: 0,
      spentThisMonth: 0,
      now: now,
      formatMoney: _money,
    );
    expect(tip, contains('Log your spending'));
  });

  test('warns about budget pressure with the real days left', () {
    final tip = buildSimpleTip(
      transactions: [
        _tx(9000, 'Groceries', BudgetBucket.needs, DateTime(2026, 12, 3)),
      ],
      monthlyBudget: 10000,
      spentThisMonth: 9000,
      now: now,
      formatMoney: _money,
    );
    expect(tip, contains('90%'));
    expect(tip, contains('12 days left'));
  });

  test('counts Dining Out for this month only', () {
    final tip = buildSimpleTip(
      transactions: [
        _tx(3000, 'Dining Out', BudgetBucket.wants, DateTime(2026, 12, 2)),
        _tx(2000, 'Dining Out', BudgetBucket.wants, DateTime(2026, 12, 9)),
        _tx(9000, 'Dining Out', BudgetBucket.wants, DateTime(2026, 11, 9)),
      ],
      monthlyBudget: 0,
      spentThisMonth: 5000,
      now: now,
      formatMoney: _money,
    );
    expect(tip, contains('Rs5000 on Dining Out'));
  });

  test('names the real top merchant, never a hardcoded one', () {
    final tip = buildSimpleTip(
      transactions: [
        _tx(
          1500,
          'Shopping',
          BudgetBucket.wants,
          DateTime(2026, 12, 2),
          payee: 'DMart',
        ),
        _tx(
          1200,
          'Shopping',
          BudgetBucket.wants,
          DateTime(2026, 12, 8),
          payee: 'DMart',
        ),
      ],
      monthlyBudget: 0,
      spentThisMonth: 2700,
      now: now,
      formatMoney: _money,
    );
    expect(tip, contains('DMart'));
    expect(tip, isNot(contains('Swiggy')));
    expect(tip, isNot(contains('Zomato')));
  });

  test('ignores income when summarising spending', () {
    final tip = buildSimpleTip(
      transactions: [
        _tx(50000, 'Salary', BudgetBucket.income, DateTime(2026, 12, 1)),
        _tx(300, 'Groceries', BudgetBucket.needs, DateTime(2026, 12, 5)),
      ],
      monthlyBudget: 0,
      spentThisMonth: 300,
      now: now,
      formatMoney: _money,
    );
    expect(tip, contains('Rs300'));
    expect(tip, contains('1 transaction'));
  });
}
