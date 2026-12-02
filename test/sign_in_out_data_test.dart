import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/database/clear_data_service.dart';
import 'package:finflow/src/database/migration_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repository_test_helpers.dart';

Future<void> _seed(AppDatabase db) async {
  await insertTestAccount(db, id: 'a1', balance: 1000);
  await db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          id: 't1',
          amount: 250,
          category: 'Food',
          bucket: 'needs',
          accountId: 'a1',
          date: DateTime(2026, 11, 15),
          payee: 'Cafe',
        ),
      );
}

Future<int> _rows(AppDatabase db) async {
  final accounts = await db.select(db.accounts).get();
  final transactions = await db.select(db.transactions).get();
  return accounts.length + transactions.length;
}

void main() {
  late AppDatabase db;

  setUp(() => db = makeTestDatabase());
  tearDown(() => db.close());

  group('hasUserData', () {
    test('false on an empty phone', () async {
      expect(await db.hasUserData(), isFalse);
    });

    test('true with only an account (no transactions)', () async {
      await insertTestAccount(db, id: 'a1', balance: 500);
      expect(await db.hasUserData(), isTrue);
    });

    test('true with only a monthly income figure', () async {
      await db
          .into(db.monthlyIncome)
          .insert(
            MonthlyIncomeCompanion.insert(
              monthYear: '2026-11',
              salaryAmount: 60000,
            ),
          );
      expect(await db.hasUserData(), isTrue);
    });
  });

  // Regression for the Phase-1 data-loss bug: a failed cloud step must
  // never delete the phone's copy. In tests Firebase isn't set up, so every
  // cloud call fails, which is exactly the failure being guarded against.
  group('a failed cloud step leaves the phone data alone', () {
    test('guest upload failure keeps local data', () async {
      await _seed(db);
      final result = await MigrationService.migrateGuestDataToFirebase(
        'user-1',
        db: db,
        commitTimeout: const Duration(seconds: 2),
      );
      expect(result, MigrationResult.failed);
      expect(await _rows(db), 2);
    });

    test('Clear All Data for a signed-in user keeps local data when the '
        'cloud wipe fails', () async {
      await _seed(db);
      final result = await ClearDataService.clearAll(
        uid: 'user-1',
        db: db,
        timeout: const Duration(seconds: 2),
      );
      expect(result, ClearDataResult.failed);
      expect(await _rows(db), 2);
    });
  });

  test('Clear All Data for a guest wipes the phone', () async {
    await _seed(db);
    final result = await ClearDataService.clearAll(uid: null, db: db);
    expect(result, ClearDataResult.success);
    expect(await _rows(db), 0);
    expect(await db.hasUserData(), isFalse);
  });
}
