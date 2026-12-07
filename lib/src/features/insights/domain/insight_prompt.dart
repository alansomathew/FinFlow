/// What FinFlow tells Gemini about a month: only totals, ratios and broad
/// facts about the person. Never merchant or payee names, account numbers,
/// SMS text, notes, exact dates or the user's own category names.
class MonthlySummary {
  const MonthlySummary({
    required this.monthName,
    required this.dayOfMonth,
    required this.daysInMonth,
    this.income,
    required this.needs,
    required this.wants,
    required this.savings,
    this.plannedNeeds,
    this.plannedWants,
    this.plannedSavings,
    this.fixedBills = 0,
    this.todayLimit,
    this.healthScore,
    this.topCategories = const [],
    this.overBudgetCategories = const [],
    this.age,
    this.occupation,
    this.dependents = 0,
    this.goal,
    this.risk,
    this.emiTotal = 0,
    this.investmentValue = 0,
  });

  final String monthName;
  final int dayOfMonth;
  final int daysInMonth;
  final double? income;
  final double needs;
  final double wants;
  final double savings;
  final double? plannedNeeds;
  final double? plannedWants;
  final double? plannedSavings;
  final double fixedBills;
  final double? todayLimit;
  final int? healthScore;

  /// Built-in category names only, with this month's amount.
  final List<({String category, double amount})> topCategories;
  final List<String> overBudgetCategories;

  final int? age;
  final String? occupation;
  final int dependents;
  final String? goal;
  final String? risk;
  final double emiTotal;
  final double investmentValue;
}

/// Rounds money to the nearest ₹100 so the prompt carries no exact amounts.
String _r(double v) {
  final rounded = (v / 100).round() * 100;
  final s = rounded.abs().toString();
  // Indian grouping: 1,23,45,600.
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

/// An age band, not the exact age.
String ageBand(int age) {
  if (age < 25) return 'under 25';
  if (age < 35) return '25 to 34';
  if (age < 45) return '35 to 44';
  if (age < 55) return '45 to 54';
  if (age < 60) return '55 to 59';
  return '60 or over';
}

/// System instruction: how the tips should read.
const insightSystemInstruction =
    'You are FinFlow, a friendly money coach for people in India. Write '
    'exactly 3 short tips (each under 40 words) based only on the summary '
    'given. Be specific to the numbers, kind and practical. Use rupees. Do '
    'not name specific funds, stocks, banks or products, do not promise '
    'returns, and do not give tax or legal advice. Plain text, one tip per '
    'line starting with "- ". No heading.';

/// The user message for Gemini.
String buildInsightPrompt(MonthlySummary s) {
  final b = StringBuffer()
    ..writeln(
      'Month: ${s.monthName}, day ${s.dayOfMonth} of ${s.daysInMonth}.',
    );
  if (s.age != null) b.writeln('Age: ${ageBand(s.age!)}.');
  if (s.occupation != null) b.writeln('Work: ${s.occupation}.');
  if (s.dependents > 0) {
    b.writeln('People depending on their income: ${s.dependents}.');
  }
  if (s.goal != null) b.writeln('Main goal: ${s.goal}.');
  if (s.risk != null) b.writeln('Comfort with investment risk: ${s.risk}.');
  if (s.income != null) b.writeln('Monthly income: ${_r(s.income!)}.');
  b.writeln(
    'Spent so far this month: needs ${_r(s.needs)}, wants ${_r(s.wants)}, '
    'saved or invested ${_r(s.savings)}.',
  );
  if (s.plannedNeeds != null) {
    b.writeln(
      'Plan for the month: needs ${_r(s.plannedNeeds!)}, wants '
      '${_r(s.plannedWants ?? 0)}, savings ${_r(s.plannedSavings ?? 0)}.',
    );
  }
  if (s.fixedBills > 0) {
    b.writeln('Fixed bills and EMIs a month: ${_r(s.fixedBills)}.');
  }
  if (s.emiTotal > 0) b.writeln('Loan EMIs a month: ${_r(s.emiTotal)}.');
  if (s.investmentValue > 0) {
    b.writeln('Investments worth about ${_r(s.investmentValue)}.');
  }
  if (s.todayLimit != null) {
    b.writeln('Safe to spend today: ${_r(s.todayLimit!)}.');
  }
  if (s.healthScore != null) {
    b.writeln('Financial health score: ${s.healthScore} out of 100.');
  }
  if (s.topCategories.isNotEmpty) {
    b.writeln(
      'Biggest spending categories: '
      '${s.topCategories.map((c) => '${c.category} ${_r(c.amount)}').join(', ')}.',
    );
  }
  if (s.overBudgetCategories.isNotEmpty) {
    b.writeln('Over budget in: ${s.overBudgetCategories.join(', ')}.');
  }
  b.write('Give 3 tips for the rest of this month.');
  return b.toString();
}

/// Turns Gemini's reply into tips (one per "- " line); empty if unusable.
List<String> parseTips(String? reply) {
  if (reply == null) return const [];
  return reply
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .map((l) => l.replaceFirst(RegExp(r'^[-*•\d.)\s]+'), '').trim())
      .where((l) => l.length > 3)
      .take(3)
      .toList();
}
