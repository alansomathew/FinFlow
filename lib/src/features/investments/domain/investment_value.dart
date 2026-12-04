import 'dart:math' as math;

import 'investment_kinds.dart';

/// The figures an investment is valued from. Rupees; rate in % a year.
class InvestmentTerms {
  const InvestmentTerms({
    required this.kind,
    this.units = 0,
    this.buyPrice = 0,
    this.currentPrice = 0,
    this.principal = 0,
    this.monthlyAmount = 0,
    this.ratePercent = 0,
    this.start,
    this.tenureMonths = 0,
    this.chitValue = 0,
    this.prizedMonth,
    this.prizeAmount = 0,
    this.dividends = 0,
  });

  final InvestmentKind kind;

  // Market.
  final double units;
  final double buyPrice;
  final double currentPrice;

  // Deposits.
  final double principal;
  final double monthlyAmount;
  final double ratePercent;
  final DateTime? start;
  final int tenureMonths;

  // Chit funds.
  final double chitValue;

  /// Month (1-based) in which the user took the auction prize, if any.
  final int? prizedMonth;
  final double prizeAmount;

  /// Total dividends (discounts) received so far.
  final double dividends;
}

/// What an investment is worth on a day, and where it's heading.
class InvestmentValue {
  const InvestmentValue({
    required this.invested,
    required this.current,
    this.maturityValue,
    this.maturityDate,
    this.monthsDone = 0,
    this.monthsLeft = 0,
    this.payoutPerPeriod,
    this.chitStillOwed,
    this.chitNet,
  });

  /// Money put in so far (for chits: instalments less dividends).
  final double invested;

  /// Value today (market price, or principal plus interest earned).
  final double current;

  /// Value on the maturity date, for deposits.
  final double? maturityValue;
  final DateTime? maturityDate;

  final int monthsDone;
  final int monthsLeft;

  /// MIS / SCSS: interest paid out each month or quarter.
  final double? payoutPerPeriod;

  /// Chit: instalments still to pay.
  final double? chitStillOwed;

  /// Chit: expected gain (positive) or cost (negative) over the whole chit:
  /// prize received (or the chit value at the end, if not yet taken) less
  /// everything paid.
  final double? chitNet;

  double get gain => current - invested;
}

/// Same day [k] months after [start] (clamped to the month's last day).
DateTime monthsAfter(DateTime start, int k) {
  final lastDay = DateTime(start.year, start.month + k + 1, 0).day;
  return DateTime(start.year, start.month + k, math.min(start.day, lastDay));
}

/// Whole months from [start] up to [asOf] (0 before the first month-day).
int monthsElapsed(DateTime start, DateTime asOf) {
  final day = DateTime(asOf.year, asOf.month, asOf.day);
  if (day.isBefore(start)) return 0;
  var m = (day.year - start.year) * 12 + day.month - start.month;
  if (monthsAfter(start, m).isAfter(day)) m--;
  return math.max(0, m);
}

double _round(double v) => (v * 100).round() / 100;

/// Values [t] on [asOf].
InvestmentValue valueInvestment(InvestmentTerms t, DateTime asOf) {
  final kind = t.kind;
  final r = t.ratePercent / 100;
  final start = t.start;
  final tenure = t.tenureMonths;
  final elapsed = start == null ? 0 : monthsElapsed(start, asOf);
  final done = tenure > 0 ? math.min(elapsed, tenure) : elapsed;
  final left = tenure > 0 ? math.max(0, tenure - done) : 0;
  final maturity = start != null && tenure > 0
      ? monthsAfter(start, tenure)
      : null;

  // Compound growth over [months] at n compoundings a year.
  double grow(double amount, int months) {
    final n = kind.compoundsPerYear;
    return amount * math.pow(1 + r / n, n * months / 12).toDouble();
  }

  switch (kind.method) {
    case ValueMethod.market:
      return InvestmentValue(
        invested: _round(t.units * t.buyPrice),
        current: _round(t.units * t.currentPrice),
      );

    case ValueMethod.lumpSum:
      return InvestmentValue(
        invested: t.principal,
        current: _round(grow(t.principal, done)),
        maturityValue: _round(grow(t.principal, tenure)),
        maturityDate: maturity,
        monthsDone: done,
        monthsLeft: left,
      );

    case ValueMethod.payout:
      final periods = math.max(1, kind.payoutsPerYear);
      return InvestmentValue(
        invested: t.principal,
        current: t.principal,
        maturityValue: t.principal,
        maturityDate: maturity,
        monthsDone: done,
        monthsLeft: left,
        payoutPerPeriod: _round(t.principal * r / periods),
      );

    case ValueMethod.doubling:
      final term = tenure > 0 ? tenure : 115;
      double at(int months) =>
          t.principal * math.pow(2, months / term).toDouble();
      return InvestmentValue(
        invested: t.principal,
        current: _round(at(done)),
        maturityValue: _round(at(term)),
        maturityDate: maturity,
        monthsDone: done,
        monthsLeft: left,
      );

    case ValueMethod.recurring:
      final depositMonths = kind.depositMonths != null && tenure > 0
          ? math.min(kind.depositMonths!, tenure)
          : tenure;
      // Deposit k is made on month k (the first on the start date).
      final made = start == null || asOf.isBefore(start)
          ? 0
          : math.min(
              elapsed + 1,
              depositMonths > 0 ? depositMonths : elapsed + 1,
            );
      double valueAt(int monthsFromStart, int deposits) {
        var total = 0.0;
        for (var k = 0; k < deposits; k++) {
          total += grow(t.monthlyAmount, monthsFromStart - k);
        }
        return total;
      }

      return InvestmentValue(
        invested: _round(t.monthlyAmount * made),
        current: _round(valueAt(done, made)),
        maturityValue: tenure > 0
            ? _round(valueAt(tenure, depositMonths))
            : null,
        maturityDate: maturity,
        monthsDone: done,
        monthsLeft: left,
      );

    case ValueMethod.chit:
      final months = tenure;
      final paidInstalments = start == null || asOf.isBefore(start)
          ? 0
          : math.min(elapsed + 1, months);
      final paid = t.monthlyAmount * paidInstalments - t.dividends;
      final prized = t.prizedMonth != null;
      final stillOwed = t.monthlyAmount * (months - paidInstalments);
      final totalPaid = t.monthlyAmount * months - t.dividends;
      final received = prized ? t.prizeAmount : t.chitValue;
      return InvestmentValue(
        invested: _round(paid),
        // Before the prize, what's in is what's paid; after it, the prize
        // has been received.
        current: _round(prized ? t.prizeAmount : paid),
        maturityValue: _round(received),
        maturityDate: maturity,
        monthsDone: paidInstalments,
        monthsLeft: math.max(0, months - paidInstalments),
        chitStillOwed: _round(math.max(0, stillOwed)),
        chitNet: _round(received - totalPaid),
      );
  }
}
