import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/features/budget/data/budget_repository.dart';
import 'package:finflow/src/features/budget/data/custom_categories_repository.dart';
import 'package:finflow/src/features/transactions/data/recurring_repository.dart';
import 'package:finflow/src/features/transactions/data/transaction_repository.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repository_test_helpers.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  final pets = CustomCategoryModel(
    id: 'c1',
    name: 'Pets',
    icon: '🐶',
    colorHex: '#123456',
    bucket: BudgetBucket.wants,
  );

  setUp(() async {
    db = makeTestDatabase();
    container = makeTestContainer(db);
    await insertTestAccount(db, id: 'acc1', balance: 100000);
    final repo = container.read(customCategoriesRepositoryProvider);
    await repo.saveCustomCategory(pets);
    await container
        .read(transactionRepositoryProvider)
        .addTransaction(
          TransactionModel(
            id: 't1',
            amount: 500,
            category: 'Pets',
            bucket: BudgetBucket.wants,
            accountId: 'acc1',
            date: DateTime(2026, 12, 2),
            payee: 'Vet',
          ),
        );
    await container
        .read(budgetRepositoryProvider)
        .saveBudget(
          BudgetModel(
            category: 'Pets',
            monthYear: '2026-12',
            limitAmount: 2000,
            spentAmount: 0,
          ),
        );
    await container
        .read(recurringRepositoryProvider)
        .addRule(
          amount: 300,
          category: 'Pets',
          bucket: BudgetBucket.wants,
          accountId: 'acc1',
          payee: 'Pet food',
          note: '',
          frequency: 'monthly',
          nextDueDate: DateTime(2027, 1, 2),
        );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('renaming moves transactions, budgets and repeats', () async {
    final repo = container.read(customCategoriesRepositoryProvider);
    expect(await repo.rename(pets, 'Pet Care'), 1);

    final names = (await repo.getCustomCategories()).map((c) => c.name);
    expect(names, ['Pet Care']);
    final tx = await db.select(db.transactions).getSingle();
    expect(tx.category, 'Pet Care');
    final budgets = container.read(budgetRepositoryProvider);
    expect(
      (await budgets.getBudgets(monthYear: '2026-12')).map((b) => b.category),
      ['Pet Care'],
    );
    final rule = await db.select(db.recurringRules).getSingle();
    expect(rule.category, 'Pet Care');
  });

  test('deleting moves transactions to the chosen category', () async {
    final repo = container.read(customCategoriesRepositoryProvider);
    final shopping = TransactionCategory.getByName('Shopping');
    expect(await repo.delete(pets, shopping), 1);

    expect(await repo.getCustomCategories(), isEmpty);
    final tx = await db.select(db.transactions).getSingle();
    expect(tx.category, 'Shopping');
    expect(
      await container
          .read(budgetRepositoryProvider)
          .getBudgets(monthYear: '2026-12'),
      isEmpty,
    );
    final rule = await db.select(db.recurringRules).getSingle();
    expect(rule.category, 'Shopping');
  });

  test('a recurring payment can be changed and stopped', () async {
    final repo = container.read(recurringRepositoryProvider);
    final rule = (await repo.getActiveRules()).single;
    await repo.updateRule(
      rule.id,
      amount: 450,
      payee: 'Pet shop',
      frequency: 'weekly',
      nextDueDate: DateTime(2027, 1, 9),
    );
    final changed = (await repo.getActiveRules()).single;
    expect(changed.amount, 450);
    expect(changed.frequency, 'weekly');
    expect(changed.payee, 'Pet shop');

    await repo.deactivate(rule.id);
    expect(await repo.getActiveRules(), isEmpty);
  });
}
