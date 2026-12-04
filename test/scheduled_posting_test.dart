import 'package:drift/drift.dart' show Value;
import 'package:finflow/src/background/background_runner.dart';
import 'package:finflow/src/background/tasks/post_scheduled.dart';
import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/database/database_provider.dart';
import 'package:finflow/src/features/auth/data/auth_repository.dart';
import 'package:finflow/src/features/debt/data/debt_repository.dart';
import 'package:finflow/src/features/insights/data/daily_budget_repository.dart';
import 'package:finflow/src/features/transactions/data/transaction_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:finflow/src/services/notification_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_notification_service.dart';

import 'repository_test_helpers.dart';

void main() {
  test('EMI due dates keep the day, or the month\'s last day', () {
    expect(emiDueDate(DateTime(2026, 8, 15), 1), DateTime(2026, 9, 15));
    expect(emiDueDate(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
    expect(emiDueDate(DateTime(2026, 1, 31), 2), DateTime(2026, 3, 31));
    expect(emiDueDate(DateTime(2026, 11, 30), 3), DateTime(2027, 2, 28));
  });

  group('ScheduledPosting', () {
    late AppDatabase db;
    late ProviderContainer container;
    late DateTime now;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = makeTestDatabase();
      now = DateTime(2026, 11, 20, 9);
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          authProvider.overrideWith((ref) => AuthNotifier.test(testGuest)),
          clockProvider.overrideWithValue(() => now),
        ],
      );
      await insertTestAccount(db, id: 'bank', balance: 100000);
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    Future<void> addRule({DateTime? due}) {
      return db
          .into(db.recurringRules)
          .insert(
            RecurringRulesCompanion.insert(
              id: 'rent',
              amount: 20000,
              category: 'Rent',
              bucket: 'needs',
              accountId: 'bank',
              payee: 'Landlord',
              frequency: 'monthly',
              nextDueDate: due ?? DateTime(2026, 11, 1),
            ),
          );
    }

    Future<void> addLoan({
      required String id,
      bool cardEmi = false,
      DateTime? added,
    }) {
      return db
          .into(db.loans)
          .insert(
            LoansCompanion.insert(
              id: id,
              lenderName: 'HDFC',
              loanAmount: 120000,
              interestRate: 10,
              tenureMonths: 12,
              startDate: '2026-08-15',
              emiAmount: 10550,
              debitAccountId: 'bank',
              isCardEmi: Value(cardEmi),
              createdAt: Value(added ?? DateTime(2026, 9, 1)),
            ),
          );
    }

    Future<List<Transaction>> allRows() => db.select(db.transactions).get();

    Future<int> post() => container.read(scheduledPostingProvider).postDue();

    Future<void> rewindRule() async {
      await (db.update(
        db.recurringRules,
      )..where((r) => r.id.equals('rent'))).write(
        RecurringRulesCompanion(nextDueDate: Value(DateTime(2026, 11, 1))),
      );
    }

    test('a due recurring rule is posted once, with a dated id', () async {
      await addRule();
      expect(await post(), 1);
      final rows = await allRows();
      expect(rows.single.id, 'rent_2026-11-01');
      expect(rows.single.isRecurring, isTrue);

      final rule = await db.select(db.recurringRules).getSingle();
      expect(rule.nextDueDate, DateTime(2026, 12, 1));

      // Running again posts nothing.
      expect(await post(), 0);
      expect(await allRows(), hasLength(1));
    });

    test('two runs that both see the old due date still post once', () async {
      await addRule();
      await post();
      // As if the other run read the rule before this one moved it on.
      await rewindRule();
      expect(await post(), 0);
      expect(await allRows(), hasLength(1));
    });

    test('a posted occurrence the user deleted stays deleted', () async {
      await addRule();
      await post();
      await container
          .read(transactionRepositoryProvider)
          .deleteTransaction('rent_2026-11-01');
      await rewindRule();
      await post();
      final row = (await allRows()).single;
      expect(row.deletedAt, isNotNull);
    });

    test('EMIs due since the loan was added are posted once', () async {
      await addLoan(id: 'car');
      expect(await post(), 3); // 15 Sep, 15 Oct, 15 Nov
      final ids = (await allRows()).map((r) => r.id).toList()..sort();
      expect(ids, [
        'emi_car_2026-09-15',
        'emi_car_2026-10-15',
        'emi_car_2026-11-15',
      ]);
      final first = (await allRows()).firstWhere(
        (r) => r.id == 'emi_car_2026-09-15',
      );
      expect(first.category, 'EMI');
      expect(first.amount, 10550);
      expect(first.note, 'EMI 1 of 12');

      expect(await post(), 0);
    });

    test('EMIs from before the loan was added are not back-filled', () async {
      await addLoan(id: 'old', added: DateTime(2026, 11, 10));
      expect(await post(), 1); // only 15 Nov
    });

    test('card EMIs are left to the card statement', () async {
      await addLoan(id: 'phone', cardEmi: true);
      expect(await post(), 0);
    });

    test('the background job posts too, and never twice', () async {
      await addRule();
      await addLoan(id: 'car');
      final runner = BackgroundRunner(defaultBackgroundTasks);
      final guest = authProvider.overrideWith(
        (ref) => AuthNotifier.test(testGuest),
      );
      final quiet = notificationServiceProvider.overrideWithValue(
        FakeNotificationService(),
      );
      final first = await runner.runOnce(
        db: db,
        clock: () => now,
        overrides: [guest, quiet],
      );
      expect(first.allOk, isTrue, reason: '${first.results}');
      expect(await allRows(), hasLength(4));
      await runner.runOnce(db: db, clock: () => now, overrides: [guest, quiet]);
      expect(await allRows(), hasLength(4));
    });
  });
}
