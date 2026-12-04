import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/features/accounts/data/accounts_repository.dart';
import 'package:finflow/src/features/budget/data/budget_repository.dart';
import 'package:finflow/src/features/transactions/data/transaction_repository.dart';
import 'package:finflow/src/sync/cloud_sync.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repository_test_helpers.dart';

Map<String, dynamic> _account(String id, {double balance = 1000}) => {
  'id': id,
  'name': 'Account $id',
  'type': 'bank',
  'balance': balance,
  'opening_balance': balance,
  'color_hex': '#000000',
};

Map<String, dynamic> _tx(String id, {double amount = 200, String date = ''}) =>
    {
      'id': id,
      'amount': amount,
      'category': 'Food',
      'bucket': 'needs',
      'account_id': 'a1',
      'date': date.isEmpty ? '2026-11-15T10:00:00.000' : date,
    };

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

  Future<List<String>> accountIds() async =>
      (await container.read(accountsRepositoryProvider).getAccounts())
          .map((a) => a.id)
          .toList();

  Future<List<String>> txIds() async =>
      (await container.read(transactionRepositoryProvider).getTransactions())
          .map((t) => t.id)
          .toList();

  test(
    'a cloud account and its transaction land in the phone database',
    () async {
      await applyCloudDocuments(db, 'accounts', [
        CloudDoc('a1', _account('a1', balance: 1000)),
      ]);
      await applyCloudDocuments(db, 'transactions', [
        CloudDoc('t1', _tx('t1', amount: 200)),
      ]);

      expect(await accountIds(), ['a1']);
      expect(await txIds(), ['t1']);
      // The balance is still derived: opening 1000, one 200 expense.
      expect(await balanceOf(container, 'a1'), 800);
    },
  );

  test('a document without an id field uses the document id', () async {
    final data = _account('ignored')..remove('id');
    await applyCloudDocuments(db, 'accounts', [CloudDoc('fromDocId', data)]);
    expect(await accountIds(), ['fromDocId']);
  });

  test('deleted, closed and removed documents are hidden locally', () async {
    await applyCloudDocuments(db, 'accounts', [
      CloudDoc('a1', _account('a1')),
      CloudDoc('a2', _account('a2')),
    ]);
    await applyCloudDocuments(db, 'transactions', [
      CloudDoc('t1', _tx('t1')),
      CloudDoc('t2', _tx('t2')),
    ]);

    await applyCloudDocuments(db, 'accounts', [
      CloudDoc('a2', {..._account('a2'), 'closed': true}),
    ]);
    await applyCloudDocuments(db, 'transactions', [
      CloudDoc('t1', {..._tx('t1'), 'deleted': true}),
      const CloudDoc('t2', null),
    ]);

    expect(await accountIds(), ['a1']);
    expect(await txIds(), isEmpty);
  });

  test('saving again after a delete brings the row back', () async {
    await applyCloudDocuments(db, 'accounts', [CloudDoc('a1', _account('a1'))]);
    await applyCloudDocuments(db, 'transactions', [
      CloudDoc('t1', {..._tx('t1'), 'deleted': true}),
    ]);
    expect(await txIds(), isEmpty);

    await applyCloudDocuments(db, 'transactions', [CloudDoc('t1', _tx('t1'))]);
    expect(await txIds(), ['t1']);
  });

  test('a budget is deleted by its category_month document id', () async {
    final budget = {
      'category': 'Eating Out',
      'month_year': '2026-11',
      'limit_amount': 5000,
    };
    final id = budgetDocId('Eating Out', '2026-11');
    await applyCloudDocuments(db, 'budgets', [CloudDoc(id, budget)]);
    final repo = container.read(budgetRepositoryProvider);
    expect(await repo.getBudgets(monthYear: '2026-11'), hasLength(1));

    await applyCloudDocuments(db, 'budgets', [CloudDoc(id, null)]);
    expect(await repo.getBudgets(monthYear: '2026-11'), isEmpty);
  });

  test('monthly income is copied and removed', () async {
    final repo = container.read(budgetRepositoryProvider);
    await applyCloudDocuments(db, 'monthlyIncome', [
      const CloudDoc('2026-11', {
        'month_year': '2026-11',
        'salary_amount': 85000.5,
      }),
    ]);
    expect(await repo.getMonthlyIncome('2026-11'), 85000.5);

    await applyCloudDocuments(db, 'monthlyIncome', [
      const CloudDoc('2026-11', null),
    ]);
    expect(await repo.getMonthlyIncome('2026-11'), isNull);
  });

  test('one unreadable document is skipped, the rest still apply', () async {
    await applyCloudDocuments(db, 'accounts', [CloudDoc('a1', _account('a1'))]);
    final applied = await applyCloudDocuments(db, 'transactions', [
      CloudDoc('bad', _tx('bad', date: 'not a date')),
      CloudDoc('good', _tx('good')),
    ]);
    expect(applied, 1);
    expect(await txIds(), ['good']);
  });

  test('older documents with a Firestore timestamp date still apply', () async {
    await applyCloudDocuments(db, 'accounts', [CloudDoc('a1', _account('a1'))]);
    await applyCloudDocuments(db, 'transactions', [
      CloudDoc('t1', {
        ..._tx('t1'),
        'date': Timestamp.fromDate(DateTime(2026, 11, 15, 10)),
      }),
    ]);
    final tx =
        (await container.read(transactionRepositoryProvider).getTransactions())
            .single;
    expect(tx.date, DateTime(2026, 11, 15, 10));
  });

  test('a transaction with no or unknown account goes to Unassigned', () async {
    await applyCloudDocuments(db, 'transactions', [
      CloudDoc('blank', {..._tx('blank'), 'account_id': ''}),
      CloudDoc('gone', {..._tx('gone'), 'account_id': 'deleted-elsewhere'}),
    ]);
    final txs = await container
        .read(transactionRepositoryProvider)
        .getTransactions();
    expect(txs.map((t) => t.accountId).toSet(), {unassignedAccountId});
    expect(await accountIds(), [unassignedAccountId]);
  });
  group('docsFromChanges', () {
    CloudChange change(
      String id, {
      bool removed = false,
      bool pending = false,
    }) => (
      id: id,
      removed: removed,
      pending: pending,
      data: removed ? null : {'id': id},
    );

    test('a removed change for a never-confirmed doc is ignored', () {
      // The server rejected this write, so it was never seen there.
      final seen = <String>{};
      final docs = docsFromChanges([change('new', removed: true)], seen);
      expect(docs, isEmpty);
    });

    test('a removed change for a confirmed doc deletes it', () {
      final seen = <String>{};
      docsFromChanges([change('a')], seen);
      final docs = docsFromChanges([change('a', removed: true)], seen);
      expect(docs.single.id, 'a');
      expect(docs.single.data, isNull);
      expect(seen, isEmpty);
    });

    test('changes with pending local writes are skipped', () {
      final seen = <String>{};
      final docs = docsFromChanges([change('a', pending: true)], seen);
      expect(docs, isEmpty);
      expect(seen, isEmpty);
    });
  });
}
