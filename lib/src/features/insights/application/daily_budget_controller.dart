import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../services/notification_service.dart';
import '../../../services/notification_settings.dart';
import '../../budget/data/budget_repository.dart';
import '../../transactions/data/transaction_repository.dart';
import '../data/daily_budget_repository.dart';
import '../domain/stability_engine.dart';
import 'daily_reminders.dart';
import 'envelope_alerts.dart';

/// Notification id for today's overspend alert. One id, so a later alert
/// replaces an earlier one in the tray instead of stacking.
const overspendNotificationId = 1001;

/// Whether [time] is in the quiet hours (by default 10 PM to 7 AM; the
/// user can change them in Settings).
bool isQuietHour(DateTime time, {QuietHours hours = QuietHours.standard}) =>
    hours.contains(time);

final _inr = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

/// Whole rupees, rounded down (limits never promise more than is left).
String formatInr(double rupees) => _inr.format(rupees.floorToDouble());

/// The overspend alert for [b], or null when today is within its limit.
///
/// Three cases: the usual rebalance ("your limit for the next N days is
/// now ₹464"), the red zone (new limit under half the usual one: tap goes
/// to Budgets to move money between envelopes), and a spent-out month
/// (₹0 a day, with the overspend so far).
({String title, String body, NotificationTarget target})? overspendAlert(
  DailyBudget b,
) {
  if (!b.isOverToday) return null;

  final spent = formatInr(b.spentToday);
  final over = formatInr(b.overToday);
  final limit = formatInr(b.todayLimit);
  final opening = 'You spent $spent today, $over over your $limit limit.';

  final next = b.nextDaysLimit;
  if (next == null) {
    return (
      title: 'Over today\'s budget',
      body: '$opening It\'s the last day of the month.',
      target: NotificationTarget.dashboard,
    );
  }

  if (b.isExhausted) {
    final overMonth = b.spentBeforeToday + b.spentToday - b.flexibleBudget;
    final days = b.daysAfterToday == 1 ? '1 day' : '${b.daysAfterToday} days';
    final tail = overMonth >= 1
        ? ', and you are ${formatInr(overMonth)} over for the month'
        : '';
    return (
      title: 'This month\'s spending budget is used up',
      body:
          '$opening Nothing is left for the remaining $days '
          '(₹0 a day)$tail.',
      target: NotificationTarget.budget,
    );
  }

  final period = b.daysAfterToday == 1
      ? 'tomorrow'
      : 'the next ${b.daysAfterToday} days';
  final rebalance =
      '$opening Your daily limit for $period is now '
      '${formatInr(next)}.';

  if (b.isRedZone) {
    return (
      title: 'Over today\'s budget: limit now very low',
      body:
          '$rebalance That\'s under half your usual '
          '${formatInr(b.startingDailyLimit)} a day. Tap to move money from '
          'another Needs or Wants budget.',
      target: NotificationTarget.budget,
    );
  }

  return (
    title: 'Over today\'s budget',
    body: rebalance,
    target: NotificationTarget.dashboard,
  );
}

/// Sends the overspend alert after a transaction is saved on this phone.
class DailyBudgetController {
  DailyBudgetController(this._ref);

  final Ref _ref;

  /// Recomputes today's limit and, when today is now over it, sends one
  /// alert with the rebalanced limit. At most one per day, never in quiet
  /// hours (a quiet-hours overspend is not alerted later). Then re-plans
  /// the 8 AM / 9 PM notifications with the new figures. Returns whether
  /// an alert was sent. Never throws: a failed alert must not break the
  /// save that triggered it.
  Future<bool> checkAfterSave() async {
    final sent = await _alertIfOver();
    try {
      await _ref.read(envelopeAlertsProvider).checkAfterSave();
      await _ref.read(dailyReminderSchedulerProvider).reschedule();
    } catch (e) {
      // E.g. the app (or a test) shut down mid-check.
      debugPrint('Budget follow-up after save failed: $e');
    }
    return sent;
  }

  Future<bool> _alertIfOver() async {
    try {
      final repo = _ref.read(dailyBudgetRepositoryProvider);
      final now = _ref.read(clockProvider)();

      // Records today's row, which markAlerted updates.
      await repo.refreshLog();
      final budget = await repo.budgetFor(now);
      if (budget == null) return false;

      final alert = overspendAlert(budget);
      if (alert == null) return false;
      final settings = await NotificationSettings.load();
      if (!settings.alertsOn) return false;
      if (isQuietHour(now, hours: settings.quietHours)) return false;
      if ((await repo.dayFor(now))?.alertedAt != null) return false;

      await _ref
          .read(notificationServiceProvider)
          .show(
            id: overspendNotificationId,
            channel: NotificationChannelKind.alerts,
            title: alert.title,
            body: alert.body,
            target: alert.target,
          );
      await repo.markAlerted(now, now);
      return true;
    } catch (e) {
      debugPrint('Daily budget check failed: $e');
      return false;
    }
  }
}

final dailyBudgetControllerProvider = Provider<DailyBudgetController>(
  (ref) => DailyBudgetController(ref),
);

/// Today's budget plus the streak, for the dashboard chip.
class DailyBudgetStatus {
  const DailyBudgetStatus(this.budget, this.streak);

  final DailyBudget budget;

  /// Consecutive days within the limit, ending yesterday.
  final int streak;
}

/// Reloads whenever transactions or budgets change, including changes
/// synced from another device; also closes past days in the log. Null
/// when there is no flexible budget yet.
final dailyBudgetStatusProvider =
    FutureProvider.autoDispose<DailyBudgetStatus?>((ref) async {
      ref.watch(transactionListProvider);
      ref.watch(budgetListProvider);
      final repo = ref.read(dailyBudgetRepositoryProvider);
      await repo.refreshLog();
      final budget = await repo.budgetFor();
      if (budget == null) return null;
      return DailyBudgetStatus(budget, await repo.streak());
    });
