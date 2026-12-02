import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/database/database_provider.dart';
import 'package:finflow/src/features/auth/data/auth_repository.dart';
import 'package:finflow/src/features/budget/data/budget_repository.dart';
import 'package:finflow/src/features/insights/data/daily_budget_repository.dart';
import 'package:finflow/src/features/transactions/data/transaction_repository.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repository_test_helpers.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late DateTime now;
  var txCount = 0;

  setUp(() async {
    db = makeTestDatabase();
    now = DateTime(2026, 11, 5, 20);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        authProvider.overrideWith((ref) => AuthNotifier.test(testGuest)),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    await insertTestAccount(db, id: 'acc', balance: 100000);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  DailyBudgetRepository repo() => container.read(dailyBudgetRepositoryProvider);

  Future<void> setBudgets() async {
    final budgets = container.read(budgetRepositoryProvider);
    for (final (category, limit) in [
      ('Groceries', 9000.0),
      ('Dining Out', 6000.0),
      ('Rent', 20000.0),
    ]) {
      await budgets.saveBudget(
        BudgetModel(
          category: category,
          monthYear: '2026-11',
          limitAmount: limit,
          spentAmount: 0,
        ),
      );
    }
  }

  Future<void> spend(
    double amount,
    DateTime date, {
    String category = 'Groceries',
    BudgetBucket bucket = BudgetBucket.needs,
  }) {
    return container
        .read(transactionRepositoryProvider)
        .addTransaction(
          TransactionModel(
            id: 'tx${txCount++}',
            amount: amount,
            category: category,
            bucket: bucket,
            accountId: 'acc',
            date: date,
            payee: 'Shop',
          ),
        );
  }

  /// The worked example: ₹2,000 over days 1-4, ₹1,400 on day 5, and rent
  /// that must not count.
  Future<void> workedExample() async {
    await setBudgets();
    await spend(20000, DateTime(2026, 11, 1, 9), category: 'Rent');
    for (var d = 1; d <= 4; d++) {
      await spend(500, DateTime(2026, 11, d, 13));
    }
    await spend(
      1400,
      DateTime(2026, 11, 5, 19),
      category: 'Dining Out',
      bucket: BudgetBucket.wants,
    );
  }

  test('today\'s budget comes from the phone database', () async {
    await workedExample();
    final b = (await repo().budgetFor())!;
    expect(b.flexibleBudget, 15000);
    expect(b.todayLimit, 500);
    expect(b.spentToday, 1400);
    expect(b.nextDaysLimit, 464);
  });

  test('no flexible budget means no daily budget and no log', () async {
    expect(await repo().budgetFor(), isNull);
    await repo().refreshLog();
    expect(await repo().dayFor(now), isNull);
  });

  test('first run records only today, as open', () async {
    await workedExample();
    await repo().refreshLog();

    final today = (await repo().dayFor(now))!;
    expect(today.status, DayStatus.open);
    expect(today.limitAmount, 500);
    expect(today.spentAmount, 1400);
    expect(await repo().dayFor(DateTime(2026, 11, 4)), isNull);
    expect(await repo().streak(), 0);
  });

  test('opening the app days later closes the missed days', () async {
    await workedExample();
    await repo().refreshLog();

    now = DateTime(2026, 11, 8, 9);
    await repo().refreshLog();

    expect(
      (await repo().dayFor(DateTime(2026, 11, 5)))!.status,
      DayStatus.over,
    );
    final day6 = (await repo().dayFor(DateTime(2026, 11, 6)))!;
    expect(day6.status, DayStatus.within);
    expect(day6.limitAmount, 464);
    expect(
      (await repo().dayFor(DateTime(2026, 11, 7)))!.status,
      DayStatus.within,
    );
    expect((await repo().dayFor(now))!.status, DayStatus.open);
    // 6th and 7th within; the 5th was over.
    expect(await repo().streak(), 2);
  });

  test('the overspend alert mark survives a refresh', () async {
    await workedExample();
    await repo().refreshLog();
    final at = DateTime(2026, 11, 5, 19, 1);
    await repo().markAlerted(now, at);

    await spend(50, DateTime(2026, 11, 5, 19, 30));
    await repo().refreshLog();

    final today = (await repo().dayFor(now))!;
    expect(today.alertedAt, at);
    expect(today.spentAmount, 1450);
  });

  test('a day with no log row breaks the streak', () async {
    await workedExample();
    now = DateTime(2026, 11, 6, 9);
    await repo().refreshLog(); // first run: only the 6th, open
    now = DateTime(2026, 11, 9, 9);
    await repo().refreshLog(); // closes 6, 7, 8

    expect(await repo().streak(), 3);
    expect(await repo().dayFor(DateTime(2026, 11, 5)), isNull);
  });
}
