import 'package:finflow/src/features/insights/domain/insight_prompt.dart';
import 'package:flutter_test/flutter_test.dart';

MoneySnapshot _snapshot({
  List<LoanLine> loans = const [],
  List<GoalLine> goals = const [],
}) => MoneySnapshot(
  asOf: DateTime(2026, 12, 7),
  age: 29,
  occupation: 'Salaried',
  dependents: 2,
  goal: 'Clear my loans',
  risk: 'medium',
  city: 'Pune',
  income: 62340,
  needs: 18451.75,
  wants: 9120,
  savings: 5000,
  moneyInHand: 75000,
  cardDues: 12345,
  history: const [
    MonthTotals(
      label: 'Nov 2026',
      income: 62340,
      needs: 25000,
      wants: 15000,
      savings: 5000,
    ),
  ],
  categories: const [
    CategoryLine(
      name: 'Dining Out',
      thisMonth: 6420,
      monthlyAverage: 7000,
      budget: 5000,
    ),
  ],
  overBudget: const ['Dining Out'],
  merchants: const [
    MerchantLine(
      name: 'Swiggy',
      category: 'Dining Out',
      count: 14,
      total: 8240,
    ),
  ],
  loans: loans,
  investments: const [
    InvestmentLine(
      kind: 'Mutual fund SIP',
      name: 'Index fund',
      invested: 50000,
      value: 56000,
      monthly: 5000,
    ),
  ],
  goals: goals,
);

void main() {
  group('the prompt', () {
    test('carries rounded amounts, categories and merchants', () {
      final p = buildInsightPrompt(_snapshot());
      expect(p, contains('Monthly income: ₹62,300.'));
      expect(p, contains('Age: 25 to 34.'));
      expect(p, contains('City: Pune.'));
      expect(p, contains('Dining Out: ₹6,400; usually ₹7,000; budget ₹5,000.'));
      expect(p, contains('Swiggy (Dining Out): 14 payments, ₹8,200.'));
      expect(p, contains('Owed on credit cards: ₹12,300.'));
      expect(p, contains('Mutual fund SIP "Index fund"'));
      expect(p, contains('(+12%)'));
      // No exact amounts and no exact age.
      expect(p, isNot(contains('62340')));
      expect(p, isNot(contains('18451')));
      expect(p, isNot(contains('29')));
    });

    test('works out the figures for the model', () {
      final p = buildInsightPrompt(_snapshot());
      // 62,340 − 40,000 usual spending.
      expect(p, contains('Left over each month after spending: ₹22,300.'));
      expect(p, contains('Share of income not spent: 36%.'));
      // 75,000 in hand ÷ 25,000 needs.
      expect(p, contains('covers 3.0 months of needs'));
    });

    test('the date line is left out of the fingerprint', () {
      final a = buildInsightPrompt(_snapshot());
      final b = a.replaceFirst('day 7 of 31', 'day 8 of 31');
      expect(promptFingerprint(a), promptFingerprint(b));
      expect(
        promptFingerprint(a),
        isNot(promptFingerprint(a.replaceAll('Swiggy', 'Zomato'))),
      );
    });
  });

  group('loans', () {
    test('payoff without and with extra payments', () {
      final base = payoff(100000, 12, 8885)!;
      expect(base.months, 12);
      expect(base.interest, closeTo(6620, 30));
      expect(payoff(100000, 12, 900), isNull); // below the interest
    });

    test('prepaying the costliest loan', () {
      final f = moneyFacts(
        _snapshot(
          loans: const [
            LoanLine(
              name: 'Home loan',
              outstanding: 2000000,
              ratePercent: 8.5,
              emi: 20000,
              monthsLeft: 180,
            ),
            LoanLine(
              name: 'Personal loan',
              outstanding: 200000,
              ratePercent: 14,
              emi: 7000,
              monthsLeft: 36,
            ),
          ],
        ),
      );
      final p = f.prepay!;
      expect(p.loan.name, 'Personal loan');
      expect(p.extra, 3000); // about 5% of ₹62,340
      expect(p.monthsSaved, greaterThan(5));
      expect(p.interestSaved, greaterThan(5000));
      expect(f.emiTotal, 27000);
      expect(f.emiShare, closeTo(0.433, 0.001));
    });
  });

  test('a goal with a date needs a monthly amount', () {
    final f = moneyFacts(
      _snapshot(
        goals: [
          GoalLine(
            name: 'Bike',
            target: 120000,
            saved: 20000,
            targetDate: DateTime(2027, 12, 1),
          ),
          const GoalLine(name: 'Trip', target: 50000, saved: 10000),
        ],
      ),
    );
    expect(f.goalPlans.first.monthsLeft, 12);
    expect(f.goalPlans.first.perMonth, closeTo(8333.3, 0.1));
    expect(f.goalPlans.last.perMonth, isNull);
    expect(f.goalPlans.last.left, 40000);
  });

  test('merchant names lose numbers, handles and references', () {
    expect(cleanMerchant('SWIGGY  BANGALORE'), 'SWIGGY BANGALORE');
    expect(cleanMerchant('UPI/ramesh@okaxis/9876543210'), '');
    expect(cleanMerchant('9876543210'), '');
    expect(cleanMerchant('Ref 123456 Amazon'), 'Amazon');
  });

  test('an empty snapshot is too little to analyse', () {
    expect(MoneySnapshot(asOf: DateTime(2026)).isEmpty, isTrue);
    expect(_snapshot().isEmpty, isFalse);
  });

  group('reading the reply', () {
    final at = DateTime(2026, 12, 7, 9);

    test('JSON, even inside a code fence', () {
      final a = parseAdvice(
        '```json\n{"headline":"You are doing fine.","tips":['
        '{"area":"loans","title":"Clear the card","detail":"Pay ₹12,300 '
        'card dues first."},'
        '{"area":"Spending","title":"Cut Swiggy","detail":"Halve it."}]}\n```',
        at,
      )!;
      expect(a.headline, 'You are doing fine.');
      expect(a.tips.length, 2);
      expect(a.tips.first.area, CoachArea.loans);
      expect(a.tips.last.area, CoachArea.spending);
      expect(a.generatedAt, at);
    });

    test('unknown areas count as stability; unusable replies are null', () {
      final a = parseAdvice(
        '{"tips":[{"area":"tax","title":"T","detail":"Some detail."}]}',
        at,
      )!;
      expect(a.tips.single.area, CoachArea.stability);
      expect(parseAdvice(null, at), isNull);
      expect(parseAdvice('no json here', at), isNull);
      expect(parseAdvice('{"tips":[]}', at), isNull);
    });

    test('survives a round trip through the cache', () {
      final a = parseAdvice(
        '{"headline":"H","tips":[{"area":"goals","title":"T",'
        '"detail":"Detail."}]}',
        at,
      )!;
      final cached = MoneyAdvice(
        headline: a.headline,
        tips: a.tips,
        generatedAt: a.generatedAt,
        fingerprint: 'abc',
      );
      final back = MoneyAdvice.fromJson(cached.toJson())!;
      expect(back.fingerprint, 'abc');
      expect(back.tips.single.area, CoachArea.goals);
      expect(back.generatedAt, at);
    });
  });
}
