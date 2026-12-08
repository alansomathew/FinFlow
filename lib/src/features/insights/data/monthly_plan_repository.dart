import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/app_database.dart';
import '../../../database/database_provider.dart';
import '../../../utils/month_key.dart';
import '../../budget/data/budget_repository.dart';
import '../../debt/data/debt_repository.dart';
import '../../investments/data/investments_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../domain/monthly_plan.dart';

/// What a month's plan is built from, read from the phone database.
class PlanInputs {
  const PlanInputs({
    required this.income,
    required this.incomeSource,
    required this.fixed,
    required this.committedSavings,
  });

  /// Null when there's no planner figure and no income in the last three
  /// months: no plan can be made.
  final double? income;
  final IncomeSource incomeSource;
  final double fixed;
  final double committedSavings;
}

/// Builds and stores monthly plans.
class MonthlyPlanRepository {
  MonthlyPlanRepository(this._ref);

  final Ref _ref;

  AppDatabase get _db => _ref.read(appDatabaseProvider);

  static DateTime _start(String month) {
    final p = month.split('-').map(int.parse).toList();
    return DateTime(p[0], p[1]);
  }

  /// Income, fixed commitments and committed savings for [month].
  ///
  /// - Income: the planner figure, else the median of the last three
  ///   months' income (transfers excluded).
  /// - Fixed: the largest of (a) EMIs of running loans plus recurring
  ///   Needs/Wants bills, (b) the month's fixed-category budget limits and
  ///   (c) last month's fixed-category spending. Taking the largest, not
  ///   the sum, avoids counting rent twice when it's both a budget and a
  ///   recurring rule.
  /// - Committed savings: recurring Savings rules, plus monthly payments
  ///   into investments still running (RD, SIP, PPF, chit instalments).
  Future<PlanInputs> inputsFor(String month) async {
    final start = _start(month);
    final budgets = _ref.read(budgetRepositoryProvider);

    var income = await budgets.getMonthlyIncome(month);
    var source = IncomeSource.planner;
    if (income == null || income <= 0) {
      income = medianIncome([
        for (var k = 1; k <= 3; k++)
          await _incomeIn(
            DateTime(start.year, start.month - k),
            DateTime(start.year, start.month - k + 1),
          ),
      ]);
      source = IncomeSource.median;
    }

    final scheduled = await emisFor(start) + await _recurring(savings: false);

    final envelopes = await budgets.getBudgets(
      monthYear: month == monthKeyOf(DateTime.now()) ? null : month,
    );
    final fixedEnvelopes = envelopes
        .where((b) => TransactionCategory.getByName(b.category).isFixed)
        .fold(0.0, (sum, b) => sum + b.limitAmount);

    final lastMonth = DateTime(start.year, start.month - 1);
    final fixedSpentLastMonth =
        (await budgets.spentByCategory(monthKeyOf(lastMonth))).entries
            .where((e) => TransactionCategory.getByName(e.key).isFixed)
            .fold(0.0, (sum, e) => sum + e.value);

    return PlanInputs(
      income: income,
      incomeSource: source,
      fixed: [scheduled, fixedEnvelopes, fixedSpentLastMonth].reduce(math.max),
      committedSavings:
          await _recurring(savings: true) + await _instalments(start),
    );
  }

  /// The plan for [month], or null when there's no income to plan from.
  Future<MonthlyPlan?> buildPlan(String month) async {
    final inputs = await inputsFor(month);
    final income = inputs.income;
    if (income == null) return null;
    return planMonth(
      period: month,
      income: income,
      incomeSource: inputs.incomeSource,
      fixed: inputs.fixed,
      committedSavings: inputs.committedSavings,
    );
  }

  /// Builds [month]'s plan and stores it (replacing an earlier one).
  Future<MonthlyPlan?> savePlan(String month) async {
    final plan = await buildPlan(month);
    if (plan == null) return null;
    await _db
        .into(_db.monthlyPlans)
        .insertOnConflictUpdate(
          MonthlyPlansCompanion(
            period: Value(plan.period),
            income: Value(plan.income),
            incomeSource: Value(plan.incomeSource.name),
            fixed: Value(plan.fixed),
            needs: Value(plan.needs),
            wants: Value(plan.wants),
            savingsTarget: Value(plan.savings),
            shortfall: Value(plan.shortfall),
            updatedAt: Value(DateTime.now()),
          ),
        );
    return plan;
  }

  /// The stored plan for [month], or null.
  Future<MonthlyPlan?> savedPlan(String month) async {
    final row = await (_db.select(
      _db.monthlyPlans,
    )..where((t) => t.period.equals(month))).getSingleOrNull();
    if (row == null) return null;
    return MonthlyPlan(
      period: row.period,
      income: row.income,
      incomeSource: IncomeSource.values.firstWhere(
        (s) => s.name == row.incomeSource,
        orElse: () => IncomeSource.planner,
      ),
      fixed: row.fixed,
      needs: row.needs,
      wants: row.wants,
      savings: row.savingsTarget,
      shortfall: row.shortfall,
    );
  }

  /// What actually went to Needs, Wants and Savings in [month] (rupees),
  /// transfers and income left out. Savings counts money moved into
  /// investments and savings (SIPs, RD and chit instalments...).
  Future<({double needs, double wants, double savings})> actualsFor(
    String month,
  ) async {
    final start = _start(month);
    final end = DateTime(start.year, start.month + 1);
    final t = _db.transactions;
    final total = t.amount.sum();
    final rows =
        await (_db.selectOnly(t)
              ..addColumns([t.bucket, total])
              ..where(
                t.deletedAt.isNull() &
                    t.date.isBiggerOrEqualValue(start) &
                    t.date.isSmallerThanValue(end),
              )
              ..groupBy([t.bucket]))
            .get();
    double of(BudgetBucket b) {
      for (final r in rows) {
        if (r.read(t.bucket) == b.name) return (r.read(total) ?? 0) / 100;
      }
      return 0;
    }

    return (
      needs: of(BudgetBucket.needs),
      wants: of(BudgetBucket.wants),
      savings: of(BudgetBucket.savings),
    );
  }

  /// Monthly payments into investments (RD, SIP, PPF, chit...) that are
  /// still running in the month starting [monthStart].
  Future<double> _instalments(DateTime monthStart) async {
    final investments = await _ref
        .read(investmentsRepositoryProvider)
        .getInvestments();
    var total = 0.0;
    for (final inv in investments) {
      final amount = inv.monthlyAmount ?? 0;
      if (!inv.kind.monthlyDeposit || amount <= 0) continue;
      final start = DateTime.tryParse(inv.startDate ?? '');
      if (start != null) {
        final first = DateTime(start.year, start.month);
        final tenure = inv.tenureMonths ?? 0;
        final payments = inv.kind.depositMonths != null && tenure > 0
            ? (inv.kind.depositMonths! < tenure
                  ? inv.kind.depositMonths!
                  : tenure)
            : tenure;
        final end = DateTime(start.year, start.month + payments);
        if (monthStart.isBefore(first)) continue;
        if (payments > 0 && !monthStart.isBefore(end)) continue;
      }
      // This month's instalment, with any yearly step-up.
      total += inv.instalmentFor(inv.instalmentIndexOn(monthStart) ?? 0);
    }
    return total;
  }

  Future<double> _incomeIn(DateTime from, DateTime to) async {
    final t = _db.transactions;
    final total = t.amount.sum();
    final row =
        await (_db.selectOnly(t)
              ..addColumns([total])
              ..where(
                t.deletedAt.isNull() &
                    t.bucket.equals(BudgetBucket.income.name) &
                    t.date.isBiggerOrEqualValue(from) &
                    t.date.isSmallerThanValue(to),
              ))
            .getSingle();
    return (row.read(total) ?? 0) / 100;
  }

  /// EMIs of loans still running in the month starting [monthStart]. A
  /// loan whose start date can't be read counts as running.
  Future<double> emisFor(DateTime monthStart) async {
    final loans = await (_db.select(
      _db.loans,
    )..where((l) => l.deletedAt.isNull())).get();
    var total = 0.0;
    for (final loan in loans) {
      final start = DateTime.tryParse(loan.startDate);
      if (start != null) {
        final first = DateTime(start.year, start.month);
        final end = DateTime(start.year, start.month + loan.tenureMonths);
        if (monthStart.isBefore(first) || !monthStart.isBefore(end)) continue;
      }
      total += loan.emiAmount;
    }
    return total;
  }

  /// Active recurring rules as a monthly amount: Savings ones when
  /// [savings], otherwise Needs and Wants ones.
  Future<double> _recurring({required bool savings}) async {
    final rules = await (_db.select(
      _db.recurringRules,
    )..where((r) => r.isActive.equals(true))).get();
    var total = 0.0;
    for (final rule in rules) {
      final isSavings = rule.bucket == BudgetBucket.savings.name;
      final isSpending =
          rule.bucket == BudgetBucket.needs.name ||
          rule.bucket == BudgetBucket.wants.name;
      if (savings ? isSavings : isSpending) {
        total += monthlyEquivalent(rule.amount, rule.frequency);
      }
    }
    return total;
  }
}

final monthlyPlanRepositoryProvider = Provider<MonthlyPlanRepository>(
  (ref) => MonthlyPlanRepository(ref),
);

/// Fixed commitments and committed savings for a month, so the salary
/// planner can show adjusted pools as the user types an income.
final planInputsProvider = FutureProvider.autoDispose
    .family<PlanInputs, String>((ref, month) {
      // Recompute when anything that feeds the plan is saved.
      ref.watch(budgetListProvider);
      ref.watch(loanListProvider);
      ref.watch(investmentListProvider);
      return ref.read(monthlyPlanRepositoryProvider).inputsFor(month);
    });
