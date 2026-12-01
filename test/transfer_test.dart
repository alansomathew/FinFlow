import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/features/accounts/domain/account_balance.dart';
import 'package:finflow/src/features/insights/domain/simple_tips.dart';
import 'package:finflow/src/features/transactions/data/transaction_repository.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repository_test_helpers.dart';

TransactionModel _cardPayment({
  double amount = 3000,
  String from = 'bank',
  String to = 'card',
}) {
  return TransactionModel(
    id: 'pay1',
    amount: amount,
    category: TransactionCategory.cardPayment.name,
    bucket: BudgetBucket.transfer,
    accountId: from,
    toAccountId: to,
    date: DateTime(2026, 11, 30),
    payee: 'Card bill payment',
  );
}

void main() {
  group('TransactionModel transfer helpers', () {
    test('a transfer is neither income nor spending', () {
      final t = _cardPayment();
      expect(t.isTransfer, isTrue);
      expect(t.isSpending, isFalse);
      expect(t.amountSign, '');
    });

    test('effectOn is minus on the payer, plus on the card, 0 elsewhere', () {
      final t = _cardPayment(amount: 3000);
      expect(t.effectOn('bank'), -3000);
      expect(t.effectOn('card'), 3000);
      expect(t.effectOn('wallet'), 0);
      expect(t.touches('card'), isTrue);
      expect(t.touches('wallet'), isFalse);
    });

    test('card payment and transfer categories resolve by name', () {
      expect(
        TransactionCategory.getByName('Card Payment').bucket,
        BudgetBucket.transfer,
      );
      expect(
        TransactionCategory.getByName('Transfer').bucket,
        BudgetBucket.transfer,
      );
      expect(
        TransactionCategory.presets.any(
          (c) => c.bucket == BudgetBucket.transfer,
        ),
        isFalse,
      );
    });
  });

  test('netChangeByAccount moves a transfer between the two accounts', () {
    final net = netChangeByAccount([
      _cardPayment(amount: 3000),
      TransactionModel(
        id: 'spend',
        amount: 500,
        category: 'Groceries',
        bucket: BudgetBucket.needs,
        accountId: 'card',
        date: DateTime(2026, 11, 29),
        payee: 'Store',
      ),
    ]);
    expect(net['bank'], -3000);
    expect(net['card'], 2500);
  });

  test('tips ignore transfers when summing spending', () {
    final tip = buildSimpleTip(
      transactions: [
        _cardPayment(amount: 14198),
        TransactionModel(
          id: 'spend',
          amount: 300,
          category: 'Groceries',
          bucket: BudgetBucket.needs,
          accountId: 'bank',
          date: DateTime(2026, 11, 5),
          payee: 'Store',
        ),
      ],
      monthlyBudget: 0,
      spentThisMonth: 300,
      now: DateTime(2026, 11, 30),
      formatMoney: (v) => 'Rs${v.round()}',
    );
    expect(tip, contains('Rs300'));
    expect(tip, isNot(contains('14198')));
  });

  group('stored transfers', () {
    late AppDatabase db;
    late ProviderContainer container;

    setUp(() async {
      db = makeTestDatabase();
      container = makeTestContainer(db);
      await insertTestAccount(db, id: 'bank', balance: 10000);
      await insertTestAccount(db, id: 'card', balance: -5000);
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    test('a card payment lowers the bank and the card outstanding', () async {
      final repo = container.read(transactionRepositoryProvider);
      await repo.addTransaction(_cardPayment(amount: 3000));

      expect(await balanceOf(container, 'bank'), 7000);
      expect(await balanceOf(container, 'card'), -2000);

      final saved = (await repo.getTransactions()).single;
      expect(saved.toAccountId, 'card');
      expect(saved.isTransfer, isTrue);
    });

    test('deleting the transfer restores both balances', () async {
      final repo = container.read(transactionRepositoryProvider);
      await repo.addTransaction(_cardPayment(amount: 3000));
      await repo.deleteTransaction('pay1');

      expect(await balanceOf(container, 'bank'), 10000);
      expect(await balanceOf(container, 'card'), -5000);
    });

    test('backfill counts transfers on both sides', () async {
      await container
          .read(transactionRepositoryProvider)
          .addTransaction(_cardPayment(amount: 3000));
      // Pretend the stored balances are the current ones (as the demo
      // seeder does) and derive opening balances from them.
      await db.customStatement(
        "UPDATE accounts SET balance = CASE id WHEN 'bank' THEN 700000 "
        'ELSE -200000 END',
      );
      await db.backfillOpeningBalances();

      final rows = await db.select(db.accounts).get();
      final opening = {for (final r in rows) r.id: r.openingBalance};
      expect(opening['bank'], 10000);
      expect(opening['card'], -5000);
    });
  });
}
