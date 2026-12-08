import 'dart:math' as math;

import '../../../utils/month_key.dart';
import '../../transactions/domain/transaction.dart';

/// One budget envelope as the daily limit sees it: a category and its
/// monthly limit in rupees.
typedef Envelope = ({String category, double limit});

/// Today's spending limit and what today's spending does to the days after.
///
/// Built by [StabilityEngine.dailyBudget]. All amounts are rupees, worked
/// out in whole paise and rounded down, so the limits never promise more
/// than is left. Underspending raises later limits automatically: unspent
/// money stays in the remaining budget.
class DailyBudget {
  const DailyBudget._({
    required this.flexibleBudget,
    required this.spentBeforeToday,
    required this.spentToday,
    required this.daysInMonth,
    required this.dayOfMonth,
  });

  /// This month's money for flexible spending.
  final double flexibleBudget;

  /// Flexible spending from the 1st up to yesterday.
  final double spentBeforeToday;

  /// Flexible spending so far today.
  final double spentToday;

  final int daysInMonth;
  final int dayOfMonth;

  int get daysLeftIncludingToday => daysInMonth - dayOfMonth + 1;
  int get daysAfterToday => daysInMonth - dayOfMonth;

  /// The even daily share on the 1st: the yardstick for the red zone.
  double get startingDailyLimit =>
      _rupees(_paise(flexibleBudget) ~/ daysInMonth);

  /// What can be spent today, set at the start of the day:
  /// (budget − spent before today) ÷ days left including today. Never
  /// negative.
  double get todayLimit {
    final left = math.max(0, _paise(flexibleBudget) - _paise(spentBeforeToday));
    return _rupees(left ~/ daysLeftIncludingToday);
  }

  /// How much of today's limit is still unspent (0 once over).
  double get leftToday =>
      _rupees(math.max(0, _paise(todayLimit) - _paise(spentToday)));

  bool get isOverToday => _paise(spentToday) > _paise(todayLimit);

  /// How far today's spending is past today's limit (0 when within).
  double get overToday =>
      _rupees(math.max(0, _paise(spentToday) - _paise(todayLimit)));

  /// Share of today's limit used, for the amber chip at 80%. A ₹0 limit
  /// counts as fully used.
  double get usedFractionToday {
    final limit = _paise(todayLimit);
    if (limit == 0) return 1;
    return _paise(spentToday) / limit;
  }

  /// Budget still unspent after today's spending. Never negative.
  double get remainingAfterToday => _rupees(
    math.max(
      0,
      _paise(flexibleBudget) - _paise(spentBeforeToday) - _paise(spentToday),
    ),
  );

  /// The limit for each day after today if spending today stopped now:
  /// the rebalanced limit an overspend alert shows, and tomorrow's budget
  /// in the evening summary. Null on the month's last day.
  double? get nextDaysLimit {
    if (daysAfterToday == 0) return null;
    return _rupees(_paise(remainingAfterToday) ~/ daysAfterToday);
  }

  /// Nothing left for the rest of the month.
  bool get isExhausted => _paise(remainingAfterToday) == 0;

  /// The rebalanced limit has fallen below half the starting daily limit:
  /// time to suggest moving money from another envelope.
  bool get isRedZone {
    final next = nextDaysLimit;
    if (next == null) return false;
    return _paise(next) * 2 < _paise(startingDailyLimit);
  }
}

int _paise(double rupees) => (rupees * 100).round();
double _rupees(int paise) => paise / 100;

/// The money maths behind the daily limit. Pure Dart: no database, no
/// clock; callers pass in totals and today's date.
class StabilityEngine {
  const StabilityEngine._();

  /// Share of income for Needs + Wants under 50/30/20.
  static const needsAndWantsShare = 0.8;

  /// The daily budget for [today] (only its date is used).
  static DailyBudget dailyBudget({
    required double flexibleBudget,
    required double spentBeforeToday,
    required double spentToday,
    required DateTime today,
  }) {
    return DailyBudget._(
      flexibleBudget: math.max(0.0, flexibleBudget),
      spentBeforeToday: spentBeforeToday,
      spentToday: spentToday,
      daysInMonth: daysInMonth(today),
      dayOfMonth: budgetDayOf(today),
    );
  }

  /// Days in the budget month [date] is in (a calendar month unless the
  /// budget starts on another day; see Settings).
  static int daysInMonth(DateTime date) => budgetMonthLength(date);

  /// Whether [tx] counts towards the daily limit: a Needs or Wants
  /// transaction whose category isn't a fixed commitment. Income, savings
  /// and transfers never count. Unknown categories count: better to
  /// over-include a one-off than to let spending slip past unseen.
  static bool isFlexible(TransactionModel tx) {
    if (tx.bucket != BudgetBucket.needs && tx.bucket != BudgetBucket.wants) {
      return false;
    }
    return !TransactionCategory.getByName(tx.category).isFixed;
  }

  /// This month's flexible budget.
  ///
  /// With envelopes: the sum of the flexible envelopes' limits (Wants and
  /// variable Needs). Fixed and savings envelopes are already set aside.
  ///
  /// With no flexible envelope but a monthly income: Needs + Wants share
  /// of income (80%) minus fixed commitments, taken as the larger of the
  /// fixed envelopes' limits and the fixed spending so far this month.
  ///
  /// Null when there is neither: the app asks the user to set a budget.
  static double? flexibleBudget({
    required List<Envelope> envelopes,
    double? monthlyIncome,
    double fixedSpentThisMonth = 0,
  }) {
    var flexible = 0;
    var fixed = 0;
    for (final e in envelopes) {
      final category = TransactionCategory.getByName(e.category);
      if (category.isFlexibleSpending) {
        flexible += _paise(e.limit);
      } else if (category.isFixed) {
        fixed += _paise(e.limit);
      }
    }
    if (flexible > 0) return _rupees(flexible);

    final income = monthlyIncome;
    if (income == null || income <= 0) return null;
    final commitments = math.max(fixed, _paise(fixedSpentThisMonth));
    final fromIncome = (_paise(income) * needsAndWantsShare).floor();
    return _rupees(math.max(0, fromIncome - commitments));
  }
}
