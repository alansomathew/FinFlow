import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/app_database.dart';
import '../../../database/database_provider.dart';
import '../../../utils/month_key.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../budget/data/budget_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../domain/health_score.dart';
import 'monthly_plan_repository.dart';

/// Account types that count as liquid savings for the emergency fund.
const liquidAccountTypes = {'bank', 'cash', 'wallet'};

/// Works out and stores the monthly Financial Health Score.
class HealthScoreRepository {
  HealthScoreRepository(this._ref);

  final Ref _ref;

  AppDatabase get _db => _ref.read(appDatabaseProvider);

  static DateTime _start(String month) {
    final p = month.split('-').map(int.parse).toList();
    return DateTime(p[0], p[1]);
  }

  /// The inputs for [month], read from the phone database.
  Future<HealthInputs> inputsFor(String month) async {
    final start = _start(month);
    final end = DateTime(start.year, start.month + 1);
    final budgets = _ref.read(budgetRepositoryProvider);

    final income = await _sum(start, end, [BudgetBucket.income]);
    final expenses = await _sum(start, end, [
      BudgetBucket.needs,
      BudgetBucket.wants,
    ]);

    final envelopes = await budgets.getBudgets(
      monthYear: month == monthKeyOf(DateTime.now()) ? null : month,
    );

    final accounts = await _ref.read(accountsRepositoryProvider).getAccounts();
    final liquid = accounts.where((a) => liquidAccountTypes.contains(a.type));

    // Average Needs over the three months before; this month's so far if
    // there's no history yet.
    final pastNeeds = [
      for (var k = 1; k <= 3; k++)
        await _sum(
          DateTime(start.year, start.month - k),
          DateTime(start.year, start.month - k + 1),
          [BudgetBucket.needs],
        ),
    ].where((v) => v > 0).toList();
    final avgNeeds = pastNeeds.isNotEmpty
        ? pastNeeds.reduce((a, b) => a + b) / pastNeeds.length
        : await _sum(start, end, [BudgetBucket.needs]);

    var investedMonths = 0;
    for (var k = 0; k < 6; k++) {
      final saved = await _sum(
        DateTime(start.year, start.month - k),
        DateTime(start.year, start.month - k + 1),
        [BudgetBucket.savings],
      );
      if (saved > 0) investedMonths++;
    }

    return HealthInputs(
      income: income > 0 ? income : null,
      expenses: expenses,
      envelopes: [
        for (final b in envelopes)
          (category: b.category, limit: b.limitAmount, spent: b.spentAmount),
      ],
      liquidSavings: liquid.isEmpty
          ? null
          : liquid.fold<double>(0, (s, a) => s + a.balance),
      avgMonthlyNeeds: avgNeeds > 0 ? avgNeeds : null,
      emiTotal: await _ref.read(monthlyPlanRepositoryProvider).emisFor(start),
      investedMonthsOfLastSix: investedMonths,
    );
  }

  Future<HealthScore> scoreFor(String month) async =>
      computeHealthScore(await inputsFor(month));

  /// Scores [month] and stores it (replacing an earlier score for it).
  Future<HealthScore> saveScore(String month) async {
    final s = await scoreFor(month);
    final score = s.score;
    if (score != null) {
      double? part(HealthComponent c) => s.components[c];
      await _db
          .into(_db.healthScores)
          .insertOnConflictUpdate(
            HealthScoresCompanion(
              period: Value(month),
              score: Value(score),
              savingsRate: Value(part(HealthComponent.savingsRate)),
              budgetAdherence: Value(part(HealthComponent.budgetAdherence)),
              emergencyFund: Value(part(HealthComponent.emergencyFund)),
              debtLoad: Value(part(HealthComponent.debtLoad)),
              investmentConsistency: Value(
                part(HealthComponent.investmentConsistency),
              ),
              updatedAt: Value(DateTime.now()),
            ),
          );
    }
    return s;
  }

  /// Stored scores for the 12 months up to and including [month], oldest
  /// first. Months without a score are skipped.
  Future<List<({String period, int score})>> trend(String month) async {
    final start = _start(month);
    final from = monthKeyOf(DateTime(start.year, start.month - 11));
    final rows =
        await (_db.select(_db.healthScores)
              ..where(
                (r) =>
                    r.period.isBiggerOrEqualValue(from) &
                    r.period.isSmallerOrEqualValue(month),
              )
              ..orderBy([(r) => OrderingTerm.asc(r.period)]))
            .get();
    return [for (final r in rows) (period: r.period, score: r.score)];
  }

  Future<double> _sum(
    DateTime from,
    DateTime to,
    List<BudgetBucket> buckets,
  ) async {
    final t = _db.transactions;
    final total = t.amount.sum();
    final row =
        await (_db.selectOnly(t)
              ..addColumns([total])
              ..where(
                t.deletedAt.isNull() &
                    t.bucket.isIn([for (final b in buckets) b.name]) &
                    t.date.isBiggerOrEqualValue(from) &
                    t.date.isSmallerThanValue(to),
              ))
            .getSingle();
    return (row.read(total) ?? 0) / 100;
  }
}

final healthScoreRepositoryProvider = Provider<HealthScoreRepository>(
  (ref) => HealthScoreRepository(ref),
);
