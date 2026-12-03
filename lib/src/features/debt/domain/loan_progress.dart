import 'dart:math' as math;

import 'amortization_engine.dart';

/// The due date of instalment [k] (1-based) of a loan started on
/// [start]: k months later on the same day, or that month's last day.
DateTime emiDueDate(DateTime start, int k) {
  final lastDay = DateTime(start.year, start.month + k + 1, 0).day;
  return DateTime(start.year, start.month + k, math.min(start.day, lastDay));
}

/// How far a loan has got on a given day.
class LoanProgress {
  const LoanProgress({
    required this.paid,
    required this.tenure,
    required this.outstanding,
    required this.principalPaid,
    required this.interestPaid,
    required this.nextDue,
    required this.lastDue,
  });

  /// EMIs whose due date has passed (on or before the day).
  final int paid;
  final int tenure;

  /// EMIs still to pay.
  int get remaining => math.max(0, tenure - paid);

  /// Principal still owed.
  final double outstanding;
  final double principalPaid;
  final double interestPaid;

  /// The next EMI's date, or null once all are paid.
  final DateTime? nextDue;

  /// The final EMI's date.
  final DateTime lastDue;

  bool get isClosed => remaining == 0;
}

/// [LoanProgress] of a loan on [asOf]: EMIs due so far, what's left to
/// pay and the principal still owed after them, from the same
/// reducing-balance schedule the rest of the app uses.
LoanProgress loanProgress({
  required double principal,
  required double annualRate,
  required int tenureMonths,
  required double emiAmount,
  required DateTime start,
  required DateTime asOf,
}) {
  final day = DateTime(asOf.year, asOf.month, asOf.day);
  var paid = 0;
  while (paid < tenureMonths && !emiDueDate(start, paid + 1).isAfter(day)) {
    paid++;
  }

  final schedule = AmortizationEngine.generateSchedule(
    principal: principal,
    annualRate: annualRate,
    tenureMonths: tenureMonths,
    emiAmount: emiAmount,
  );
  final done = schedule.take(paid).toList();
  final outstanding = paid == 0
      ? principal
      : paid >= schedule.length
      ? 0.0
      : schedule[paid - 1].closingBalance;

  return LoanProgress(
    paid: paid,
    tenure: tenureMonths,
    outstanding: outstanding,
    principalPaid: done.fold(0.0, (s, r) => s + r.principalComponent),
    interestPaid: done.fold(0.0, (s, r) => s + r.interestComponent),
    nextDue: paid < tenureMonths ? emiDueDate(start, paid + 1) : null,
    lastDue: emiDueDate(start, tenureMonths),
  );
}

/// The start date that makes exactly [paid] EMIs due by [today], keeping
/// [day] as the EMI day of the month. Lets the user say "I've paid 6
/// EMIs" instead of hunting for the loan's start date.
DateTime startDateForPaid({
  required int paid,
  required int day,
  required DateTime today,
}) {
  final t = DateTime(today.year, today.month, today.day);
  // Is this month's EMI day already here?
  final thisMonthsDue = emiDueDate(DateTime(t.year, t.month - 1, day), 1);
  final latestPaidMonth = thisMonthsDue.isAfter(t) ? t.month - 1 : t.month;
  final startMonth = latestPaidMonth - paid;
  final lastDay = DateTime(t.year, startMonth + 1, 0).day;
  return DateTime(t.year, startMonth, math.min(day, lastDay));
}
