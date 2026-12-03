import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/notification_service.dart';
import '../data/daily_budget_repository.dart';
import '../domain/stability_engine.dart';
import 'daily_budget_controller.dart';

const morningReminderId = 2001;
const eveningReminderId = 2002;

const _morningHour = 8;
const _eveningHour = 21;

/// One notification to schedule.
typedef PlannedReminder = ({
  int id,
  NotificationChannelKind channel,
  DateTime at,
  String title,
  String body,
});

/// The next 8 AM and 9 PM notifications, worked out from today's budget
/// [b] at [now]. Pure, so it can be tested without a phone.
///
/// - 8 AM today (if not yet past): today's limit. Otherwise 8 AM tomorrow
///   with tomorrow's limit as things stand now; left out on the month's
///   last day, since next month's budget isn't known yet.
/// - 9 PM today (if not yet past): today's spending against the limit and
///   tomorrow's budget. A 9 PM for tomorrow is planned on tomorrow's first
///   open or save, when its numbers are known.
///
/// Every save and every app open plans again, so the figures stay current.
List<PlannedReminder> planDailyReminders({
  required DateTime now,
  required DailyBudget? b,
  bool morning = true,
  bool evening = true,
}) {
  if (b == null) return const [];
  final today = DateTime(now.year, now.month, now.day);
  final plans = <PlannedReminder>[];

  if (morning) {
    final todayMorning = today.add(const Duration(hours: _morningHour));
    if (now.isBefore(todayMorning)) {
      plans.add(_morning(todayMorning, b.todayLimit));
    } else {
      final next = b.nextDaysLimit;
      if (next != null) {
        plans.add(
          _morning(
            DateTime(today.year, today.month, today.day + 1, _morningHour),
            next,
          ),
        );
      }
    }
  }

  if (evening) {
    final todayEvening = today.add(const Duration(hours: _eveningHour));
    if (now.isBefore(todayEvening)) {
      final next = b.nextDaysLimit;
      final over = b.isOverToday ? ' (${formatInr(b.overToday)} over)' : '';
      final tomorrow = next == null
          ? ' That\'s the month done.'
          : ' Tomorrow\'s budget: ${formatInr(next)}.';
      plans.add((
        id: eveningReminderId,
        channel: NotificationChannelKind.summaries,
        at: todayEvening,
        title: 'Today\'s spending',
        body:
            'Today: ${formatInr(b.spentToday)} of '
            '${formatInr(b.todayLimit)}$over.$tomorrow',
      ));
    }
  }

  return plans;
}

PlannedReminder _morning(DateTime at, double limit) {
  return (
    id: morningReminderId,
    channel: NotificationChannelKind.daily,
    at: at,
    title: 'Today\'s budget: ${formatInr(limit)}',
    body: limit > 0
        ? 'Your limit for everyday spending today.'
        : 'This month\'s flexible budget is used up. Only fixed bills '
              'until the 1st.',
  );
}

/// The two on/off switches, stored on the phone. Both on by default.
class ReminderSettings {
  const ReminderSettings({required this.morning, required this.evening});

  final bool morning;
  final bool evening;

  static const morningKey = 'reminder_morning_on';
  static const eveningKey = 'reminder_evening_on';

  static Future<ReminderSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return ReminderSettings(
      morning: prefs.getBool(morningKey) ?? true,
      evening: prefs.getBool(eveningKey) ?? true,
    );
  }
}

/// For the switches in the profile menu.
final reminderSettingsProvider = FutureProvider<ReminderSettings>(
  (ref) => ReminderSettings.load(),
);

/// Turns a reminder on or off and re-plans right away.
Future<void> setReminderEnabled(
  WidgetRef ref, {
  bool? morning,
  bool? evening,
}) async {
  final prefs = await SharedPreferences.getInstance();
  if (morning != null) {
    await prefs.setBool(ReminderSettings.morningKey, morning);
  }
  if (evening != null) {
    await prefs.setBool(ReminderSettings.eveningKey, evening);
  }
  ref.invalidate(reminderSettingsProvider);
  await ref.read(dailyReminderSchedulerProvider).reschedule();
}

/// Replaces the scheduled 8 AM / 9 PM notifications with fresh ones.
class DailyReminderScheduler {
  DailyReminderScheduler(this._ref);

  final Ref _ref;

  /// Run on app open and resume, after each transaction save, and when a
  /// switch changes. Never throws.
  Future<void> reschedule() async {
    try {
      final notifications = _ref.read(notificationServiceProvider);
      final now = _ref.read(clockProvider)();
      final settings = await ReminderSettings.load();
      final budget = await _ref
          .read(dailyBudgetRepositoryProvider)
          .budgetFor(now);

      await notifications.cancel(morningReminderId);
      await notifications.cancel(eveningReminderId);
      for (final plan in planDailyReminders(
        now: now,
        b: budget,
        morning: settings.morning,
        evening: settings.evening,
      )) {
        await notifications.schedule(
          id: plan.id,
          channel: plan.channel,
          title: plan.title,
          body: plan.body,
          at: plan.at,
          target: NotificationTarget.dashboard,
        );
      }
    } catch (e) {
      debugPrint('Daily reminders not scheduled: $e');
    }
  }
}

final dailyReminderSchedulerProvider = Provider<DailyReminderScheduler>(
  (ref) => DailyReminderScheduler(ref),
);
