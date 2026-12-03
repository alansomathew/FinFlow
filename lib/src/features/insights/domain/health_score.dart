import 'dart:math' as math;

/// The five parts of the Financial Health Score, with their weights.
enum HealthComponent {
  savingsRate(0.25, 'Savings rate'),
  budgetAdherence(0.25, 'Budget adherence'),
  emergencyFund(0.20, 'Emergency fund'),
  debtLoad(0.20, 'Debt load'),
  investmentConsistency(0.10, 'Investing consistency');

  const HealthComponent(this.weight, this.label);

  final double weight;
  final String label;
}

/// The numbers behind one month's score. A null input means the data
/// isn't there; that part is left out and the others re-weighted.
class HealthInputs {
  const HealthInputs({
    this.income,
    this.expenses,
    this.envelopes,
    this.liquidSavings,
    this.avgMonthlyNeeds,
    this.emiTotal = 0,
    this.investedMonthsOfLastSix,
  });

  /// Income received in the month.
  final double? income;

  /// Needs + Wants spending in the month.
  final double? expenses;

  /// Budget envelopes for the month: (category, limit, spent).
  final List<({String category, double limit, double spent})>? envelopes;

  /// Bank, cash and wallet balances.
  final double? liquidSavings;

  /// Average Needs spending per month over the last three months.
  final double? avgMonthlyNeeds;

  /// EMIs of loans running in the month.
  final double emiTotal;

  /// Months, of the last six, with a savings/investment transaction.
  final int? investedMonthsOfLastSix;
}

/// One month's score: 0–100 overall plus each part's own 0–100.
class HealthScore {
  const HealthScore({
    required this.score,
    required this.components,
    required this.action,
    required this.hints,
  });

  /// Weighted, re-normalised over the parts that have data. Null when no
  /// part has data.
  final int? score;

  /// Each part's 0–100 score; missing parts are absent.
  final Map<HealthComponent, double> components;

  /// The single change that would lift the score most, or null.
  final String? action;

  /// What to add so missing parts can be scored.
  final List<String> hints;
}

/// 100 at [best], 0 at [worst], straight line between, clamped.
double _linear(double value, {required double worst, required double best}) {
  final t = (value - worst) / (best - worst);
  return _hundredths(t.clamp(0.0, 1.0) * 100);
}

/// Part scores are kept to two decimals, so 50 is exactly 50.
double _hundredths(num v) => (v * 100).round() / 100;

String _inr(double rupees) {
  final whole = rupees.ceil();
  final s = whole.abs().toString();
  // Indian grouping: last three digits, then pairs.
  if (s.length <= 3) return '₹$s';
  final head = s.substring(0, s.length - 3);
  final tail = s.substring(s.length - 3);
  final pairs = <String>[];
  for (var i = head.length; i > 0; i -= 2) {
    pairs.insert(0, head.substring(math.max(0, i - 2), i));
  }
  return '₹${pairs.join(',')},$tail';
}

/// Scores [inputs] with the weights and bounds in the architecture doc:
///
/// | Part | 100 at | 0 at |
/// |---|---|---|
/// | Savings rate (income − expenses) ÷ income | ≥ 20% | ≤ 0% |
/// | Budget adherence, envelopes within limit weighted by size | all | none |
/// | Emergency fund, liquid savings ÷ average monthly Needs | ≥ 6 months | 0 |
/// | Debt load, EMIs ÷ income | ≤ 20% | ≥ 50% |
/// | Investing consistency, months with an investment of last 6 | 6 | 0 |
HealthScore computeHealthScore(HealthInputs inputs) {
  final parts = <HealthComponent, double>{};
  final hints = <String>[];
  final gaps = <HealthComponent, String>{};

  final income = inputs.income;
  final expenses = inputs.expenses;

  // Savings rate.
  if (income != null && income > 0 && expenses != null) {
    final saved = income - expenses;
    final rate = saved / income;
    parts[HealthComponent.savingsRate] = _linear(rate, worst: 0, best: 0.2);
    final more = 0.2 * income - saved;
    if (more > 0) {
      gaps[HealthComponent.savingsRate] =
          'Spend ${_inr(more)} less this month to reach a 20% savings rate.';
    }
  } else {
    hints.add('Record your income to score your savings rate.');
  }

  // Budget adherence.
  final envelopes = inputs.envelopes;
  final totalLimit = envelopes?.fold(0.0, (s, e) => s + e.limit) ?? 0;
  if (envelopes != null && totalLimit > 0) {
    final within = envelopes
        .where((e) => e.spent <= e.limit)
        .fold(0.0, (s, e) => s + e.limit);
    parts[HealthComponent.budgetAdherence] = _hundredths(
      within / totalLimit * 100,
    );
    final over = envelopes.where((e) => e.spent > e.limit).toList()
      ..sort((a, b) => (b.spent - b.limit).compareTo(a.spent - a.limit));
    if (over.isNotEmpty) {
      final worst = over.first;
      gaps[HealthComponent.budgetAdherence] =
          '${worst.category} is ${_inr(worst.spent - worst.limit)} over '
          'budget. Move money from another envelope or spend less there.';
    }
  } else {
    hints.add('Set budgets to score how well you stick to them.');
  }

  // Emergency fund.
  final liquid = inputs.liquidSavings;
  final needs = inputs.avgMonthlyNeeds;
  if (liquid != null && needs != null && needs > 0) {
    final months = math.max(0.0, liquid) / needs;
    parts[HealthComponent.emergencyFund] = _linear(months, worst: 0, best: 6);
    final more = 6 * needs - math.max(0.0, liquid);
    if (more > 0) {
      gaps[HealthComponent.emergencyFund] =
          'Build your emergency fund: ${_inr(more)} more covers six months '
          'of Needs.';
    }
  } else {
    hints.add('Add your savings account to score your emergency fund.');
  }

  // Debt load.
  if (income != null && income > 0) {
    final ratio = inputs.emiTotal / income;
    parts[HealthComponent.debtLoad] = _linear(ratio, worst: 0.5, best: 0.2);
    if (ratio > 0.2) {
      gaps[HealthComponent.debtLoad] =
          'EMIs take ${(ratio * 100).round()}% of income. Prepaying the '
          'costliest loan brings this down.';
    }
  }

  // Investing consistency.
  final invested = inputs.investedMonthsOfLastSix;
  if (invested != null) {
    parts[HealthComponent.investmentConsistency] = _linear(
      invested.toDouble(),
      worst: 0,
      best: 6,
    );
    if (invested < 6) {
      gaps[HealthComponent.investmentConsistency] =
          'Invest something every month, even a ₹500 SIP. '
          '$invested of the last 6 months had one.';
    }
  }

  if (parts.isEmpty) {
    return HealthScore(
      score: null,
      components: parts,
      action: null,
      hints: hints,
    );
  }

  final weightSum = parts.keys.fold(0.0, (s, c) => s + c.weight);
  final score = parts.entries.fold(
    0.0,
    (s, e) => s + e.key.weight / weightSum * e.value,
  );

  // The biggest weighted gap with something concrete to do.
  HealthComponent? top;
  var topGap = 0.0;
  for (final c in gaps.keys) {
    final gap = c.weight * (100 - parts[c]!);
    if (gap > topGap) {
      topGap = gap;
      top = c;
    }
  }

  return HealthScore(
    score: score.round(),
    components: parts,
    action: top == null ? null : gaps[top],
    hints: hints,
  );
}
