import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/database/database_provider.dart';
import 'package:finflow/src/features/auth/data/auth_repository.dart';
import 'package:finflow/src/features/budget/data/budget_repository.dart';
import 'package:finflow/src/features/insights/application/envelope_alerts.dart';
import 'package:finflow/src/features/insights/data/daily_budget_repository.dart';
import 'package:finflow/src/features/transactions/data/transaction_repository.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:finflow/src/services/notification_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_notification_service.dart';
import 'repository_test_helpers.dart';

BudgetModel _budget(double limit, double spent) => BudgetModel(
  category: 'Groceries',
  monthYear: '2026-11',
  limitAmount: limit,
  spentAmount: spent,
);

void main() {
  group('EnvelopeLevel', () {
    test('80% and 100% thresholds', () {
      expect(EnvelopeLevel.of(_budget(9000, 7199)), isNull);
      expect(EnvelopeLevel.of(_budget(9000, 7200)), EnvelopeLevel.nearlyUsed);
      expect(EnvelopeLevel.of(_budget(9000, 9000)), EnvelopeLevel.usedUp);
      expect(EnvelopeLevel.of(_budget(0, 50)), isNull);
    });

    test('alert text', () {
      final nearly = envelopeAlertText(
        _budget(9000, 7200),
        EnvelopeLevel.nearlyUsed,
        26,
      );
      expect(nearly.title, 'Groceries: 80% of budget used');
      expect(
        nearly.body,
        '₹7,200 of ₹9,000 spent this month. ₹1,800 left with 26 days to go.',
      );
      final used = envelopeAlertText(
        _budget(9000, 9300),
        EnvelopeLevel.usedUp,
        10,
      );
      expect(used.title, 'Groceries budget used up');
      expect(
        used.body,
        startsWith('₹9,300 of ₹9,000 spent this month, ₹300 over.'),
      );
    });

    test('notification ids are stable per category', () {
      expect(
        envelopeNotificationId('Groceries'),
        envelopeNotificationId('Groceries'),
      );
      expect(envelopeNotificationId('Groceries'), inInclusiveRange(3000, 4023));
    });
  });

  group('EnvelopeAlerts.checkAfterSave', () {
    late AppDatabase db;
    late ProviderContainer container;
    late FakeNotificationService notifications;
    late DateTime now;
    var txCount = 0;

    Future<void> spend(double amount, String category, BudgetBucket bucket) {
      return container
          .read(transactionRepositoryProvider)
          .addTransaction(
            TransactionModel(
              id: 'tx${txCount++}',
              amount: amount,
              category: category,
              bucket: bucket,
              accountId: 'acc',
              date: DateTime(2026, 11, 5, 9),
              payee: 'Shop',
            ),
          );
    }

    Future<int> check() =>
        container.read(envelopeAlertsProvider).checkAfterSave();

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = makeTestDatabase();
      notifications = FakeNotificationService();
      now = DateTime(2026, 11, 5, 18);
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          authProvider.overrideWith((ref) => AuthNotifier.test(testGuest)),
          clockProvider.overrideWithValue(() => now),
          notificationServiceProvider.overrideWithValue(notifications),
        ],
      );
      await insertTestAccount(db, id: 'acc', balance: 100000);
      final budgets = container.read(budgetRepositoryProvider);
      for (final (category, limit) in [
        ('Groceries', 9000.0),
        ('Dining Out', 1000.0),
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
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    test('80% then 100%, each once', () async {
      await spend(7300, 'Groceries', BudgetBucket.needs);
      expect(await check(), 1);
      expect(notifications.shown.single.title, contains('80%'));
      expect(notifications.shown.single.target, NotificationTarget.budget);
      expect(await check(), 0);

      await spend(2000, 'Groceries', BudgetBucket.needs);
      expect(await check(), 1);
      expect(notifications.shown.last.title, 'Groceries budget used up');
      expect(await check(), 0);
    });

    test('jumping past 100% sends one alert, not two', () async {
      await spend(1500, 'Dining Out', BudgetBucket.wants);
      expect(await check(), 1);
      expect(notifications.shown.single.title, 'Dining Out budget used up');
      expect(await check(), 0);
    });

    test('quiet hours hold the alert until the next save after 7 AM', () async {
      now = DateTime(2026, 11, 5, 23);
      await spend(7300, 'Groceries', BudgetBucket.needs);
      expect(await check(), 0);
      now = DateTime(2026, 11, 6, 9);
      expect(await check(), 1);
    });
  });
}
