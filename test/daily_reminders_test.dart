import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/database/database_provider.dart';
import 'package:finflow/src/features/auth/data/auth_repository.dart';
import 'package:finflow/src/features/budget/data/budget_repository.dart';
import 'package:finflow/src/features/insights/application/daily_reminders.dart';
import 'package:finflow/src/features/insights/data/daily_budget_repository.dart';
import 'package:finflow/src/features/insights/domain/stability_engine.dart';
import 'package:finflow/src/services/notification_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_notification_service.dart';
import 'repository_test_helpers.dart';

/// The architecture doc's day 5: ₹500 limit, ₹1,400 spent, ₹464 next.
final _day5 = StabilityEngine.dailyBudget(
  flexibleBudget: 15000,
  spentBeforeToday: 2000,
  spentToday: 1400,
  today: DateTime(2026, 11, 5),
);

void main() {
  group('planDailyReminders', () {
    test('before 8 AM: today\'s morning budget and tonight\'s summary', () {
      final plans = planDailyReminders(now: DateTime(2026, 11, 5, 7), b: _day5);
      expect(plans, hasLength(2));

      final morning = plans.firstWhere((p) => p.id == morningReminderId);
      expect(morning.at, DateTime(2026, 11, 5, 8));
      expect(morning.title, 'Today\'s budget: ₹500');
      expect(morning.channel, NotificationChannelKind.daily);

      final evening = plans.firstWhere((p) => p.id == eveningReminderId);
      expect(evening.at, DateTime(2026, 11, 5, 21));
      expect(
        evening.body,
        'Today: ₹1,400 of ₹500 (₹900 over). Tomorrow\'s budget: ₹464.',
      );
      expect(evening.channel, NotificationChannelKind.summaries);
    });

    test('after 8 AM the morning one is tomorrow, with the new limit', () {
      final plans = planDailyReminders(
        now: DateTime(2026, 11, 5, 10),
        b: _day5,
      );
      final morning = plans.firstWhere((p) => p.id == morningReminderId);
      expect(morning.at, DateTime(2026, 11, 6, 8));
      expect(morning.title, 'Today\'s budget: ₹464');
    });

    test('after 9 PM only tomorrow morning is planned', () {
      final plans = planDailyReminders(
        now: DateTime(2026, 11, 5, 21, 30),
        b: _day5,
      );
      expect(plans.single.id, morningReminderId);
    });

    test('last day of the month: no next-month morning, month done', () {
      final b = StabilityEngine.dailyBudget(
        flexibleBudget: 3100,
        spentBeforeToday: 3000,
        spentToday: 40,
        today: DateTime(2026, 12, 31),
      );
      final plans = planDailyReminders(now: DateTime(2026, 12, 31, 10), b: b);
      expect(plans.single.id, eveningReminderId);
      expect(plans.single.body, 'Today: ₹40 of ₹100. That\'s the month done.');
    });

    test('a ₹0 day says the budget is used up', () {
      final b = StabilityEngine.dailyBudget(
        flexibleBudget: 15000,
        spentBeforeToday: 15000,
        spentToday: 0,
        today: DateTime(2026, 11, 20),
      );
      final plans = planDailyReminders(
        now: DateTime(2026, 11, 20, 6),
        b: b,
        evening: false,
      );
      expect(plans.single.title, 'Today\'s budget: ₹0');
      expect(plans.single.body, contains('used up'));
    });

    test('switched off or no budget: nothing', () {
      expect(
        planDailyReminders(
          now: DateTime(2026, 11, 5, 7),
          b: _day5,
          morning: false,
          evening: false,
        ),
        isEmpty,
      );
      expect(
        planDailyReminders(now: DateTime(2026, 11, 5, 7), b: null),
        isEmpty,
      );
    });
  });

  group('DailyReminderScheduler', () {
    late AppDatabase db;
    late ProviderContainer container;
    late FakeNotificationService notifications;

    setUp(() async {
      SharedPreferences.setMockInitialValues({
        ReminderSettings.eveningKey: false,
      });
      db = makeTestDatabase();
      notifications = FakeNotificationService();
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          authProvider.overrideWith((ref) => AuthNotifier.test(testGuest)),
          clockProvider.overrideWithValue(() => DateTime(2026, 11, 5, 7)),
          notificationServiceProvider.overrideWithValue(notifications),
        ],
      );
      await container
          .read(budgetRepositoryProvider)
          .saveBudget(
            BudgetModel(
              category: 'Groceries',
              monthYear: '2026-11',
              limitAmount: 15000,
              spentAmount: 0,
            ),
          );
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    test(
      'schedules only the switched-on reminders, replacing old ones',
      () async {
        notifications.scheduled[eveningReminderId] = (
          at: DateTime(2026, 11, 4, 21),
          title: 'stale',
          body: 'stale',
        );

        await container.read(dailyReminderSchedulerProvider).reschedule();

        expect(notifications.scheduled.keys, [morningReminderId]);
        expect(
          notifications.scheduled[morningReminderId]!.title,
          // ₹15,000 over the 26 days from the 5th, rounded down.
          'Today\'s budget: ₹576',
        );
      },
    );
  });
}
