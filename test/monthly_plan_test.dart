import 'package:drift/drift.dart' show Value;
import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/features/budget/data/budget_repository.dart';
import 'package:finflow/src/features/insights/data/monthly_plan_repository.dart';
import 'package:finflow/src/features/insights/domain/monthly_plan.dart';
import 'package:finflow/src/features/transactions/data/transaction_repository.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repository_test_helpers.dart';

void main() {
  group('planMonth', () {
    test('plain 50/30/20 when commitments fit', () {
      final p = planMonth(
        period: '2026-11',
        income: 100000,
        fixed: 30000,
        committedSavings: 5000,
      );
      expect((p.needs, p.wants, p.savings), (50000.0, 30000.0, 20000.0));
      expect(p.flexibleNeeds, 20000);
      expect(p.flexible, 50000);
      expect(p.shortfall, 0);
      expect(p.isAdjusted, isFalse);
    });

    test('fixed costs above 50% come out of Wants', () {
      final p = planMonth(period: '2026-11', income: 60000, fixed: 40000);
      expect((p.needs, p.wants, p.savings), (40000.0, 8000.0, 12000.0));
      expect(p.flexible, 8000);
      expect(p.isAdjusted, isTrue);
    });

    test('then out of Savings, but not below committed SIPs', () {
      final p = planMonth(
        period: '2026-11',
        income: 50000,
        fixed: 45000,
        committedSavings: 5000,
      );
      expect((p.needs, p.wants, p.savings), (45000.0, 0.0, 5000.0));
      expect(p.shortfall, 0);
      expect(p.flexible, 0);
    });

    test('commitments above income leave a shortfall', () {
      final p = planMonth(
        period: '2026-11',
        income: 40000,
        fixed: 45000,
        committedSavings: 5000,
      );
      expect(p.isOvercommitted, isTrue);
      expect(p.shortfall, 10000);
      expect(p.wants, 0);
      expect(p.savings, 5000);
    });

    test('SIPs above 20% come out of Wants', () {
      final p = planMonth(
        period: '2026-11',
        income: 100000,
        fixed: 10000,
        committedSavings: 30000,
      );
      expect((p.needs, p.wants, p.savings), (50000.0, 20000.0, 30000.0));
      expect(p.flexible, 60000);
    });

    test('every rupee is planned', () {
      final p = planMonth(period: '2026-11', income: 33333.33, fixed: 9999.99);
      expect(p.needs + p.wants + p.savings, closeTo(33333.33, 0.001));
    });
  });

  group('helpers', () {
    test('median of months with income', () {
      expect(medianIncome([40000, 60000, 50000]), 50000);
      expect(medianIncome([40000, 0, 60000]), 50000);
      expect(medianIncome([0, 0, 0]), isNull);
      expect(medianIncome([]), isNull);
    });

    test('monthly equivalents', () {
      expect(monthlyEquivalent(100, 'daily'), 3000);
      expect(monthlyEquivalent(1200, 'weekly'), 5200);
      expect(monthlyEquivalent(5000, 'monthly'), 5000);
    });
  });

  group('MonthlyPlanRepository', () {
    late AppDatabase db;
    late ProviderContainer container;
    var txCount = 0;

    setUp(() async {
      db = makeTestDatabase();
      container = makeTestContainer(db);
      await insertTestAccount(db, id: 'acc', balance: 100000);
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    Future<void> income(double amount, DateTime date) {
      return container
          .read(transactionRepositoryProvider)
          .addTransaction(
            TransactionModel(
              id: 'in${txCount++}',
              amount: amount,
              category: 'Salary',
              bucket: BudgetBucket.income,
              accountId: 'acc',
              date: date,
              payee: 'Employer',
            ),
          );
    }

    Future<void> rule(
      String id,
      double amount,
      String bucket, {
      bool active = true,
    }) {
      return db
          .into(db.recurringRules)
          .insert(
            RecurringRulesCompanion.insert(
              id: id,
              amount: amount,
              category: bucket == 'savings' ? 'SIP' : 'Utilities',
              bucket: bucket,
              accountId: 'acc',
              payee: id,
              frequency: 'monthly',
              nextDueDate: DateTime(2026, 11, 15),
              isActive: Value(active),
            ),
          );
    }

    Future<void> loan(String id, double emi, String start, int months) {
      return db
          .into(db.loans)
          .insert(
            LoansCompanion.insert(
              id: id,
              lenderName: 'Bank',
              loanAmount: emi * months,
              interestRate: 9,
              tenureMonths: months,
              startDate: start,
              emiAmount: emi,
              debitAccountId: 'acc',
            ),
          );
    }

    MonthlyPlanRepository repo() =>
        container.read(monthlyPlanRepositoryProvider);

    test('uses the planner income when set', () async {
      await container
          .read(budgetRepositoryProvider)
          .setMonthlyIncome('2026-11', 80000);
      final inputs = await repo().inputsFor('2026-11');
      expect(inputs.income, 80000);
      expect(inputs.incomeSource, IncomeSource.planner);
    });

    test('else the median of the last three months', () async {
      await income(40000, DateTime(2026, 8, 1));
      await income(60000, DateTime(2026, 9, 1));
      await income(50000, DateTime(2026, 10, 1));
      await income(99999, DateTime(2026, 7, 1)); // too old
      final inputs = await repo().inputsFor('2026-11');
      expect(inputs.income, 50000);
      expect(inputs.incomeSource, IncomeSource.median);
    });

    test('no income at all: no plan', () async {
      expect(await repo().buildPlan('2026-11'), isNull);
    });

    test(
      'running EMIs and recurring bills are fixed; SIPs are committed',
      () async {
        await loan('home', 17000, '2024-01-10', 240);
        await loan('paid-off', 8800, '2025-01-01', 6);
        await rule('power', 3000, 'needs');
        await rule('sip', 5000, 'savings');
        await rule('old-sip', 9000, 'savings', active: false);

        final inputs = await repo().inputsFor('2026-11');
        expect(inputs.fixed, 20000); // 17,000 EMI + 3,000 bill
        expect(inputs.committedSavings, 5000);
      },
    );

    test('a rent budget larger than scheduled bills sets fixed', () async {
      await container
          .read(budgetRepositoryProvider)
          .saveBudget(
            BudgetModel(
              category: 'Rent',
              monthYear: '2026-11',
              limitAmount: 25000,
              spentAmount: 0,
            ),
          );
      expect((await repo().inputsFor('2026-11')).fixed, 25000);
    });

    test('savePlan stores the plan and reads it back', () async {
      final budgets = container.read(budgetRepositoryProvider);
      await budgets.setMonthlyIncome('2026-11', 60000);
      await budgets.saveBudget(
        BudgetModel(
          category: 'Rent',
          monthYear: '2026-11',
          limitAmount: 40000,
          spentAmount: 0,
        ),
      );
      await repo().savePlan('2026-11');
      final saved = await repo().savedPlan('2026-11');
      expect(saved, isNotNull);
      expect(saved!.needs, 40000);
      expect(saved.wants, 8000);
      expect(saved.savings, 12000);
      expect(saved.incomeSource, IncomeSource.planner);
    });
  });
}
