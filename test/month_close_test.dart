import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/database/database_provider.dart';
import 'package:finflow/src/features/auth/data/auth_repository.dart';
import 'package:finflow/src/features/budget/data/budget_repository.dart';
import 'package:finflow/src/features/insights/application/month_close.dart';
import 'package:finflow/src/features/insights/data/daily_budget_repository.dart';
import 'package:finflow/src/features/insights/data/health_score_repository.dart';
import 'package:finflow/src/features/insights/data/monthly_plan_repository.dart';
import 'package:finflow/src/features/transactions/data/transaction_repository.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:finflow/src/services/notification_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_notification_service.dart';
import 'repository_test_helpers.dart';

void main() {
  group('monthsToClose', () {
    final now = DateTime(2026, 11, 3);

    test('first run closes only last month', () {
      expect(monthsToClose(lastClosed: null, now: now), ['2026-10']);
    });

    test('nothing due once last month is closed', () {
      expect(monthsToClose(lastClosed: '2026-10', now: now), isEmpty);
    });

    test('a gap closes every missed month, across the year end', () {
      expect(monthsToClose(lastClosed: '2026-11', now: DateTime(2027, 2, 1)), [
        '2026-12',
        '2027-01',
      ]);
    });

    test('a long gap closes at most 12 months', () {
      final due = monthsToClose(lastClosed: '2023-01', now: now);
      expect(due, hasLength(maxMonthsToClose));
      expect(due.last, '2026-10');
    });
  });

  group('monthClosedText', () {
    test('score with change and the new plan', () {
      final t = monthClosedText(
        const MonthCloseResult(
          closed: ['2026-10'],
          lastScore: 72,
          scoreChange: 4,
          newPlanFlexible: 18000,
        ),
      )!;
      expect(t.title, 'October closed');
      expect(
        t.body,
        'Your Financial Health Score was 72 (up 4). '
        'This month\'s plan: ₹18,000 for everyday spending.',
      );
    });

    test('nothing closed: no notification', () {
      expect(monthClosedText(const MonthCloseResult(closed: [])), isNull);
    });
  });

  group('MonthClose.runIfDue', () {
    late AppDatabase db;
    late ProviderContainer container;
    late FakeNotificationService notifications;
    late DateTime now;
    var txCount = 0;

    Future<void> tx(double amount, BudgetBucket bucket, DateTime date) {
      return container
          .read(transactionRepositoryProvider)
          .addTransaction(
            TransactionModel(
              id: 't${txCount++}',
              amount: amount,
              category: bucket == BudgetBucket.income ? 'Salary' : 'Groceries',
              bucket: bucket,
              accountId: 'acc',
              date: date,
              payee: 'x',
            ),
          );
    }

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = makeTestDatabase();
      notifications = FakeNotificationService();
      now = DateTime(2026, 11, 3, 9);
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          authProvider.overrideWith((ref) => AuthNotifier.test(testGuest)),
          clockProvider.overrideWithValue(() => now),
          notificationServiceProvider.overrideWithValue(notifications),
        ],
      );
      await insertTestAccount(db, id: 'acc', balance: 100000);
      await tx(60000, BudgetBucket.income, DateTime(2026, 10, 1));
      await tx(30000, BudgetBucket.needs, DateTime(2026, 10, 12));
      await container
          .read(budgetRepositoryProvider)
          .setMonthlyIncome('2026-11', 50000);
      // A ₹15,000 SIP: the plan keeps it in Savings, out of Wants.
      await db
          .into(db.recurringRules)
          .insert(
            RecurringRulesCompanion.insert(
              id: 'sip',
              amount: 15000,
              category: 'SIP',
              bucket: 'savings',
              accountId: 'acc',
              payee: 'Fund',
              frequency: 'monthly',
              nextDueDate: DateTime(2026, 11, 5),
            ),
          );
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    MonthClose close() => container.read(monthCloseProvider);

    test(
      'closes last month: final score, new plan, one notification',
      () async {
        final r = await close().runIfDue();
        expect(r.closed, ['2026-10']);
        expect(r.lastScore, isNotNull);

        final trend = await container
            .read(healthScoreRepositoryProvider)
            .trend('2026-10');
        expect(trend.single.period, '2026-10');

        final plan = await container
            .read(monthlyPlanRepositoryProvider)
            .savedPlan('2026-11');
        // 50,000: Needs 25,000, Savings 15,000 (the SIP), Wants 10,000.
        expect(plan!.flexible, 35000);
        expect(r.newPlanFlexible, 35000);

        expect(notifications.shown.single.title, 'October closed');
        expect(
          notifications.shown.single.channel,
          NotificationChannelKind.summaries,
        );
      },
    );

    test('runs once per month', () async {
      await close().runIfDue();
      final again = await close().runIfDue();
      expect(again.closed, isEmpty);
      expect(notifications.shown, hasLength(1));
    });

    test('after a gap, catches up every missed month', () async {
      await close().runIfDue();
      now = DateTime(2027, 1, 2, 9);
      final r = await close().runIfDue();
      expect(r.closed, ['2026-11', '2026-12']);
    });

    test('with no flexible envelopes the daily limit uses the plan', () async {
      await close().runIfDue();
      final b = await container
          .read(dailyBudgetRepositoryProvider)
          .budgetFor(DateTime(2026, 11, 3));
      // The plan's ₹35,000, not the 80%-of-income fallback (₹40,000).
      expect(b!.flexibleBudget, 35000);
    });
  });
}
