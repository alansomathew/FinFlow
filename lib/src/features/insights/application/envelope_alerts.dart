import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/notification_service.dart';
import '../../../services/notification_settings.dart';
import '../../../utils/month_key.dart';
import '../../budget/data/budget_repository.dart';
import '../data/daily_budget_repository.dart';
import '../domain/stability_engine.dart';
import 'daily_budget_controller.dart';

/// How full a budget envelope is.
enum EnvelopeLevel {
  nearlyUsed(80),
  usedUp(100);

  const EnvelopeLevel(this.percent);

  final int percent;

  /// The highest level [b] has reached this month, or null below 80%.
  /// Envelopes without a limit never alert.
  static EnvelopeLevel? of(BudgetModel b) {
    if (b.limitAmount <= 0) return null;
    final used = b.spentAmount / b.limitAmount;
    if (used >= 1) return usedUp;
    if (used >= 0.8) return nearlyUsed;
    return null;
  }
}

/// The notification text for [b] reaching [level], with [daysLeft] days
/// of the month left including today.
({String title, String body}) envelopeAlertText(
  BudgetModel b,
  EnvelopeLevel level,
  int daysLeft,
) {
  final spent = formatInr(b.spentAmount);
  final limit = formatInr(b.limitAmount);
  switch (level) {
    case EnvelopeLevel.nearlyUsed:
      final left = formatInr(b.limitAmount - b.spentAmount);
      final days = daysLeft == 1 ? '1 day' : '$daysLeft days';
      return (
        title: '${b.category}: 80% of budget used',
        body:
            '$spent of $limit spent this month. $left left with $days '
            'to go.',
      );
    case EnvelopeLevel.usedUp:
      final over = b.spentAmount - b.limitAmount;
      final overText = over >= 1 ? ', ${formatInr(over)} over' : '';
      return (
        title: '${b.category} budget used up',
        body:
            '$spent of $limit spent this month$overText. Tap to move money '
            'from another budget.',
      );
  }
}

/// A stable notification id per category, so a 100% alert replaces the
/// same envelope's 80% one in the tray.
int envelopeNotificationId(String category) {
  var hash = 0;
  for (final unit in category.codeUnits) {
    hash = (hash * 31 + unit) & 0x3FF;
  }
  return 3000 + hash;
}

/// Sends the 80% and 100% budget envelope alerts, each at most once per
/// envelope per month.
class EnvelopeAlerts {
  EnvelopeAlerts(this._ref);

  final Ref _ref;

  static const _keyPrefix = 'envelope_alerted_';

  /// Checks this month's envelopes after a save. Quiet hours (10 PM–7 AM)
  /// hold alerts back until the next save outside them. Returns how many
  /// alerts were sent. Never throws.
  Future<int> checkAfterSave() async {
    try {
      final now = _ref.read(clockProvider)();
      final settings = await NotificationSettings.load();
      if (!settings.alertsOn) return 0;
      if (isQuietHour(now, hours: settings.quietHours)) return 0;

      final month = budgetMonthOf(now);
      final budgets = await _ref
          .read(budgetRepositoryProvider)
          // The real current month carries limits forward on the 1st.
          .getBudgets(
            monthYear: month == budgetMonthOf(DateTime.now()) ? null : month,
          );

      final prefs = await SharedPreferences.getInstance();
      final key = '$_keyPrefix$month';
      final sentBefore = (prefs.getStringList(key) ?? const []).toSet();
      final sentNow = <String>{};
      final daysLeft = StabilityEngine.daysInMonth(now) - budgetDayOf(now) + 1;
      final notifications = _ref.read(notificationServiceProvider);

      var count = 0;
      for (final b in budgets) {
        final level = EnvelopeLevel.of(b);
        if (level == null) continue;
        final mark = '${b.category}|${level.percent}';
        if (sentBefore.contains(mark)) continue;

        final text = envelopeAlertText(b, level, daysLeft);
        await notifications.show(
          id: envelopeNotificationId(b.category),
          channel: NotificationChannelKind.alerts,
          title: text.title,
          body: text.body,
          target: NotificationTarget.budget,
        );
        count++;
        sentNow.add(mark);
        // Jumping straight past 100% also counts as the 80% alert.
        if (level == EnvelopeLevel.usedUp) {
          sentNow.add('${b.category}|${EnvelopeLevel.nearlyUsed.percent}');
        }
      }

      if (sentNow.isNotEmpty) {
        await prefs.setStringList(key, {...sentBefore, ...sentNow}.toList());
      }
      // Forget earlier months.
      for (final old in prefs.getKeys().where(
        (k) => k.startsWith(_keyPrefix) && k != key,
      )) {
        await prefs.remove(old);
      }
      return count;
    } catch (e) {
      debugPrint('Envelope alert check failed: $e');
      return 0;
    }
  }
}

final envelopeAlertsProvider = Provider<EnvelopeAlerts>(
  (ref) => EnvelopeAlerts(ref),
);
