import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/notification_service.dart';
import '../../../utils/month_key.dart';
import '../../budget/data/budget_repository.dart';
import '../data/daily_budget_repository.dart';
import '../data/health_score_repository.dart';
import '../data/monthly_plan_repository.dart';
import 'daily_budget_controller.dart';

/// Notification id for the "month closed" summary.
const monthClosedNotificationId = 4001;

/// The most months closed in one go after a long gap.
const maxMonthsToClose = 12;

String _shift(String month, int by) {
  final p = month.split('-').map(int.parse).toList();
  return monthKeyOf(DateTime(p[0], p[1] + by));
}

/// The months to close at [now], oldest first: every month after
/// [lastClosed] up to last month. On a first run ([lastClosed] null) only
/// last month. After a long gap, at most [maxMonthsToClose].
List<String> monthsToClose({
  required String? lastClosed,
  required DateTime now,
}) {
  final previous = _shift(budgetMonthOf(now), -1);
  if (lastClosed == null) return [previous];
  final months = <String>[];
  var m = _shift(lastClosed, 1);
  while (m.compareTo(previous) <= 0) {
    months.add(m);
    m = _shift(m, 1);
  }
  return months.length > maxMonthsToClose
      ? months.sublist(months.length - maxMonthsToClose)
      : months;
}

/// What a close did, for the summary notification and tests.
class MonthCloseResult {
  const MonthCloseResult({
    required this.closed,
    this.lastScore,
    this.scoreChange,
    this.newPlanFlexible,
  });

  /// Months closed this time, oldest first. Empty when nothing was due.
  final List<String> closed;

  /// Final score of the latest closed month, if it could be scored.
  final int? lastScore;

  /// Change from the month before it, if both were scored.
  final int? scoreChange;

  /// Everyday-spending money in the new month's plan, if one was made.
  final double? newPlanFlexible;
}

/// Closes finished months on the phone (no server needed): stores each
/// month's final Health Score, carries budgets into the new month (with
/// rollover), and makes the new month's plan. Safe to run on every app
/// open: a month is closed once.
class MonthClose {
  MonthClose(this._ref);

  final Ref _ref;

  static const lastClosedKey = 'month_closed_through';

  Future<MonthCloseResult> runIfDue() async {
    try {
      final now = _ref.read(clockProvider)();
      final prefs = await SharedPreferences.getInstance();
      // The app and the background job each cache settings; re-read so
      // one doesn't close a month the other just closed.
      await prefs.reload();
      final due = monthsToClose(
        lastClosed: prefs.getString(lastClosedKey),
        now: now,
      );
      if (due.isEmpty) return const MonthCloseResult(closed: []);

      final scores = _ref.read(healthScoreRepositoryProvider);
      int? lastScore;
      for (final month in due) {
        lastScore = (await scores.saveScore(month)).score;
        // Mark each month as it's done, so an interruption resumes here.
        await prefs.setString(lastClosedKey, month);
      }

      int? change;
      if (lastScore != null) {
        final trend = await scores.trend(due.last);
        if (trend.length >= 2) {
          change = lastScore - trend[trend.length - 2].score;
        }
      }

      final thisMonth = budgetMonthOf(now);
      // Carries limits (and rollover money) into the new month when the
      // real current month is open; a no-op if already done.
      if (thisMonth == budgetMonthOf(DateTime.now())) {
        await _ref.read(budgetRepositoryProvider).getBudgets();
      }
      final plan = await _ref
          .read(monthlyPlanRepositoryProvider)
          .savePlan(thisMonth);

      final result = MonthCloseResult(
        closed: due,
        lastScore: lastScore,
        scoreChange: change,
        newPlanFlexible: plan?.flexible,
      );
      await _notify(result);
      return result;
    } catch (e) {
      debugPrint('Month close failed: $e');
      return const MonthCloseResult(closed: []);
    }
  }

  Future<void> _notify(MonthCloseResult r) async {
    final text = monthClosedText(r);
    if (text == null) return;
    await _ref
        .read(notificationServiceProvider)
        .show(
          id: monthClosedNotificationId,
          channel: NotificationChannelKind.summaries,
          title: text.title,
          body: text.body,
          target: NotificationTarget.dashboard,
        );
  }
}

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// "November closed: score 72 (up 4). This month's plan: ₹18,000 for
/// everyday spending." Null when nothing was closed or there's nothing
/// to say.
({String title, String body})? monthClosedText(MonthCloseResult r) {
  if (r.closed.isEmpty) return null;
  final month = _monthNames[int.parse(r.closed.last.split('-')[1]) - 1];
  final parts = <String>[];
  final score = r.lastScore;
  if (score != null) {
    final change = r.scoreChange;
    final trend = change == null || change == 0
        ? ''
        : change > 0
        ? ' (up $change)'
        : ' (down ${-change})';
    parts.add('Your Financial Health Score was $score$trend.');
  }
  final flexible = r.newPlanFlexible;
  if (flexible != null) {
    parts.add(
      'This month\'s plan: ${formatInr(flexible)} for everyday spending.',
    );
  }
  if (parts.isEmpty) return null;
  return (title: '$month closed', body: parts.join(' '));
}

final monthCloseProvider = Provider<MonthClose>((ref) => MonthClose(ref));
