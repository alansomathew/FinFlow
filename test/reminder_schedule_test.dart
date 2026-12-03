import 'package:drift/drift.dart' show Value;
import 'package:finflow/src/background/tasks/bill_reminders.dart';
import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/database/database_provider.dart';
import 'package:finflow/src/features/auth/data/auth_repository.dart';
import 'package:finflow/src/features/insights/data/daily_budget_repository.dart';
import 'package:finflow/src/services/notification_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_notification_service.dart';
import 'repository_test_helpers.dart';

void main() {
  final now = DateTime(2026, 11, 5, 10);

  group('planBillReminders', () {
    test('card bill: 7, 3 and 1 days before, monthly on the due day', () {
      final plans = planBillReminders(
        now: now,
        cards: [(id: 'c', name: 'HDFC ••5631', dueDate: DateTime(2026, 6, 15))],
      );
      expect(plans.take(3).map((p) => p.at), [
        DateTime(2026, 11, 8, 9),
        DateTime(2026, 11, 12, 9),
        DateTime(2026, 11, 14, 9),
      ]);
      expect(plans[0].title, 'HDFC ••5631 bill due in 7 days');
      expect(plans[2].title, 'HDFC ••5631 bill due tomorrow');
      expect(plans[0].body, 'Pay by 15 Nov to avoid interest and late fees.');
      // December's come next; nothing past the 35-day horizon.
      expect(plans.map((p) => p.at.month).toSet(), {11, 12});
      expect(
        plans.every((p) => !p.at.isAfter(now.add(reminderHorizon))),
        isTrue,
      );
    });

    test('reminders already past today are skipped', () {
      final plans = planBillReminders(
        now: DateTime(2026, 11, 13, 10),
        cards: [(id: 'c', name: 'Card', dueDate: DateTime(2026, 11, 15))],
      );
      expect(plans.first.at, DateTime(2026, 11, 14, 9)); // only the 1-day one
    });

    test('EMI: 3 days before each due date', () {
      final plans = planBillReminders(
        now: now,
        loans: [
          (
            id: 'car',
            lender: 'HDFC',
            emi: 10550,
            start: DateTime(2026, 8, 15),
            tenure: 12,
          ),
        ],
      );
      expect(plans.first.at, DateTime(2026, 11, 12, 9));
      expect(plans.first.title, 'HDFC EMI of ₹10,550 on 15 Nov');
      // 15 Dec's reminder (12 Dec) is past the 35-day horizon; a later
      // run plans it.
      expect(plans, hasLength(1));
    });

    test('a finished loan has no reminders', () {
      final plans = planBillReminders(
        now: now,
        loans: [
          (
            id: 'old',
            lender: 'X',
            emi: 1,
            start: DateTime(2025, 1, 1),
            tenure: 6,
          ),
        ],
      );
      expect(plans, isEmpty);
    });

    test('SIP: on the day', () {
      final plans = planBillReminders(
        now: now,
        sips: [
          (
            id: 's',
            name: 'Index Fund',
            amount: 5000,
            nextDue: DateTime(2026, 11, 10),
            frequency: 'monthly',
          ),
        ],
      );
      expect(plans.map((p) => p.at), [
        DateTime(2026, 11, 10, 9),
        DateTime(2026, 12, 10, 9),
      ]);
      expect(plans.first.title, 'SIP day: ₹5,000 to Index Fund');
    });

    test('keys are stable, so re-planning gives the same ids', () {
      final a = planBillReminders(
        now: now,
        cards: [(id: 'c', name: 'Card', dueDate: DateTime(2026, 11, 15))],
      );
      final b = planBillReminders(
        now: now.add(const Duration(hours: 1)),
        cards: [(id: 'c', name: 'Card', dueDate: DateTime(2026, 11, 15))],
      );
      expect(
        a.map((p) => BillReminderScheduler.idFor(p.key)),
        b.map((p) => BillReminderScheduler.idFor(p.key)),
      );
      expect(
        a.map((p) => BillReminderScheduler.idFor(p.key)),
        everyElement(inInclusiveRange(5000, 8999)),
      );
    });
  });

  group('BillReminderScheduler', () {
    late AppDatabase db;
    late ProviderContainer container;
    late FakeNotificationService notifications;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = makeTestDatabase();
      notifications = FakeNotificationService();
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          authProvider.overrideWith((ref) => AuthNotifier.test(testGuest)),
          clockProvider.overrideWithValue(() => now),
          notificationServiceProvider.overrideWithValue(notifications),
        ],
      );
      await insertTestAccount(db, id: 'bank', balance: 100000);
      await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              id: 'card',
              name: 'HDFC',
              type: 'credit_card',
              balance: 0,
              colorHex: '#000000',
              cardDueDate: const Value('2026-11-15'),
              cardLast4: const Value('5631'),
            ),
          );
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    test('schedules from the phone data and replaces the last run', () async {
      final scheduler = container.read(billReminderSchedulerProvider);
      final count = await scheduler.reschedule();
      expect(count, notifications.scheduled.length);
      expect(
        notifications.scheduled.values.map((s) => s.title),
        contains('HDFC ••5631 bill due in 7 days'),
      );

      // The card goes: the next run cancels its reminders.
      await db.delete(db.accounts).go();
      await scheduler.reschedule();
      expect(notifications.scheduled, isEmpty);
    });
  });
}
