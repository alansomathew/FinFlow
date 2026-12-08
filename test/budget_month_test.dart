import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/features/budget/data/budget_repository.dart';
import 'package:finflow/src/features/transactions/data/transaction_repository.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:finflow/src/utils/month_key.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repository_test_helpers.dart';

void main() {
  tearDown(() => budgetStartDay = 1);

  group('calendar months (start day 1)', () {
    test('are the same as before', () {
      expect(budgetMonthOf(DateTime(2026, 12, 31)), '2026-12');
      final r = budgetMonthRange('2026-02');
      expect(r.start, DateTime(2026, 2));
      expect(r.end, DateTime(2026, 3));
      expect(budgetMonthLength(DateTime(2026, 2, 10)), 28);
      expect(budgetDayOf(DateTime(2026, 2, 10)), 10);
      expect(daysLeftInMonth(DateTime(2026, 2, 28)), 1);
      expect(budgetMonthSpan('2026-02'), isNull);
    });
  });

  group('budget months starting on the 25th', () {
    setUp(() => budgetStartDay = 25);

    test('are named after the month they end in', () {
      expect(budgetMonthOf(DateTime(2026, 11, 24)), '2026-11');
      expect(budgetMonthOf(DateTime(2026, 11, 25)), '2026-12');
      expect(budgetMonthOf(DateTime(2026, 12, 24, 23, 59)), '2026-12');
      expect(budgetMonthOf(DateTime(2026, 12, 25)), '2027-01');
    });

    test('run from the 25th to the 24th', () {
      final r = budgetMonthRange('2027-01');
      expect(r.start, DateTime(2026, 12, 25));
      expect(r.end, DateTime(2027, 1, 25));
      expect(budgetMonthSpan('2026-12'), '25 Nov – 24 Dec');
    });

    test('days are counted within the period', () {
      expect(budgetMonthLength(DateTime(2026, 12, 7)), 30);
      expect(budgetDayOf(DateTime(2026, 11, 25)), 1);
      expect(budgetDayOf(DateTime(2026, 12, 24)), 30);
      expect(daysLeftInMonth(DateTime(2026, 12, 24)), 1);
      expect(daysLeftInMonth(DateTime(2026, 11, 25)), 30);
    });
  });

  test('shiftMonthKey crosses years', () {
    expect(shiftMonthKey('2026-01', -1), '2025-12');
    expect(shiftMonthKey('2026-12', 1), '2027-01');
  });

  test('budget spending follows the chosen period', () async {
    final db = makeTestDatabase();
    final container = makeTestContainer(db);
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    await insertTestAccount(db, id: 'acc1', balance: 100000);
    Future<void> add(String id, DateTime date) => container
        .read(transactionRepositoryProvider)
        .addTransaction(
          TransactionModel(
            id: id,
            amount: 100,
            category: 'Groceries',
            bucket: BudgetBucket.needs,
            accountId: 'acc1',
            date: date,
            payee: 'Store',
          ),
        );
    await add('before', DateTime(2026, 11, 24));
    await add('first', DateTime(2026, 11, 25));
    await add('last', DateTime(2026, 12, 24, 22));
    await add('after', DateTime(2026, 12, 25));

    budgetStartDay = 25;
    final budgets = container.read(budgetRepositoryProvider);
    expect((await budgets.spentByCategory('2026-12'))['Groceries'], 200);

    budgetStartDay = 1;
    expect((await budgets.spentByCategory('2026-12'))['Groceries'], 300);
  });
}
