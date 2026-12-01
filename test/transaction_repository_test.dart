import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/features/transactions/data/transaction_repository.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repository_test_helpers.dart';

TransactionModel _tx({
  String id = 'tx1',
  double amount = 200,
  BudgetBucket bucket = BudgetBucket.wants,
  String accountId = 'acc1',
}) {
  return TransactionModel(
    id: id,
    amount: amount,
    category: bucket == BudgetBucket.income ? 'Salary' : 'Shopping',
    bucket: bucket,
    accountId: accountId,
    date: DateTime(2026, 12, 5),
    payee: 'Shop',
  );
}

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late TransactionRepository repo;

  setUp(() async {
    db = makeTestDatabase();
    container = makeTestContainer(db);
    repo = container.read(transactionRepositoryProvider);
    await insertTestAccount(db, id: 'acc1', balance: 1000);
    await insertTestAccount(db, id: 'acc2', balance: 0);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('a spend lowers the account balance', () async {
    await repo.addTransaction(_tx(amount: 200));

    expect(await balanceOf(container, 'acc1'), 800);
    expect(await repo.getTransactions(), hasLength(1));
  });

  test('income raises the account balance', () async {
    await repo.addTransaction(_tx(amount: 500, bucket: BudgetBucket.income));

    expect(await balanceOf(container, 'acc1'), 1500);
  });

  test('editing the amount applies only the difference', () async {
    final original = _tx(amount: 200);
    await repo.addTransaction(original);
    await repo.updateTransaction(original, _tx(amount: 300));

    expect(await balanceOf(container, 'acc1'), 700);
  });

  test('moving a spend to another account fixes both balances', () async {
    final original = _tx(amount: 200);
    await repo.addTransaction(original);
    await repo.updateTransaction(original, _tx(amount: 200, accountId: 'acc2'));

    expect(await balanceOf(container, 'acc1'), 1000);
    expect(await balanceOf(container, 'acc2'), -200);
  });

  test('deleting a spend restores the balance', () async {
    await repo.addTransaction(_tx(amount: 200));
    await repo.deleteTransaction('tx1');

    expect(await balanceOf(container, 'acc1'), 1000);
    expect(await repo.getTransactions(), isEmpty);
  });
}
