import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/database/database_provider.dart';
import 'package:finflow/src/features/auth/data/auth_repository.dart';
import 'package:finflow/src/features/budget/data/budget_repository.dart';
import 'package:finflow/src/features/insights/application/daily_budget_controller.dart';
import 'package:finflow/src/features/insights/data/daily_budget_repository.dart';
import 'package:finflow/src/features/insights/domain/stability_engine.dart';
import 'package:finflow/src/features/transactions/data/transaction_repository.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:finflow/src/services/notification_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_notification_service.dart';
import 'repository_test_helpers.dart';

DailyBudget _day5({double spentToday = 1400, double before = 2000}) {
  return StabilityEngine.dailyBudget(
    flexibleBudget: 15000,
    spentBeforeToday: before,
    spentToday: spentToday,
    today: DateTime(2026, 11, 5),
  );
}

void main() {
  group('overspendAlert message', () {
    test('matches the worked example', () {
      final alert = overspendAlert(_day5())!;
      expect(
        alert.body,
        'You spent ₹1,400 today, ₹900 over your ₹500 limit. '
        'Your daily limit for the next 25 days is now ₹464.',
      );
      expect(alert.target, NotificationTarget.dashboard);
    });

    test('no alert while within the limit', () {
      expect(overspendAlert(_day5(spentToday: 500)), isNull);
    });

    test('red zone points to Budgets to move money', () {
      // 15,000 − 9,000 − 2,000 = 4,000 over 25 days = ₹160 (< ₹250).
      final alert = overspendAlert(_day5(before: 9000, spentToday: 2000))!;
      expect(alert.body, contains('now ₹160'));
      expect(alert.body, contains('under half your usual ₹500'));
      expect(alert.target, NotificationTarget.budget);
    });

    test('a spent-out month says ₹0 a day and the overspend', () {
      final alert = overspendAlert(_day5(before: 14000, spentToday: 1500))!;
      expect(alert.title, contains('used up'));
      expect(alert.body, contains('remaining 25 days (₹0 a day)'));
      expect(alert.body, contains('₹500 over for the month'));
    });

    test('the last day of the month has no new limit', () {
      final b = StabilityEngine.dailyBudget(
        flexibleBudget: 3100,
        spentBeforeToday: 3000,
        spentToday: 300,
        today: DateTime(2026, 12, 31),
      );
      expect(overspendAlert(b)!.body, endsWith('last day of the month.'));
    });
  });

  test('quiet hours are 10 PM to 7 AM', () {
    expect(isQuietHour(DateTime(2026, 11, 5, 21, 59)), isFalse);
    expect(isQuietHour(DateTime(2026, 11, 5, 22)), isTrue);
    expect(isQuietHour(DateTime(2026, 11, 5, 6, 59)), isTrue);
    expect(isQuietHour(DateTime(2026, 11, 5, 7)), isFalse);
  });

  group('DailyBudgetController.checkAfterSave', () {
    late AppDatabase db;
    late ProviderContainer container;
    late FakeNotificationService notifications;
    late DateTime now;
    var txCount = 0;

    Future<void> spend(double amount, DateTime date) {
      return container
          .read(transactionRepositoryProvider)
          .addTransaction(
            TransactionModel(
              id: 'tx${txCount++}',
              amount: amount,
              category: 'Groceries',
              bucket: BudgetBucket.needs,
              accountId: 'acc',
              date: date,
              payee: 'Shop',
            ),
          );
    }

    setUp(() async {
      // The envelope alerts and 8 AM / 9 PM planning that run after the
      // overspend check read settings from here.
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
        ('Dining Out', 6000.0),
        ('Rent', 20000.0),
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
      // Days 1-4: ₹500 a day, exactly on budget.
      for (var day = 1; day <= 4; day++) {
        await spend(500, DateTime(2026, 11, day, 12));
      }
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    DailyBudgetController controller() =>
        container.read(dailyBudgetControllerProvider);

    test('within the limit: no alert', () async {
      await spend(300, DateTime(2026, 11, 5, 10));
      expect(await controller().checkAfterSave(), isFalse);
      expect(notifications.shown, isEmpty);
    });

    test('going over sends one alert with the new limit', () async {
      await spend(1400, DateTime(2026, 11, 5, 10));
      expect(await controller().checkAfterSave(), isTrue);
      final n = notifications.shown.single;
      expect(n.id, overspendNotificationId);
      expect(n.channel, NotificationChannelKind.alerts);
      expect(n.body, contains('now ₹464'));
    });

    test('only one alert per day', () async {
      await spend(1400, DateTime(2026, 11, 5, 10));
      await controller().checkAfterSave();
      await spend(100, DateTime(2026, 11, 5, 11));
      expect(await controller().checkAfterSave(), isFalse);
      expect(notifications.shown, hasLength(1));
    });

    test('no alert in quiet hours', () async {
      now = DateTime(2026, 11, 5, 22, 30);
      await spend(1400, DateTime(2026, 11, 5, 22, 15));
      expect(await controller().checkAfterSave(), isFalse);
      expect(notifications.shown, isEmpty);
    });

    test('a new day can alert again', () async {
      await spend(1400, DateTime(2026, 11, 5, 10));
      await controller().checkAfterSave();
      now = DateTime(2026, 11, 6, 12);
      await spend(2000, DateTime(2026, 11, 6, 11));
      expect(await controller().checkAfterSave(), isTrue);
      expect(notifications.shown, hasLength(2));
    });
  });
}
