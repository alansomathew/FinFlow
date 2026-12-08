import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/app_database.dart';
import '../../../database/database_provider.dart';
import '../../../utils/month_key.dart';
import '../../budget/data/budget_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../domain/stability_engine.dart';
import 'monthly_plan_repository.dart';

/// The current time. Overridden in tests to move the clock.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// 'YYYY-MM-DD' for the local calendar day of [date].
String dayKeyOf(DateTime date) =>
    '${monthKeyOf(date)}-${date.day.toString().padLeft(2, '0')}';

DateTime _parseDay(String key) {
  final p = key.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

DateTime _startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime _nextDay(DateTime d) => DateTime(d.year, d.month, d.day + 1);

/// Status of a day in the daily budget log.
abstract final class DayStatus {
  static const open = 'open';
  static const within = 'within';
  static const over = 'over';
}

/// Works out the daily spending limit from the phone database and keeps
/// the day-by-day log behind the streak.
class DailyBudgetRepository {
  DailyBudgetRepository(this._ref);

  final Ref _ref;

  /// How far back missed days are closed (the app wasn't opened for a
  /// while). Older gaps simply break the streak.
  static const maxBackfillDays = 31;

  AppDatabase get _db => _ref.read(appDatabaseProvider);
  DateTime _now() => _ref.read(clockProvider)();

  static final _fixedCategories = [
    for (final c in TransactionCategory.presets)
      if (c.isFixed) c.name,
  ];
  static final _dailyBuckets = [
    BudgetBucket.needs.name,
    BudgetBucket.wants.name,
  ];

  /// The daily budget for [day] (default today), or null when the month
  /// has no flexible budget (no Wants / variable Needs limits and no
  /// monthly income).
  Future<DailyBudget?> budgetFor([DateTime? day]) async {
    final d = day ?? _now();
    final monthStart = budgetMonthRange(budgetMonthOf(d)).start;
    final dayStart = _startOfDay(d);

    final flexible = await _flexibleBudget(monthStart);
    if (flexible == null) return null;
    return StabilityEngine.dailyBudget(
      flexibleBudget: flexible,
      spentBeforeToday: await _spent(monthStart, dayStart, fixed: false),
      spentToday: await _spent(dayStart, _nextDay(dayStart), fixed: false),
      today: d,
    );
  }

  Future<double?> _flexibleBudget(DateTime monthStart) async {
    final month = budgetMonthOf(monthStart);
    final budgets = _ref.read(budgetRepositoryProvider);
    // Asking for the real current month without a month key also carries
    // last month's limits forward on the 1st, as the budget screen does.
    final envelopes = await budgets.getBudgets(
      monthYear: month == budgetMonthOf(DateTime.now()) ? null : month,
    );

    // With an income (the salary planner's, or the typical one of the last
    // three months), everyday spending money comes from the salary: its
    // flexible Needs plus Wants, after fixed bills and savings. Category
    // budgets don't change it: budgeting just one category mustn't shrink
    // the daily limit to that category's amount.
    // Built live, so new EMIs or SIPs are taken into account at once.
    final plan = await _ref
        .read(monthlyPlanRepositoryProvider)
        .buildPlan(month);
    if (plan != null && plan.flexible > 0) return plan.flexible;

    return StabilityEngine.flexibleBudget(
      envelopes: [
        for (final b in envelopes) (category: b.category, limit: b.limitAmount),
      ],
      monthlyIncome: await budgets.getMonthlyIncome(month),
      fixedSpentThisMonth: await _spent(
        monthStart,
        budgetMonthRange(month).end,
        fixed: true,
      ),
    );
  }

  /// Needs + Wants spending in [from, to): the fixed-commitment
  /// categories only when [fixed], otherwise everything else.
  Future<double> _spent(
    DateTime from,
    DateTime to, {
    required bool fixed,
  }) async {
    final t = _db.transactions;
    final total = t.amount.sum();
    final row =
        await (_db.selectOnly(t)
              ..addColumns([total])
              ..where(
                t.deletedAt.isNull() &
                    t.date.isBiggerOrEqualValue(from) &
                    t.date.isSmallerThanValue(to) &
                    t.bucket.isIn(_dailyBuckets) &
                    (fixed
                        ? t.category.isIn(_fixedCategories)
                        : t.category.isNotIn(_fixedCategories)),
              ))
            .getSingle();
    return (row.read(total) ?? 0) / 100;
  }

  /// Closes every past day not yet closed (as within or over its limit)
  /// and records today as open with its limit and spending so far. Run on
  /// app open, on resume and after each transaction save.
  ///
  /// On a first run there is no history, so only today is recorded.
  Future<void> refreshLog() async {
    final today = _startOfDay(_now());
    final earliest = today.subtract(const Duration(days: maxBackfillDays));

    var day = await _firstDayToClose() ?? today;
    if (day.isBefore(earliest)) day = earliest;

    while (day.isBefore(today)) {
      final b = await budgetFor(day);
      if (b != null) {
        await _write(day, b, b.isOverToday ? DayStatus.over : DayStatus.within);
      }
      day = _nextDay(day);
    }

    final now = await budgetFor(today);
    if (now != null) await _write(today, now, DayStatus.open);
  }

  /// The day after the last closed one; or, with nothing closed yet, the
  /// earliest open day; null with an empty log.
  Future<DateTime?> _firstDayToClose() async {
    final log = _db.dailyBudgetLog;
    final lastClosed =
        await (_db.select(log)
              ..where((r) => r.status.isNotValue(DayStatus.open))
              ..orderBy([(r) => OrderingTerm.desc(r.date)])
              ..limit(1))
            .getSingleOrNull();
    if (lastClosed != null) return _nextDay(_parseDay(lastClosed.date));

    final firstOpen =
        await (_db.select(log)
              ..orderBy([(r) => OrderingTerm.asc(r.date)])
              ..limit(1))
            .getSingleOrNull();
    return firstOpen == null ? null : _parseDay(firstOpen.date);
  }

  /// Upserts a day, keeping its alertedAt.
  Future<void> _write(DateTime day, DailyBudget b, String status) {
    return _db
        .into(_db.dailyBudgetLog)
        .insertOnConflictUpdate(
          DailyBudgetLogCompanion(
            date: Value(dayKeyOf(day)),
            limitAmount: Value(b.todayLimit),
            spentAmount: Value(b.spentToday),
            status: Value(status),
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  /// Consecutive days, ending yesterday, that closed within their limit.
  /// A missing day (no budget, or app not opened and too old to backfill)
  /// breaks the streak. Today doesn't count until it closes.
  Future<int> streak() async {
    final today = _startOfDay(_now());
    final rows =
        await (_db.select(_db.dailyBudgetLog)
              ..where((r) => r.date.isSmallerThanValue(dayKeyOf(today)))
              ..orderBy([(r) => OrderingTerm.desc(r.date)]))
            .get();
    var expected = today.subtract(const Duration(days: 1));
    var count = 0;
    for (final row in rows) {
      if (row.date != dayKeyOf(expected) || row.status != DayStatus.within) {
        break;
      }
      count++;
      expected = DateTime(expected.year, expected.month, expected.day - 1);
    }
    return count;
  }

  /// The log row for [day], or null.
  Future<DailyBudgetDay?> dayFor(DateTime day) {
    return (_db.select(
      _db.dailyBudgetLog,
    )..where((r) => r.date.equals(dayKeyOf(day)))).getSingleOrNull();
  }

  /// Records that [day]'s overspend alert was sent (one per day).
  Future<void> markAlerted(DateTime day, DateTime at) {
    return (_db.update(_db.dailyBudgetLog)
          ..where((r) => r.date.equals(dayKeyOf(day))))
        .write(DailyBudgetLogCompanion(alertedAt: Value(at)));
  }
}

final dailyBudgetRepositoryProvider = Provider<DailyBudgetRepository>(
  (ref) => DailyBudgetRepository(ref),
);
