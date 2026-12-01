import 'package:drift/drift.dart' show Value;
import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/features/accounts/data/accounts_repository.dart';
import 'package:finflow/src/features/transactions/data/transaction_repository.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repository_test_helpers.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    db = makeTestDatabase();
    container = makeTestContainer(db);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> spend(String id, double amount, {String account = 'acc1'}) {
    return container
        .read(transactionRepositoryProvider)
        .addTransaction(
          TransactionModel(
            id: id,
            amount: amount,
            category: 'Shopping',
            bucket: BudgetBucket.wants,
            accountId: account,
            date: DateTime(2026, 12, 5),
            payee: 'Shop',
          ),
        );
  }

  test('a new account shows the balance the user entered', () async {
    final repo = container.read(accountsRepositoryProvider);
    await repo.addAccount(
      AccountModel(
        id: 'new',
        name: 'Wallet',
        type: 'wallet',
        balance: 300,
        colorHex: '#000000',
      ),
    );

    expect(await balanceOf(container, 'new'), 300);
  });

  test('editing the balance keeps existing transactions counted', () async {
    await insertTestAccount(db, id: 'acc1', balance: 1000);
    await spend('tx1', 200);
    expect(await balanceOf(container, 'acc1'), 800);

    final repo = container.read(accountsRepositoryProvider);
    final current = (await repo.getAccounts()).single;
    await repo.addAccount(current.withBalance(5000));

    expect(await balanceOf(container, 'acc1'), 5000);
    final row = await db.select(db.accounts).getSingle();
    expect(row.openingBalance, 5200);

    // A later spend still moves the shown balance.
    await spend('tx2', 100);
    expect(await balanceOf(container, 'acc1'), 4900);
  });

  test('backfill derives the opening balance from a stored one', () async {
    // A v13 row: balance already includes its transactions.
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            id: 'acc1',
            name: 'Old',
            type: 'bank',
            balance: 850,
            colorHex: '#000000',
          ),
        );
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            id: 'spend',
            amount: 200,
            category: 'Shopping',
            bucket: 'wants',
            accountId: 'acc1',
            date: DateTime(2026, 12, 1),
            payee: 'Shop',
          ),
        );
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            id: 'salary',
            amount: 50,
            category: 'Salary',
            bucket: 'income',
            accountId: 'acc1',
            date: DateTime(2026, 12, 2),
            payee: 'Employer',
            note: const Value('pay'),
          ),
        );

    await db.backfillOpeningBalances();

    final row = await db.select(db.accounts).getSingle();
    expect(row.openingBalance, 1000);
    expect(await balanceOf(container, 'acc1'), 850);
  });
}
