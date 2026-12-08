import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../database/app_database.dart';
import '../../../database/database_provider.dart';
import '../../../sync/cloud_writer.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../transactions/domain/transaction.dart';
import 'budget_repository.dart';

class CustomCategoryModel {
  final String id;
  final String name;
  final String icon;
  final String colorHex;
  final BudgetBucket bucket;

  CustomCategoryModel({
    required this.id,
    required this.name,
    required this.icon,
    required this.colorHex,
    required this.bucket,
  });

  TransactionCategory toTransactionCategory() => TransactionCategory(
    name: name,
    icon: icon,
    bucket: bucket,
    colorHex: colorHex,
  );

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'icon': icon,
      'color_hex': colorHex,
      'bucket': bucket.name,
    };
  }

  factory CustomCategoryModel.fromMap(Map<String, dynamic> map) {
    return CustomCategoryModel(
      id: map['id'] ?? '',
      name: map['name'] ?? '',
      icon: map['icon'] ?? '📝',
      colorHex: map['color_hex'] ?? '#6366F1',
      bucket: BudgetBucket.values.firstWhere(
        (b) => b.name == map['bucket'],
        orElse: () => BudgetBucket.wants,
      ),
    );
  }

  factory CustomCategoryModel.fromRow(CustomCategory row) {
    return CustomCategoryModel(
      id: row.id,
      name: row.name,
      icon: row.icon,
      colorHex: row.colorHex,
      bucket: BudgetBucket.values.firstWhere(
        (b) => b.name == row.bucket,
        orElse: () => BudgetBucket.wants,
      ),
    );
  }

  CustomCategoriesCompanion toCompanion() {
    return CustomCategoriesCompanion(
      id: Value(id),
      name: Value(name),
      icon: Value(icon),
      colorHex: Value(colorHex),
      bucket: Value(bucket.name),
      updatedAt: Value(DateTime.now()),
    );
  }

  // Value equality by name, matching TransactionCategory -- a custom
  // category and its TransactionCategory projection need to compare equal
  // wherever both end up in the same dropdown-style items list.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CustomCategoryModel && other.name == name);

  @override
  int get hashCode => name.hashCode;
}

class CustomCategoriesRepository {
  final Ref _ref;
  CustomCategoriesRepository(this._ref);

  AppDatabase get _db => _ref.read(appDatabaseProvider);
  CloudWriter? get _cloud => _ref.read(cloudWriterProvider);

  Future<List<CustomCategoryModel>> getCustomCategories() async {
    final rows = await (_db.select(
      _db.customCategories,
    )..where((t) => t.deletedAt.isNull())).get();
    return rows.map(CustomCategoryModel.fromRow).toList();
  }

  Future<void> saveCustomCategory(CustomCategoryModel category) async {
    await _upsertLocal(category);
    _cloud?.set('customCategories', category.id, category.toMap());
  }

  Future<void> _upsertLocal(CustomCategoryModel category) async {
    await _db
        .into(_db.customCategories)
        .insertOnConflictUpdate(category.toCompanion());
  }

  /// Renames [category] everywhere it is used: its transactions, budgets
  /// and recurring payments follow the new name. Returns how many
  /// transactions moved.
  Future<int> rename(CustomCategoryModel category, String newName) async {
    final name = newName.trim();
    await saveCustomCategory(
      CustomCategoryModel(
        id: category.id,
        name: name,
        icon: category.icon,
        colorHex: category.colorHex,
        bucket: category.bucket,
      ),
    );
    final moved = await _moveTransactions(category.name, name, null);
    await _moveBudgets(category.name, name);
    await _moveRecurring(category.name, name, null);
    return moved;
  }

  /// Deletes [category]. Its transactions and recurring payments move to
  /// [moveTo] (taking that category's Needs/Wants/Savings group); its
  /// budgets are removed. Returns how many transactions moved.
  Future<int> delete(
    CustomCategoryModel category,
    TransactionCategory moveTo,
  ) async {
    final moved = await _moveTransactions(
      category.name,
      moveTo.name,
      moveTo.bucket,
    );
    await _moveRecurring(category.name, moveTo.name, moveTo.bucket);
    final budgets = _ref.read(budgetRepositoryProvider);
    for (final b in await _budgetRows(category.name)) {
      await budgets.deleteBudget(b.category, b.monthYear);
    }
    final now = DateTime.now();
    await (_db.update(
      _db.customCategories,
    )..where((t) => t.id.equals(category.id))).write(
      CustomCategoriesCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
    _cloud?.markDeleted('customCategories', category.id);
    return moved;
  }

  Future<int> _moveTransactions(
    String from,
    String to,
    BudgetBucket? bucket,
  ) async {
    final rows = await (_db.select(
      _db.transactions,
    )..where((t) => t.category.equals(from) & t.deletedAt.isNull())).get();
    final repo = _ref.read(transactionRepositoryProvider);
    for (final row in rows) {
      final old = TransactionModel.fromRow(row);
      final newBucket = old.isTransfer ? null : bucket;
      await repo.updateTransaction(
        old,
        TransactionModel.fromMap({
          ...old.toMap(),
          'category': to,
          'bucket': ?newBucket?.name,
        }),
      );
    }
    return rows.length;
  }

  Future<List<Budget>> _budgetRows(String category) => (_db.select(
    _db.budgets,
  )..where((t) => t.category.equals(category) & t.deletedAt.isNull())).get();

  Future<void> _moveBudgets(String from, String to) async {
    final budgets = _ref.read(budgetRepositoryProvider);
    for (final row in await _budgetRows(from)) {
      final b = BudgetModel.fromRow(row);
      await budgets.saveBudget(
        BudgetModel(
          category: to,
          monthYear: b.monthYear,
          limitAmount: b.limitAmount,
          spentAmount: 0,
          rolloverEnabled: b.rolloverEnabled,
          carriedIn: b.carriedIn,
        ),
      );
      await budgets.deleteBudget(from, b.monthYear);
    }
  }

  Future<void> _moveRecurring(
    String from,
    String to,
    BudgetBucket? bucket,
  ) async {
    await (_db.update(
      _db.recurringRules,
    )..where((t) => t.category.equals(from))).write(
      RecurringRulesCompanion(
        category: Value(to),
        bucket: bucket == null ? const Value.absent() : Value(bucket.name),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }
}

final customCategoriesRepositoryProvider = Provider<CustomCategoriesRepository>(
  (ref) {
    return CustomCategoriesRepository(ref);
  },
);

class CustomCategoryListNotifier
    extends StateNotifier<AsyncValue<List<CustomCategoryModel>>> {
  final CustomCategoriesRepository _repo;
  CustomCategoryListNotifier(this._repo) : super(const AsyncValue.loading()) {
    refresh();
  }

  Future<void> refresh() async {
    // Keep showing the current list while it reloads, so a save never
    // flashes a spinner or loses the scroll position.
    if (!state.hasValue) state = const AsyncValue.loading();
    try {
      final list = await _repo.getCustomCategories();
      TransactionCategory.updateCustomRegistry(
        list.map((c) => c.toTransactionCategory()).toList(),
      );
      state = AsyncValue.data(list);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
    }
  }

  Future<void> add(CustomCategoryModel category) async {
    await _repo.saveCustomCategory(category);
    await refresh();
  }

  Future<int> rename(CustomCategoryModel category, String newName) async {
    final moved = await _repo.rename(category, newName);
    await refresh();
    return moved;
  }

  Future<int> delete(
    CustomCategoryModel category,
    TransactionCategory moveTo,
  ) async {
    final moved = await _repo.delete(category, moveTo);
    await refresh();
    return moved;
  }
}

final customCategoryListProvider =
    StateNotifierProvider<
      CustomCategoryListNotifier,
      AsyncValue<List<CustomCategoryModel>>
    >((ref) {
      final repo = ref.watch(customCategoriesRepositoryProvider);
      return CustomCategoryListNotifier(repo);
    });
