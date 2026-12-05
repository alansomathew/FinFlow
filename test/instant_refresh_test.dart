import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/database/database_provider.dart';
import 'package:finflow/src/features/accounts/data/accounts_repository.dart';
import 'package:finflow/src/features/auth/data/auth_repository.dart';
import 'package:finflow/src/features/budget/data/budget_repository.dart';
import 'package:finflow/src/features/insights/data/daily_budget_repository.dart';
import 'package:finflow/src/features/transactions/data/transaction_repository.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:finflow/src/services/notification_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_notification_service.dart';
import 'repository_test_helpers.dart';

/// A save must show on every screen as soon as it returns: the lists the
/// screens watch are already reloaded, with no extra refresh needed.
void main() {
  late AppDatabase db;
  late ProviderContainer container;
  final now = DateTime(2026, 12, 5, 12);
  final month = '2026-12';

  setUp(() async {
    db = makeTestDatabase();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        authProvider.overrideWith((ref) => AuthNotifier.test(testGuest)),
        clockProvider.overrideWithValue(() => now),
        notificationServiceProvider.overrideWithValue(
          FakeNotificationService(),
        ),
      ],
    );
    await insertTestAccount(db, id: 'acc', balance: 1000);
    await container
        .read(budgetRepositoryProvider)
        .saveBudget(
          BudgetModel(
            category: 'Shopping',
            monthYear: month,
            limitAmount: 5000,
            spentAmount: 0,
          ),
        );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  /// Reads a list provider once it has loaded.
  Future<List<T>> loaded<T>(
    ProviderListenable<AsyncValue<List<T>>> provider,
  ) async {
    for (var i = 0; i < 50; i++) {
      final value = container.read(provider);
      if (value.hasValue) return value.requireValue;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    throw StateError('$provider never loaded');
  }

  test('adding a transaction updates balance and budget at once', () async {
    final keepAlive = [
      container.listen(accountListProvider, (_, _) {}),
      container.listen(budgetListProvider, (_, _) {}),
      container.listen(transactionListProvider, (_, _) {}),
    ];
    await loaded(accountListProvider);
    await loaded(budgetListProvider);
    await loaded(transactionListProvider);

    await container
        .read(transactionListProvider.notifier)
        .add(
          TransactionModel(
            id: 't1',
            amount: 200,
            category: 'Shopping',
            bucket: BudgetBucket.wants,
            accountId: 'acc',
            date: now,
            payee: 'Shop',
          ),
        );

    // No waiting: the lists are already current when add() returns.
    expect(container.read(transactionListProvider).requireValue, hasLength(1));
    final account = container
        .read(accountListProvider)
        .requireValue
        .singleWhere((a) => a.id == 'acc');
    expect(account.balance, 800);
    final budget = container
        .read(budgetListProvider)
        .requireValue
        .singleWhere((b) => b.category == 'Shopping' && b.monthYear == month);
    expect(budget.spentAmount, 200);

    // Let the after-save budget check finish before the container goes.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    for (final sub in keepAlive) {
      sub.close();
    }
  });

  test('reloading keeps the old list visible instead of a spinner', () async {
    final states = <AsyncValue<List<AccountModel>>>[];
    final sub = container.listen(
      accountListProvider,
      (_, next) => states.add(next),
    );
    await loaded(accountListProvider);
    states.clear();

    await container.read(accountListProvider.notifier).refresh();

    expect(states.where((s) => s.isLoading && !s.hasValue), isEmpty);
    sub.close();
  });
}
