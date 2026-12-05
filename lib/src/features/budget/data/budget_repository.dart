import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../database/app_database.dart';
import '../../../database/database_provider.dart';
import '../../../sync/cloud_writer.dart';
import '../../../utils/month_key.dart';
import '../../transactions/domain/transaction.dart';

class BudgetModel {
  final String category;
  final String monthYear; // 'YYYY-MM'
  final double limitAmount;

  /// Always derived live from real transactions by [BudgetRepository] --
  /// never stored. A budget row only ever holds a *limit*; how much of it
  /// has been spent is computed fresh every read, so it can never drift out
  /// of sync with the ledger the way a manually maintained running total did
  /// before (nothing updated it when a real transaction was added/edited).
  final double spentAmount;

  /// Unspent money carries into next month's limit instead of resetting
  /// (applied when the month's budgets are carried forward on the 1st).
  final bool rolloverEnabled;

  /// The part of [limitAmount] carried in from last month. The user's own
  /// limit is [baseLimit].
  final double carriedIn;

  BudgetModel({
    required this.category,
    required this.monthYear,
    required this.limitAmount,
    required this.spentAmount,
    this.rolloverEnabled = false,
    this.carriedIn = 0.0,
  });

  /// The limit the user set, without last month's carried-in money.
  double get baseLimit => limitAmount - carriedIn;

  Map<String, dynamic> toMap() {
    return {
      'category': category,
      'month_year': monthYear,
      'limit_amount': limitAmount,
      'rollover_enabled': rolloverEnabled,
      'carried_in': carriedIn,
    };
  }

  factory BudgetModel.fromMap(Map<String, dynamic> map) {
    return BudgetModel(
      category: map['category'] ?? '',
      monthYear: map['month_year'] ?? '',
      limitAmount: (map['limit_amount'] as num?)?.toDouble() ?? 0.0,
      spentAmount: 0.0,
      rolloverEnabled: map['rollover_enabled'] ?? false,
      carriedIn: (map['carried_in'] as num?)?.toDouble() ?? 0.0,
    );
  }

  factory BudgetModel.fromRow(Budget row) {
    return BudgetModel(
      category: row.category,
      monthYear: row.monthYear,
      limitAmount: row.limitAmount,
      spentAmount: 0.0,
      rolloverEnabled: row.rolloverEnabled,
      carriedIn: row.carriedIn,
    );
  }

  BudgetsCompanion toCompanion() {
    return BudgetsCompanion(
      category: Value(category),
      monthYear: Value(monthYear),
      limitAmount: Value(limitAmount),
      rolloverEnabled: Value(rolloverEnabled),
      carriedIn: Value(carriedIn),
      // Saving an item always makes it live again.
      deletedAt: const Value(null),
      updatedAt: Value(DateTime.now()),
    );
  }

  BudgetModel copyWith({
    double? limitAmount,
    double? spentAmount,
    bool? rolloverEnabled,
  }) {
    return BudgetModel(
      category: category,
      monthYear: monthYear,
      limitAmount: limitAmount ?? this.limitAmount,
      spentAmount: spentAmount ?? this.spentAmount,
      rolloverEnabled: rolloverEnabled ?? this.rolloverEnabled,
      carriedIn: carriedIn,
    );
  }

  // Value equality by (category, monthYear) -- its composite primary key --
  // not the default identity equality. getBudgets() builds brand-new
  // BudgetModel instances on every call (spentAmount is always recomputed),
  // and the envelope-transfer dropdown holds a selected BudgetModel that
  // must stay "==" to something in a possibly-rebuilt items list, or
  // Flutter throws "There should be exactly one item with [DropdownButton]'s
  // value".
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BudgetModel &&
          other.category == category &&
          other.monthYear == monthYear);

  @override
  int get hashCode => Object.hash(category, monthYear);
}

double _roundPaise(double rupees) => (rupees * 100).round() / 100;

/// Firestore document id for one category's budget in one month.
String budgetDocId(String category, String monthYear) =>
    '${category}_$monthYear';

class BudgetRepository {
  final Ref _ref;
  BudgetRepository(this._ref);

  AppDatabase get _db => _ref.read(appDatabaseProvider);
  CloudWriter? get _cloud => _ref.read(cloudWriterProvider);
  static const _collection = 'budgets';

  /// Returns [monthYear]'s budgets (defaults to the current month) with
  /// spentAmount derived live from real transactions. If no rows exist yet
  /// for the *current* month but the previous month has some, lazily
  /// carries the limits forward -- the client-side half of "budgets reset
  /// on the 1st": the limit persists across months, and spent naturally
  /// starts at zero because a new month has no transactions yet, with no
  /// explicit reset write needed for that part at all. Carry-forward is
  /// only attempted for the current month (not arbitrary past months
  /// requested for history) so viewing history never mutates data.
  Future<List<BudgetModel>> getBudgets({String? monthYear}) async {
    final isCurrentMonth = monthYear == null;
    final targetMonth = monthYear ?? monthKeyOf(DateTime.now());

    var limits = await _getLimits(targetMonth);
    if (limits.isEmpty && isCurrentMonth) {
      limits = await _carryForwardFromPreviousMonth(targetMonth);
    }
    if (limits.isEmpty) return [];

    final spent = await spentByCategory(targetMonth);
    return limits
        .map((b) => b.copyWith(spentAmount: spent[b.category] ?? 0.0))
        .toList();
  }

  /// Total spent per category in [monthYear] ('YYYY-MM', local time), in
  /// rupees. Summed by SQLite over one month's rows instead of loading
  /// every transaction: only needs, wants and savings count (not income
  /// or transfers), deleted rows excluded. Amounts are integer paise in
  /// the database, so the sums are exact.
  Future<Map<String, double>> spentByCategory(String monthYear) async {
    final parts = monthYear.split('-');
    final start = DateTime(int.parse(parts[0]), int.parse(parts[1]));
    final end = DateTime(start.year, start.month + 1);

    final t = _db.transactions;
    final total = t.amount.sum();
    final rows =
        await (_db.selectOnly(t)
              ..addColumns([t.category, total])
              ..where(
                t.deletedAt.isNull() &
                    t.date.isBiggerOrEqualValue(start) &
                    t.date.isSmallerThanValue(end) &
                    t.bucket.isIn(_spendingBuckets),
              )
              ..groupBy([t.category]))
            .get();
    return {
      for (final row in rows)
        row.read(t.category)!: (row.read(total) ?? 0) / 100,
    };
  }

  static final _spendingBuckets = [
    BudgetBucket.needs.name,
    BudgetBucket.wants.name,
    BudgetBucket.savings.name,
  ];

  Future<List<String>> getAvailableMonths() async {
    final rows =
        await (_db.selectOnly(_db.budgets)
              ..addColumns([_db.budgets.monthYear])
              ..where(_db.budgets.deletedAt.isNull())
              ..groupBy([_db.budgets.monthYear]))
            .get();
    final months = rows.map((r) => r.read(_db.budgets.monthYear)!).toList();
    months.sort((a, b) => b.compareTo(a));
    return months;
  }

  /// The salary/income figure entered for [monthYear] via the Salary-Based
  /// 50/30/20 Planner, or null if none has been saved yet. Read from the
  /// phone database; CloudSync keeps it current with other devices.
  Future<double?> getMonthlyIncome(String monthYear) async {
    final row = await (_db.select(
      _db.monthlyIncome,
    )..where((t) => t.monthYear.equals(monthYear))).getSingleOrNull();
    return row?.salaryAmount;
  }

  Future<void> setMonthlyIncome(String monthYear, double amount) async {
    await _setLocalMonthlyIncome(monthYear, amount);
    _cloud?.set('monthlyIncome', monthYear, {
      'month_year': monthYear,
      'salary_amount': amount,
    });
  }

  Future<void> _setLocalMonthlyIncome(String monthYear, double amount) async {
    await _db
        .into(_db.monthlyIncome)
        .insertOnConflictUpdate(
          MonthlyIncomeCompanion.insert(
            monthYear: monthYear,
            salaryAmount: amount,
          ),
        );
  }

  Future<List<BudgetModel>> _getLimits(String monthYear) async {
    final rows =
        await (_db.select(_db.budgets)..where(
              (t) => t.deletedAt.isNull() & t.monthYear.equals(monthYear),
            ))
            .get();
    return rows.map(BudgetModel.fromRow).toList();
  }

  Future<List<BudgetModel>> _carryForwardFromPreviousMonth(
    String targetMonth,
  ) async {
    final prevMonth = _previousMonthKey(targetMonth);
    final prevLimits = await _getLimits(prevMonth);
    if (prevLimits.isEmpty) return [];
    final prevSpent = await spentByCategory(prevMonth);

    final carried = <BudgetModel>[];
    for (final prev in prevLimits) {
      // With rollover, last month's unspent money (never a negative
      // amount) is added on top of the user's own limit. The own limit is
      // kept apart so carried money doesn't compound month after month.
      final unspent = prev.rolloverEnabled
          ? _roundPaise(
              math.max(0.0, prev.limitAmount - (prevSpent[prev.category] ?? 0)),
            )
          : 0.0;
      final budget = BudgetModel(
        category: prev.category,
        monthYear: targetMonth,
        limitAmount: _roundPaise(prev.baseLimit + unspent),
        spentAmount: 0.0,
        rolloverEnabled: prev.rolloverEnabled,
        carriedIn: unspent,
      );
      await saveBudget(budget);
      carried.add(budget);
    }
    return carried;
  }

  String _previousMonthKey(String monthYear) {
    final parts = monthYear.split('-');
    var year = int.parse(parts[0]);
    var month = int.parse(parts[1]) - 1;
    if (month == 0) {
      month = 12;
      year -= 1;
    }
    return '$year-${month.toString().padLeft(2, '0')}';
  }

  Future<void> saveBudget(BudgetModel budget) async {
    await _upsertLocal(budget);
    _cloud?.set(
      _collection,
      budgetDocId(budget.category, budget.monthYear),
      budget.toMap(),
    );
  }

  Future<void> _upsertLocal(BudgetModel budget) async {
    await _db.into(_db.budgets).insertOnConflictUpdate(budget.toCompanion());
  }

  Future<void> deleteBudget(String category, String monthYear) async {
    await _deleteLocal(category, monthYear);
    _cloud?.markDeleted(_collection, budgetDocId(category, monthYear));
  }

  Future<void> _deleteLocal(String category, String monthYear) async {
    final now = DateTime.now();
    await (_db.update(_db.budgets)..where(
          (t) => t.category.equals(category) & t.monthYear.equals(monthYear),
        ))
        .write(BudgetsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
  }
}

/// The income saved for a month ('YYYY-MM') via the salary planner, or
/// null. Invalidated when it's saved here or synced from another device.
final monthlyIncomeProvider = FutureProvider.family<double?, String>((
  ref,
  monthYear,
) {
  return ref.watch(budgetRepositoryProvider).getMonthlyIncome(monthYear);
});

final budgetRepositoryProvider = Provider<BudgetRepository>((ref) {
  return BudgetRepository(ref);
});

class BudgetListNotifier extends StateNotifier<AsyncValue<List<BudgetModel>>> {
  final BudgetRepository _repo;
  BudgetListNotifier(this._repo) : super(const AsyncValue.loading()) {
    refresh();
  }

  Future<void> refresh() async {
    // Keep showing the current list while it reloads, so a save never
    // flashes a spinner or loses the scroll position.
    if (!state.hasValue) state = const AsyncValue.loading();
    try {
      final list = await _repo.getBudgets();
      state = AsyncValue.data(list);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
    }
  }

  /// Saves a month's limit. [carriedIn] keeps the part of [limit] that
  /// came from last month's rollover, so editing a limit doesn't turn
  /// carried money into the user's own limit for next month.
  Future<void> setLimit(
    String category,
    double limit,
    String monthYear, {
    bool rolloverEnabled = false,
    double carriedIn = 0.0,
  }) async {
    final budget = BudgetModel(
      category: category,
      monthYear: monthYear,
      limitAmount: limit,
      spentAmount: 0.0,
      rolloverEnabled: rolloverEnabled,
      carriedIn: carriedIn.clamp(0.0, limit),
    );
    await _repo.saveBudget(budget);
    await refresh();
  }

  Future<void> remove(String category, String monthYear) async {
    await _repo.deleteBudget(category, monthYear);
    await refresh();
  }
}

final budgetListProvider =
    StateNotifierProvider<BudgetListNotifier, AsyncValue<List<BudgetModel>>>((
      ref,
    ) {
      final repo = ref.watch(budgetRepositoryProvider);
      return BudgetListNotifier(repo);
    });
