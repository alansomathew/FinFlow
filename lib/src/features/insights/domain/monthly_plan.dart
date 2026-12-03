import 'dart:math' as math;

/// Where a plan's income figure came from.
enum IncomeSource {
  /// Entered in the Salary-Based 50/30/20 Planner for that month.
  planner,

  /// Median of the income received in the previous three months.
  median,
}

/// One month's plan: income split into Needs, Wants and Savings, with
/// fixed commitments set aside first. All amounts in rupees.
class MonthlyPlan {
  const MonthlyPlan({
    required this.period,
    required this.income,
    required this.incomeSource,
    required this.fixed,
    required this.needs,
    required this.wants,
    required this.savings,
    required this.shortfall,
  });

  /// 'YYYY-MM'.
  final String period;
  final double income;
  final IncomeSource incomeSource;

  /// Fixed commitments (rent, EMIs, bills): part of [needs].
  final double fixed;

  /// Needs envelope pool, including [fixed].
  final double needs;
  final double wants;

  /// Savings target, never below the savings already committed (SIPs).
  final double savings;

  /// How far commitments exceed income (0 when they fit). The plan can't
  /// balance; the app should say so plainly.
  final double shortfall;

  /// Needs that can change day to day (groceries, transport...).
  double get flexibleNeeds => needs - fixed;

  /// Money for everyday spending: flexible Needs plus Wants. The daily
  /// limit works from this.
  double get flexible => flexibleNeeds + wants;

  bool get isOvercommitted => shortfall > 0;

  /// The plan differs from a plain 50/30/20 split.
  bool get isAdjusted =>
      _p(needs) != (_p(income) * 0.5).round() ||
      _p(wants) != (_p(income) * 0.3).round();
}

int _p(double rupees) => (rupees * 100).round();
double _r(int paise) => paise / 100;

/// Splits [income] 50/30/20 into Needs, Wants and Savings, then adjusts:
///
/// 1. Savings is at least [committedSavings] (SIPs, RDs already set up);
///    the extra comes out of Wants.
/// 2. Needs is at least [fixed] commitments; the extra comes out of Wants
///    first, then Savings (but not below [committedSavings]).
/// 3. Whatever still doesn't fit is the [MonthlyPlan.shortfall].
MonthlyPlan planMonth({
  required String period,
  required double income,
  IncomeSource incomeSource = IncomeSource.planner,
  double fixed = 0,
  double committedSavings = 0,
}) {
  final i = math.max(0, _p(income));
  final fixedP = math.max(0, _p(fixed));
  final committedP = math.max(0, _p(committedSavings));

  var needs = (i * 0.5).round();
  var savings = (i * 0.2).round();
  var wants = i - needs - savings;

  int take(int from, int amount) => math.min(from, amount);

  // 1. Committed savings first.
  if (committedP > savings) {
    var extra = committedP - savings;
    savings = committedP;
    final fromWants = take(wants, extra);
    wants -= fromWants;
    extra -= fromWants;
    final fromNeeds = take(math.max(0, needs - fixedP), extra);
    needs -= fromNeeds;
    extra -= fromNeeds;
    // Any rest is counted in the shortfall below.
  }

  // 2. Fixed commitments.
  if (fixedP > needs) {
    var extra = fixedP - needs;
    needs = fixedP;
    final fromWants = take(wants, extra);
    wants -= fromWants;
    extra -= fromWants;
    final fromSavings = take(math.max(0, savings - committedP), extra);
    savings -= fromSavings;
  }

  final shortfall = math.max(0, needs + wants + savings - i);

  return MonthlyPlan(
    period: period,
    income: _r(i),
    incomeSource: incomeSource,
    fixed: _r(fixedP),
    needs: _r(needs),
    wants: _r(wants),
    savings: _r(savings),
    shortfall: _r(shortfall),
  );
}

/// The median of the months that had any income, or null when none did.
double? medianIncome(List<double> monthlyIncomes) {
  final values = monthlyIncomes.where((v) => v > 0).toList()..sort();
  if (values.isEmpty) return null;
  final mid = values.length ~/ 2;
  if (values.length.isOdd) return values[mid];
  return _r(((_p(values[mid - 1]) + _p(values[mid])) / 2).round());
}

/// A recurring amount as a monthly figure.
double monthlyEquivalent(double amount, String frequency) {
  switch (frequency) {
    case 'daily':
      return _r((_p(amount) * 30).round());
    case 'weekly':
      return _r((_p(amount) * 52 / 12).round());
    default:
      return amount;
  }
}
