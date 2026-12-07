import 'package:finflow/src/features/insights/domain/insight_prompt.dart';
import 'package:flutter_test/flutter_test.dart';

MonthlySummary _summary({
  List<({String category, double amount})> top = const [],
}) => MonthlySummary(
  monthName: 'December',
  dayOfMonth: 7,
  daysInMonth: 31,
  income: 62340,
  needs: 18451.75,
  wants: 9120,
  savings: 5000,
  plannedNeeds: 31170,
  plannedWants: 18702,
  plannedSavings: 12468,
  fixedBills: 15000,
  todayLimit: 1234.5,
  healthScore: 68,
  topCategories: top,
  overBudgetCategories: const ['Dining Out'],
  age: 29,
  occupation: 'Salaried',
  dependents: 2,
  goal: 'Build an emergency fund',
  risk: 'medium',
);

void main() {
  test('carries rounded totals and broad facts only', () {
    final p = buildInsightPrompt(
      _summary(top: const [(category: 'Groceries', amount: 6420)]),
    );
    expect(p, contains('Monthly income: ₹62,300.'));
    expect(p, contains('needs ₹18,500'));
    expect(p, contains('Age: 25 to 34.'));
    expect(p, contains('Groceries ₹6,400'));
    expect(p, contains('Over budget in: Dining Out.'));
    // No exact amounts and no exact age.
    expect(p, isNot(contains('62340')));
    expect(p, isNot(contains('18451')));
    expect(p, isNot(contains('29')));
  });

  test('never contains merchant names, account digits or SMS text', () {
    final p = buildInsightPrompt(_summary());
    for (final secret in [
      'Swiggy',
      'Zomato',
      'HDFC',
      'XX1234',
      'A/c',
      'debited',
      'UPI',
      'Ref No',
    ]) {
      expect(p.toLowerCase(), isNot(contains(secret.toLowerCase())));
    }
  });

  test('age bands', () {
    expect(ageBand(19), 'under 25');
    expect(ageBand(34), '25 to 34');
    expect(ageBand(61), '60 or over');
  });

  test('tips are read one per line, without bullets', () {
    expect(
      parseTips('- Cut dining out.\n\n* Move ₹2,000 to savings.\n3. Track.'),
      ['Cut dining out.', 'Move ₹2,000 to savings.', 'Track.'],
    );
    expect(parseTips(null), isEmpty);
    expect(parseTips(''), isEmpty);
  });
}
