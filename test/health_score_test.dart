import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/features/insights/data/health_score_repository.dart';
import 'package:finflow/src/features/insights/domain/health_score.dart';
import 'package:finflow/src/features/transactions/data/transaction_repository.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repository_test_helpers.dart';

const _all = HealthInputs(
  income: 100000,
  expenses: 70000, // saves 30%
  envelopes: [
    (category: 'Groceries', limit: 9000, spent: 8000),
    (category: 'Dining Out', limit: 3000, spent: 4000),
  ],
  liquidSavings: 150000,
  avgMonthlyNeeds: 50000, // 3 months covered
  emiTotal: 35000, // 35% of income
  investedMonthsOfLastSix: 3,
);

void main() {
  group('computeHealthScore', () {
    test('each part is linear between its bounds', () {
      final s = computeHealthScore(_all);
      final c = s.components;
      expect(c[HealthComponent.savingsRate], 100); // 30% ≥ 20%
      expect(c[HealthComponent.budgetAdherence], 75); // 9,000 of 12,000
      expect(c[HealthComponent.emergencyFund], 50); // 3 of 6 months
      expect(c[HealthComponent.debtLoad], 50); // halfway 20%→50%
      expect(c[HealthComponent.investmentConsistency], 50); // 3 of 6
      // 0.25·100 + 0.25·75 + 0.20·50 + 0.20·50 + 0.10·50 = 68.75
      expect(s.score, 69);
      expect(s.hints, isEmpty);
    });

    test('the action targets the biggest weighted gap', () {
      // Gaps: adherence 0.25·25 = 6.25, emergency 0.20·50 = 10, debt 10,
      // investing 5. Emergency fund comes first (a tie keeps the first).
      final s = computeHealthScore(_all);
      expect(s.action, contains('emergency fund'));
      expect(s.action, contains('₹1,50,000'));
    });

    test('bounds clamp: spending above income and EMIs ≥ 50% score 0', () {
      final s = computeHealthScore(
        const HealthInputs(income: 50000, expenses: 60000, emiTotal: 30000),
      );
      expect(s.components[HealthComponent.savingsRate], 0);
      expect(s.components[HealthComponent.debtLoad], 0);
    });

    test('missing parts drop out and weights re-normalise', () {
      final s = computeHealthScore(
        const HealthInputs(
          income: 100000,
          expenses: 90000, // 10% saved → 50
          emiTotal: 0, // → 100
        ),
      );
      expect(s.components.keys.toSet(), {
        HealthComponent.savingsRate,
        HealthComponent.debtLoad,
      });
      // (0.25·50 + 0.20·100) / 0.45 = 72.2
      expect(s.score, 72);
      expect(
        s.hints,
        contains('Add your savings account to score your emergency fund.'),
      );
    });

    test('no data at all: no score', () {
      final s = computeHealthScore(const HealthInputs());
      expect(s.score, isNull);
      expect(s.action, isNull);
    });

    test('an overspent envelope is named in the action', () {
      final s = computeHealthScore(
        const HealthInputs(
          envelopes: [
            (category: 'Groceries', limit: 9000, spent: 9000),
            (category: 'Shopping', limit: 2000, spent: 5000),
          ],
        ),
      );
      expect(s.action, startsWith('Shopping is ₹3,000 over budget'));
    });
  });

  group('HealthScoreRepository', () {
    late AppDatabase db;
    late ProviderContainer container;
    var txCount = 0;

    setUp(() async {
      db = makeTestDatabase();
      container = makeTestContainer(db);
      await insertTestAccount(db, id: 'bank', balance: 100000);
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    Future<void> tx(double amount, BudgetBucket bucket, DateTime date) {
      return container
          .read(transactionRepositoryProvider)
          .addTransaction(
            TransactionModel(
              id: 't${txCount++}',
              amount: amount,
              category: bucket == BudgetBucket.income ? 'Salary' : 'Groceries',
              bucket: bucket,
              accountId: 'bank',
              date: date,
              payee: 'x',
            ),
          );
    }

    test('reads income, spending, savings months and liquid balance', () async {
      await tx(60000, BudgetBucket.income, DateTime(2026, 10, 1));
      await tx(20000, BudgetBucket.needs, DateTime(2026, 9, 10));
      await tx(30000, BudgetBucket.needs, DateTime(2026, 10, 10));
      await tx(5000, BudgetBucket.savings, DateTime(2026, 10, 5));
      await tx(5000, BudgetBucket.savings, DateTime(2026, 6, 5));

      final i = await container
          .read(healthScoreRepositoryProvider)
          .inputsFor('2026-10');
      expect(i.income, 60000);
      expect(i.expenses, 30000);
      expect(i.avgMonthlyNeeds, 20000); // only September before October
      expect(i.investedMonthsOfLastSix, 2); // May–October window
      // Opening 1,00,000 + 60,000 − 50,000 spent − 10,000 saved.
      expect(i.liquidSavings, 100000);
    });

    test('saveScore stores it; trend lists stored months in order', () async {
      final repo = container.read(healthScoreRepositoryProvider);
      await tx(60000, BudgetBucket.income, DateTime(2026, 9, 1));
      await tx(60000, BudgetBucket.income, DateTime(2026, 10, 1));
      await tx(30000, BudgetBucket.needs, DateTime(2026, 10, 10));
      await repo.saveScore('2026-10');
      await repo.saveScore('2026-09');

      final trend = await repo.trend('2026-10');
      expect(trend.map((p) => p.period), ['2026-09', '2026-10']);
      expect(trend.last.score, (await repo.scoreFor('2026-10')).score);
    });
  });
}
