import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/features/budget/data/budget_repository.dart';
import 'package:finflow/src/features/transactions/data/transaction_repository.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repository_test_helpers.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    db = makeTestDatabase();
    container = makeTestContainer(db);
    await insertTestAccount(db, id: 'acc1', balance: 100000);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> addTx(
    String id,
    double amount,
    DateTime date, {
    BudgetBucket bucket = BudgetBucket.needs,
  }) {
    return container
        .read(transactionRepositoryProvider)
        .addTransaction(
          TransactionModel(
            id: id,
            amount: amount,
            category: 'Groceries',
            bucket: bucket,
            accountId: 'acc1',
            date: date,
            payee: 'Store',
          ),
        );
  }

  test('spent counts only that month and ignores income', () async {
    final budgets = container.read(budgetRepositoryProvider);
    await budgets.saveBudget(
      BudgetModel(
        category: 'Groceries',
        monthYear: '2026-03',
        limitAmount: 5000,
        spentAmount: 0,
      ),
    );

    await addTx('mar-1', 600, DateTime(2026, 3, 2));
    await addTx('mar-2', 400, DateTime(2026, 3, 31, 23, 30));
    await addTx('feb', 700, DateTime(2026, 2, 28));
    await addTx('apr', 900, DateTime(2026, 4, 1));
    await addTx(
      'refund',
      999,
      DateTime(2026, 3, 10),
      bucket: BudgetBucket.income,
    );

    final march = await budgets.getBudgets(monthYear: '2026-03');

    expect(march, hasLength(1));
    expect(march.single.limitAmount, 5000);
    expect(march.single.spentAmount, 1000);
  });

  test('spent leaves out transfers and deleted transactions', () async {
    await insertTestAccount(db, id: 'card', balance: 0);
    final txRepo = container.read(transactionRepositoryProvider);
    await addTx('kept', 250.75, DateTime(2026, 3, 5));
    await addTx('deleted', 300, DateTime(2026, 3, 6));
    await txRepo.deleteTransaction('deleted');
    await txRepo.addTransaction(
      TransactionModel(
        id: 'card-bill',
        amount: 5000,
        category: 'Groceries',
        bucket: BudgetBucket.transfer,
        accountId: 'acc1',
        toAccountId: 'card',
        date: DateTime(2026, 3, 7),
        payee: 'Card bill',
      ),
    );

    final spent = await container
        .read(budgetRepositoryProvider)
        .spentByCategory('2026-03');

    expect(spent, {'Groceries': 250.75});
  });

  test('spent sums several categories exactly to the paisa', () async {
    final txRepo = container.read(transactionRepositoryProvider);
    for (var i = 0; i < 10; i++) {
      await addTx('g$i', 0.10, DateTime(2026, 3, 1 + i));
    }
    await txRepo.addTransaction(
      TransactionModel(
        id: 'fuel',
        amount: 1999.99,
        category: 'Fuel',
        bucket: BudgetBucket.wants,
        accountId: 'acc1',
        date: DateTime(2026, 3, 12),
        payee: 'Pump',
      ),
    );

    final spent = await container
        .read(budgetRepositoryProvider)
        .spentByCategory('2026-03');

    expect(spent['Groceries'], 1.0);
    expect(spent['Fuel'], 1999.99);
  });

  group('carry forward into the current month', () {
    // Carry-forward runs only for the real current month, so these use
    // today's date rather than a fixed one.
    final now = DateTime.now();
    final thisMonth = DateTime(now.year, now.month);
    final lastMonth = DateTime(now.year, now.month - 1);
    String key(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

    Future<BudgetModel> carried({
      required double limit,
      required double spent,
      required bool rollover,
      double carriedIn = 0,
    }) async {
      final budgets = container.read(budgetRepositoryProvider);
      await budgets.saveBudget(
        BudgetModel(
          category: 'Groceries',
          monthYear: key(lastMonth),
          limitAmount: limit,
          spentAmount: 0,
          rolloverEnabled: rollover,
          carriedIn: carriedIn,
        ),
      );
      if (spent > 0) {
        await addTx('last', spent, lastMonth.add(const Duration(days: 9)));
      }
      final current = await budgets.getBudgets();
      expect(current.single.monthYear, key(thisMonth));
      return current.single;
    }

    test('without rollover the limit just repeats', () async {
      final b = await carried(limit: 9000, spent: 6000, rollover: false);
      expect(b.limitAmount, 9000);
      expect(b.carriedIn, 0);
    });

    test('rollover adds last month\'s unspent money', () async {
      final b = await carried(limit: 9000, spent: 6000, rollover: true);
      expect(b.limitAmount, 12000);
      expect(b.carriedIn, 3000);
      expect(b.baseLimit, 9000);
      expect(b.rolloverEnabled, isTrue);
    });

    test('carried money does not compound', () async {
      // Last month: own limit 9,000 + 3,000 carried in, 10,000 spent.
      final b = await carried(
        limit: 12000,
        spent: 10000,
        rollover: true,
        carriedIn: 3000,
      );
      expect(b.limitAmount, 11000);
      expect(b.carriedIn, 2000);
    });

    test('an overspent month carries nothing', () async {
      final b = await carried(limit: 9000, spent: 9500, rollover: true);
      expect(b.limitAmount, 9000);
      expect(b.carriedIn, 0);
    });
  });

  test('a month with no limits returns nothing', () async {
    final budgets = container.read(budgetRepositoryProvider);
    expect(await budgets.getBudgets(monthYear: '2026-03'), isEmpty);
  });
}
