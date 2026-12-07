import 'dart:math' as math;

/// One money movement for XIRR: negative when paid in, positive when
/// received (or the value today).
typedef CashFlow = ({DateTime date, double amount});

/// Instalment [k] (0 = the first) of a SIP that starts at [base] and goes
/// up by [stepUpPercent] every 12 instalments, rounded to the rupee.
double steppedInstalment(double base, double? stepUpPercent, int k) {
  final step = stepUpPercent ?? 0;
  if (step <= 0 || k < 12) return base;
  return (base * math.pow(1 + step / 100, k ~/ 12)).roundToDouble();
}

double _npv(double rate, List<CashFlow> flows) {
  final t0 = flows.first.date;
  var sum = 0.0;
  for (final f in flows) {
    final years = f.date.difference(t0).inDays / 365.0;
    sum += f.amount / math.pow(1 + rate, years);
  }
  return sum;
}

/// Annualised return of [flows] (like Excel's XIRR), e.g. 0.128 for 12.8%.
/// Null when it can't be worked out: fewer than two flows, or no money
/// both paid in and received.
double? xirr(List<CashFlow> flows) {
  if (flows.length < 2) return null;
  final sorted = [...flows]..sort((a, b) => a.date.compareTo(b.date));
  if (!sorted.any((f) => f.amount < 0) || !sorted.any((f) => f.amount > 0)) {
    return null;
  }
  if (sorted.last.date.difference(sorted.first.date).inDays < 1) return null;

  // Bisection: slower than Newton's method but never diverges.
  var lo = -0.9999;
  var hi = 10.0;
  var fLo = _npv(lo, sorted);
  final fHi = _npv(hi, sorted);
  if (fLo.isNaN || fHi.isNaN || fLo * fHi > 0) return null;
  for (var i = 0; i < 200; i++) {
    final mid = (lo + hi) / 2;
    final fMid = _npv(mid, sorted);
    if (fMid.abs() < 1e-7) return mid;
    if (fLo * fMid <= 0) {
      hi = mid;
    } else {
      lo = mid;
      fLo = fMid;
    }
  }
  return (lo + hi) / 2;
}

/// What a SIP has done: money put in, worth today, and its XIRR.
class SipSummary {
  const SipSummary({
    required this.invested,
    required this.value,
    required this.instalments,
    this.xirr,
  });

  final double invested;
  final double value;
  final int instalments;
  final double? xirr;

  double get gain => value - invested;
}

/// [paid] are the instalments FinFlow recorded (date, amount). Money put in
/// before tracking started ([invested] minus what was recorded) counts as
/// paid on [start], so the return covers the whole holding.
SipSummary sipSummary({
  required List<CashFlow> paid,
  required double invested,
  required double value,
  required DateTime start,
  required DateTime today,
}) {
  final recorded = paid.fold(0.0, (s, f) => s + f.amount);
  final earlier = invested - recorded;
  final flows = <CashFlow>[
    if (earlier > 1) (date: start, amount: -earlier),
    for (final f in paid) (date: f.date, amount: -f.amount),
    if (value > 0) (date: today, amount: value),
  ];
  return SipSummary(
    invested: math.max(invested, recorded),
    value: value,
    instalments: paid.length,
    xirr: xirr(flows),
  );
}
