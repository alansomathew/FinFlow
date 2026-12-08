import 'dart:convert';
import 'dart:math' as math;

/// The money coach (FinFlow AI): what FinFlow tells Gemini about a person's
/// money, the figures it works out on the phone first (so the model never
/// has to do arithmetic), and how Gemini's reply is read back.
///
/// Sent: rounded amounts, category and merchant names, loans,
/// investments, goals and broad profile facts (age band, work, family
/// size, goal, risk, city). Never sent: account names or numbers, notes,
/// SMS text, exact dates of transactions or the person's name.

/// Spending in one category.
class CategoryLine {
  const CategoryLine({
    required this.name,
    required this.thisMonth,
    this.monthlyAverage = 0,
    this.budget,
  });

  final String name;
  final double thisMonth;

  /// Average of the previous three months (0 when there is no history).
  final double monthlyAverage;
  final double? budget;
}

/// Where money went in the last 90 days, by merchant or payee.
class MerchantLine {
  const MerchantLine({
    required this.name,
    required this.category,
    required this.count,
    required this.total,
  });

  final String name;
  final String category;
  final int count;
  final double total;
}

class LoanLine {
  const LoanLine({
    required this.name,
    required this.outstanding,
    required this.ratePercent,
    required this.emi,
    required this.monthsLeft,
    this.isCardEmi = false,
  });

  final String name;
  final double outstanding;
  final double ratePercent;
  final double emi;
  final int monthsLeft;
  final bool isCardEmi;
}

class InvestmentLine {
  const InvestmentLine({
    required this.kind,
    required this.name,
    required this.invested,
    required this.value,
    this.monthly = 0,
  });

  /// 'Mutual fund SIP', 'Fixed deposit'...
  final String kind;
  final String name;
  final double invested;
  final double value;
  final double monthly;
}

class GoalLine {
  const GoalLine({
    required this.name,
    required this.target,
    required this.saved,
    this.targetDate,
  });

  final String name;
  final double target;
  final double saved;
  final DateTime? targetDate;
}

/// One earlier month's totals.
class MonthTotals {
  const MonthTotals({
    required this.label,
    required this.income,
    required this.needs,
    required this.wants,
    required this.savings,
  });

  /// 'Nov 2026'.
  final String label;
  final double income;
  final double needs;
  final double wants;
  final double savings;

  double get spent => needs + wants;
}

/// Everything the coach looks at, built from the phone's own data.
class MoneySnapshot {
  const MoneySnapshot({
    required this.asOf,
    this.age,
    this.occupation,
    this.dependents = 0,
    this.goal,
    this.risk,
    this.city,
    this.income,
    this.needs = 0,
    this.wants = 0,
    this.savings = 0,
    this.plannedNeeds,
    this.plannedWants,
    this.plannedSavings,
    this.healthScore,
    this.moneyInHand = 0,
    this.cardDues = 0,
    this.history = const [],
    this.categories = const [],
    this.overBudget = const [],
    this.merchants = const [],
    this.loans = const [],
    this.investments = const [],
    this.goals = const [],
  });

  final DateTime asOf;

  final int? age;
  final String? occupation;
  final int dependents;
  final String? goal;
  final String? risk;
  final String? city;

  /// Monthly income (salary) when known.
  final double? income;

  /// This month so far.
  final double needs;
  final double wants;
  final double savings;
  final double? plannedNeeds;
  final double? plannedWants;
  final double? plannedSavings;
  final int? healthScore;

  /// Bank, cash and wallets (credit cards left out).
  final double moneyInHand;

  /// Owed on credit cards.
  final double cardDues;

  /// Up to three earlier months, latest first.
  final List<MonthTotals> history;
  final List<CategoryLine> categories;
  final List<String> overBudget;
  final List<MerchantLine> merchants;
  final List<LoanLine> loans;
  final List<InvestmentLine> investments;
  final List<GoalLine> goals;

  /// Too little to analyse: nothing recorded yet.
  bool get isEmpty =>
      categories.isEmpty &&
      merchants.isEmpty &&
      loans.isEmpty &&
      investments.isEmpty &&
      goals.isEmpty &&
      (income ?? 0) <= 0;
}

/// Months and total interest to clear [outstanding] at [ratePercent] a
/// year paying [payment] a month; null when the payment doesn't cover
/// the interest.
({int months, double interest})? payoff(
  double outstanding,
  double ratePercent,
  double payment,
) {
  if (outstanding <= 0) return (months: 0, interest: 0);
  final r = ratePercent / 1200;
  if (payment <= outstanding * r) return null;
  var balance = outstanding;
  var interest = 0.0;
  var months = 0;
  while (balance > 0.5 && months < 1200) {
    final i = balance * r;
    interest += i;
    balance = balance + i - payment;
    months++;
  }
  return (months: months, interest: interest);
}

/// Paying [extra] more a month on the costliest loan.
class PrepayPlan {
  const PrepayPlan({
    required this.loan,
    required this.extra,
    required this.monthsSaved,
    required this.interestSaved,
  });

  final LoanLine loan;
  final double extra;
  final int monthsSaved;
  final double interestSaved;
}

/// What a goal needs from now on.
class GoalPlan {
  const GoalPlan({
    required this.goal,
    required this.left,
    this.monthsLeft,
    this.perMonth,
  });

  final GoalLine goal;
  final double left;
  final int? monthsLeft;
  final double? perMonth;
}

/// Figures FinFlow works out before asking Gemini.
class MoneyFacts {
  const MoneyFacts({
    this.income,
    this.averageSpent,
    this.savingsRate,
    this.emiTotal = 0,
    this.emiShare,
    this.emergencyMonths,
    this.leftOver,
    this.prepay,
    this.goalPlans = const [],
    this.investedTotal = 0,
    this.investmentValue = 0,
  });

  final double? income;

  /// Needs + wants a month (earlier months' average, else this month).
  final double? averageSpent;

  /// Share of income not spent on needs or wants.
  final double? savingsRate;
  final double emiTotal;

  /// EMIs as a share of income.
  final double? emiShare;

  /// How many months of needs the money in hand covers.
  final double? emergencyMonths;

  /// Income minus average spending (what could go to savings or loans).
  final double? leftOver;
  final PrepayPlan? prepay;
  final List<GoalPlan> goalPlans;
  final double investedTotal;
  final double investmentValue;
}

int _monthsBetween(DateTime from, DateTime to) =>
    (to.year - from.year) * 12 + to.month - from.month;

MoneyFacts moneyFacts(MoneySnapshot s) {
  final income = (s.income ?? 0) > 0
      ? s.income
      : s.history.isEmpty
      ? null
      : s.history.fold(0.0, (a, m) => a + m.income) / s.history.length;
  final validIncome = income != null && income > 0 ? income : null;

  final spentMonths = s.history.where((m) => m.spent > 0).toList();
  final averageSpent = spentMonths.isNotEmpty
      ? spentMonths.fold(0.0, (a, m) => a + m.spent) / spentMonths.length
      : (s.needs + s.wants > 0 ? s.needs + s.wants : null);
  final needsMonths = s.history.where((m) => m.needs > 0).toList();
  final averageNeeds = needsMonths.isNotEmpty
      ? needsMonths.fold(0.0, (a, m) => a + m.needs) / needsMonths.length
      : (s.plannedNeeds ?? (s.needs > 0 ? s.needs : null));

  final emiTotal = s.loans.fold(0.0, (a, l) => a + l.emi);

  // The costliest loan (highest rate, then the most owed) and what paying
  // about 5% of income more on it saves.
  PrepayPlan? prepay;
  final loans = s.loans.where((l) => l.outstanding > 0 && l.emi > 0).toList()
    ..sort((a, b) {
      final byRate = b.ratePercent.compareTo(a.ratePercent);
      return byRate != 0 ? byRate : b.outstanding.compareTo(a.outstanding);
    });
  if (loans.isNotEmpty && loans.first.ratePercent > 0) {
    final loan = loans.first;
    final base = math.max(1000.0, (validIncome ?? loan.emi * 10) * 0.05);
    final extra = (base / 500).round() * 500.0;
    final now = payoff(loan.outstanding, loan.ratePercent, loan.emi);
    final faster = payoff(loan.outstanding, loan.ratePercent, loan.emi + extra);
    if (now != null && faster != null && now.months > faster.months) {
      prepay = PrepayPlan(
        loan: loan,
        extra: extra,
        monthsSaved: now.months - faster.months,
        interestSaved: now.interest - faster.interest,
      );
    }
  }

  final goalPlans = <GoalPlan>[
    for (final g in s.goals)
      if (g.target > g.saved)
        () {
          final left = g.target - g.saved;
          final date = g.targetDate;
          if (date == null) return GoalPlan(goal: g, left: left);
          final months = math.max(1, _monthsBetween(s.asOf, date));
          return GoalPlan(
            goal: g,
            left: left,
            monthsLeft: months,
            perMonth: left / months,
          );
        }(),
  ];

  return MoneyFacts(
    income: validIncome,
    averageSpent: averageSpent,
    savingsRate: validIncome != null && averageSpent != null
        ? (validIncome - averageSpent) / validIncome
        : null,
    emiTotal: emiTotal,
    emiShare: validIncome != null && emiTotal > 0
        ? emiTotal / validIncome
        : null,
    emergencyMonths: averageNeeds != null && averageNeeds > 0
        ? s.moneyInHand / averageNeeds
        : null,
    leftOver: validIncome != null && averageSpent != null
        ? validIncome - averageSpent
        : null,
    prepay: prepay,
    goalPlans: goalPlans,
    investedTotal: s.investments.fold(0.0, (a, i) => a + i.invested),
    investmentValue: s.investments.fold(0.0, (a, i) => a + i.value),
  );
}

/// Rounds money (to ₹10 under ₹1,000, else ₹100) in Indian grouping, so
/// the prompt carries no exact amounts.
String roundedRupees(double v) {
  final step = v.abs() < 1000 ? 10 : 100;
  final rounded = (v / step).round() * step;
  final s = rounded.abs().toString();
  final last3 = s.length > 3 ? s.substring(s.length - 3) : s;
  var rest = s.length > 3 ? s.substring(0, s.length - 3) : '';
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  final grouped = [...parts, last3].join(',');
  return '${rounded < 0 ? '-' : ''}₹$grouped';
}

String _r(double v) => roundedRupees(v);

String _pct(double share) => '${(share * 100).round()}%';

/// An age band, not the exact age.
String ageBand(int age) {
  if (age < 25) return 'under 25';
  if (age < 35) return '25 to 34';
  if (age < 45) return '35 to 44';
  if (age < 55) return '45 to 54';
  if (age < 60) return '55 to 59';
  return '60 or over';
}

/// A merchant or payee name safe to send: no long digit runs (phone,
/// account or reference numbers), no UPI handles, at most 30 characters.
/// Empty when nothing useful is left.
String cleanMerchant(String raw) {
  var s = raw
      .replaceAll(RegExp(r'\S+@\S+'), ' ')
      .replaceAll(RegExp(r'\d{4,}'), ' ')
      .replaceAll(
        RegExp(r'\b(?:a/?c|acct|ref|upi|txn)\b[:.\s]*', caseSensitive: false),
        ' ',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (s.length > 30) s = s.substring(0, 30).trim();
  return RegExp(r'[A-Za-z]').hasMatch(s) ? s : '';
}

/// Rules for the reply (the system instruction).
const insightSystemInstruction =
    "You are FinFlow's money coach for people in India. Study the person's "
    'numbers and give them a personal analysis that improves their '
    'financial stability. Use the "Worked out by FinFlow" figures exactly '
    'as given; do no other arithmetic beyond simple sums.\n'
    'Cover what matters most for this person, choosing from these areas:\n'
    '- spending: name the categories and merchants where money leaks and a '
    'realistic monthly cut in rupees.\n'
    '- loans: which loan to close first and how (credit card dues first, '
    'then the highest interest rate; prepay with the money left over; '
    'avoid new debt).\n'
    '- investing: what kinds of investment suit their age, risk comfort, '
    'family and goal: an emergency fund first, then broad options such as '
    'index fund SIPs, PPF, NPS, fixed or recurring deposits or gold, with '
    'a rough monthly amount. Never name a specific stock, fund, company or '
    'bank, never promise returns, and say "consider" rather than telling '
    'them to buy.\n'
    '- goals: whether each goal is on track and the monthly amount or date '
    'change that gets it there.\n'
    '- stability: emergency fund, savings rate, EMI burden, health and term '
    'insurance if they have dependents.\n'
    'Be specific to their numbers, warm and practical, in simple English. '
    'No tax or legal advice. Skip areas with nothing useful to say.\n'
    'Reply with JSON only: {"headline": one sentence under 25 words on '
    'where they stand, "tips": 4 to 7 items, most important first, each '
    '{"area": one of spending, loans, investing, goals, stability, '
    '"title": under 8 words, "detail": under 60 words}}.';

/// The user message for Gemini.
String buildInsightPrompt(MoneySnapshot s, [MoneyFacts? facts]) {
  final f = facts ?? moneyFacts(s);
  final b = StringBuffer();
  final daysInMonth = DateTime(s.asOf.year, s.asOf.month + 1, 0).day;
  b.writeln('Today is day ${s.asOf.day} of $daysInMonth of the month.');

  b.writeln('\nAbout them:');
  if (s.age != null) b.writeln('- Age: ${ageBand(s.age!)}.');
  if (s.occupation != null) b.writeln('- Work: ${s.occupation}.');
  b.writeln('- People depending on their income: ${s.dependents}.');
  if (s.city != null && s.city!.trim().isNotEmpty) {
    b.writeln('- City: ${s.city!.trim()}.');
  }
  if (s.goal != null) b.writeln('- Main goal: ${s.goal}.');
  if (s.risk != null) b.writeln('- Comfort with investment risk: ${s.risk}.');
  if (s.healthScore != null) {
    b.writeln('- FinFlow health score: ${s.healthScore} out of 100.');
  }

  b.writeln('\nMoney:');
  if (s.income != null && s.income! > 0) {
    b.writeln('- Monthly income: ${_r(s.income!)}.');
  }
  b.writeln('- Money in bank, cash and wallets: ${_r(s.moneyInHand)}.');
  if (s.cardDues > 0) b.writeln('- Owed on credit cards: ${_r(s.cardDues)}.');
  b.writeln(
    '- This month so far: needs ${_r(s.needs)}, wants ${_r(s.wants)}, '
    'saved or invested ${_r(s.savings)}.',
  );
  if (s.plannedNeeds != null) {
    b.writeln(
      '- Their plan for the month: needs ${_r(s.plannedNeeds!)}, wants '
      '${_r(s.plannedWants ?? 0)}, savings ${_r(s.plannedSavings ?? 0)}.',
    );
  }
  for (final m in s.history) {
    b.writeln(
      '- ${m.label}: income ${_r(m.income)}, needs ${_r(m.needs)}, wants '
      '${_r(m.wants)}, saved or invested ${_r(m.savings)}.',
    );
  }

  if (s.categories.isNotEmpty) {
    b.writeln(
      '\nSpending by category (this month; average of earlier months):',
    );
    for (final c in s.categories) {
      b.writeln(
        '- ${c.name}: ${_r(c.thisMonth)}'
        '${c.monthlyAverage > 0 ? '; usually ${_r(c.monthlyAverage)}' : ''}'
        '${c.budget != null ? '; budget ${_r(c.budget!)}' : ''}.',
      );
    }
  }
  if (s.overBudget.isNotEmpty) {
    b.writeln('Over budget this month in: ${s.overBudget.join(', ')}.');
  }

  if (s.merchants.isNotEmpty) {
    b.writeln('\nWhere the money went in the last 90 days:');
    for (final m in s.merchants) {
      b.writeln(
        '- ${m.name} (${m.category}): ${m.count} '
        'payment${m.count == 1 ? '' : 's'}, ${_r(m.total)}.',
      );
    }
  }

  if (s.loans.isNotEmpty) {
    b.writeln('\nLoans:');
    for (final l in s.loans) {
      b.writeln(
        '- ${l.isCardEmi ? 'Card EMI' : 'Loan'} "${l.name}": '
        '${_r(l.outstanding)} still owed at ${l.ratePercent}% a year, EMI '
        '${_r(l.emi)}, ${l.monthsLeft} months left.',
      );
    }
  }

  if (s.investments.isNotEmpty) {
    b.writeln('\nInvestments:');
    for (final i in s.investments) {
      final gain = i.invested > 0 ? (i.value - i.invested) / i.invested : null;
      b.writeln(
        '- ${i.kind} "${i.name}": put in ${_r(i.invested)}, worth '
        '${_r(i.value)}${gain != null ? ' (${gain >= 0 ? '+' : ''}${_pct(gain)})' : ''}'
        '${i.monthly > 0 ? ', ${_r(i.monthly)} a month' : ''}.',
      );
    }
  }

  if (s.goals.isNotEmpty) {
    b.writeln('\nGoals:');
    for (final g in s.goals) {
      b.writeln(
        '- "${g.name}": ${_r(g.saved)} saved of ${_r(g.target)}'
        '${g.target <= g.saved ? ' (reached)' : ''}.',
      );
    }
  }

  b.writeln('\nWorked out by FinFlow:');
  if (f.averageSpent != null) {
    b.writeln(
      '- Usual spending on needs and wants: ${_r(f.averageSpent!)} a month.',
    );
  }
  if (f.savingsRate != null) {
    b.writeln('- Share of income not spent: ${_pct(f.savingsRate!)}.');
  }
  if (f.leftOver != null) {
    b.writeln('- Left over each month after spending: ${_r(f.leftOver!)}.');
  }
  if (f.emiTotal > 0) {
    b.writeln(
      '- EMIs: ${_r(f.emiTotal)} a month'
      '${f.emiShare != null ? ' (${_pct(f.emiShare!)} of income)' : ''}.',
    );
  }
  if (f.emergencyMonths != null) {
    b.writeln(
      '- Money in hand covers ${f.emergencyMonths!.toStringAsFixed(1)} '
      'months of needs.',
    );
  }
  final p = f.prepay;
  if (p != null) {
    b.writeln(
      '- Paying ${_r(p.extra)} more a month on "${p.loan.name}" closes it '
      '${p.monthsSaved} months sooner and saves about '
      '${_r(p.interestSaved)} in interest.',
    );
  }
  for (final g in f.goalPlans) {
    b.writeln(
      g.perMonth != null
          ? '- "${g.goal.name}" needs ${_r(g.perMonth!)} a month for '
                '${g.monthsLeft} months to reach its date.'
          : '- "${g.goal.name}" needs ${_r(g.left)} more; it has no date.',
    );
  }
  if (f.investmentValue > 0) {
    b.writeln(
      '- All investments: put in ${_r(f.investedTotal)}, worth '
      '${_r(f.investmentValue)}.',
    );
  }
  b.write('\nGive the analysis as JSON.');
  return b.toString();
}

/// The parts of the prompt that change only when the data does (the date
/// line left out), so FinFlow asks again only after something changed.
String promptFingerprint(String prompt) {
  final body = prompt.split('\n').skip(1).join('\n');
  var h = 0x811c9dc5;
  for (final unit in utf8.encode(body)) {
    h = ((h ^ unit) * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16);
}

/// The areas a tip can be about, in the order the analysis page shows them.
enum CoachArea {
  spending('Spending'),
  loans('Loans'),
  investing('Investing'),
  goals('Goals'),
  stability('Stability');

  const CoachArea(this.label);
  final String label;

  static CoachArea parse(String? s) => CoachArea.values.firstWhere(
    (a) => a.name == s?.trim().toLowerCase(),
    orElse: () => CoachArea.stability,
  );
}

class CoachTip {
  const CoachTip({
    required this.area,
    required this.title,
    required this.detail,
  });

  final CoachArea area;
  final String title;
  final String detail;

  Map<String, dynamic> toJson() => {
    'area': area.name,
    'title': title,
    'detail': detail,
  };
}

/// Gemini's analysis, kept on the phone until the data changes.
class MoneyAdvice {
  const MoneyAdvice({
    required this.headline,
    required this.tips,
    required this.generatedAt,
    this.fingerprint = '',
  });

  final String headline;
  final List<CoachTip> tips;
  final DateTime generatedAt;
  final String fingerprint;

  Map<String, dynamic> toJson() => {
    'headline': headline,
    'tips': [for (final t in tips) t.toJson()],
    'generated_at': generatedAt.toIso8601String(),
    'fingerprint': fingerprint,
  };

  static MoneyAdvice? fromJson(Map<String, dynamic> map) {
    final advice = _fromMap(
      map,
      DateTime.tryParse((map['generated_at'] as String?) ?? ''),
    );
    if (advice == null) return null;
    return MoneyAdvice(
      headline: advice.headline,
      tips: advice.tips,
      generatedAt: advice.generatedAt,
      fingerprint: (map['fingerprint'] as String?) ?? '',
    );
  }

  static MoneyAdvice? _fromMap(Map<String, dynamic> map, DateTime? at) {
    if (at == null) return null;
    final rawTips = map['tips'];
    if (rawTips is! List) return null;
    final tips = <CoachTip>[
      for (final t in rawTips)
        if (t is Map &&
            t['title'] is String &&
            t['detail'] is String &&
            (t['detail'] as String).trim().length > 3)
          CoachTip(
            area: CoachArea.parse(t['area'] as String?),
            title: (t['title'] as String).trim(),
            detail: (t['detail'] as String).trim(),
          ),
    ];
    if (tips.isEmpty) return null;
    final headline = map['headline'];
    return MoneyAdvice(
      headline: headline is String ? headline.trim() : '',
      tips: tips.take(8).toList(),
      generatedAt: at,
    );
  }
}

/// Reads Gemini's JSON reply (code fences allowed); null if unusable.
MoneyAdvice? parseAdvice(String? reply, DateTime at) {
  if (reply == null) return null;
  var text = reply.trim();
  final start = text.indexOf('{');
  final end = text.lastIndexOf('}');
  if (start < 0 || end <= start) return null;
  text = text.substring(start, end + 1);
  try {
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) return null;
    return MoneyAdvice._fromMap(decoded, at);
  } on FormatException {
    return null;
  }
}
