import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../database/app_database.dart';
import '../../../database/database_provider.dart';
import '../../../sync/cloud_writer.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../budget/data/budget_repository.dart';
import '../../insights/application/daily_budget_controller.dart';
import '../domain/transaction.dart';

class TransactionRepository {
  final Ref _ref;
  TransactionRepository(this._ref);

  AppDatabase get _db => _ref.read(appDatabaseProvider);
  CloudWriter? get _cloud => _ref.read(cloudWriterProvider);
  static const _collection = 'transactions';

  /// Every live transaction on this phone, newest first. Signed-in users'
  /// changes from other devices arrive here through CloudSync, so this
  /// never waits on the network.
  Future<List<TransactionModel>> getTransactions() async {
    final query = _db.select(_db.transactions)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([(t) => OrderingTerm.desc(t.date)]);
    final rows = await query.get();
    return rows.map(TransactionModel.fromRow).toList();
  }

  /// Whether a transaction with [id] was ever saved on this phone,
  /// including one the user deleted. Scheduled posting checks this so a
  /// due item is posted once, and isn't brought back after a delete.
  Future<bool> exists(String id) async {
    final row =
        await (_db.selectOnly(_db.transactions)
              ..addColumns([_db.transactions.id])
              ..where(_db.transactions.id.equals(id)))
            .getSingleOrNull();
    return row != null;
  }

  Future<void> addTransaction(TransactionModel tx) async {
    await _upsertLocal(tx);
    _cloud?.set(_collection, tx.id, tx.toMap());
  }

  /// Account balances are derived from transactions (opening balance plus
  /// every transaction on the account), so saving a transaction only
  /// writes the transaction itself.
  Future<void> _upsertLocal(TransactionModel tx) async {
    await _db.into(_db.transactions).insertOnConflictUpdate(tx.toCompanion());
  }

  Future<void> updateTransaction(
    TransactionModel oldTx,
    TransactionModel newTx,
  ) async {
    await _updateLocal(newTx);
    _cloud?.set(_collection, newTx.id, newTx.toMap());
  }

  Future<void> _updateLocal(TransactionModel newTx) async {
    await (_db.update(
      _db.transactions,
    )..where((t) => t.id.equals(newTx.id))).write(newTx.toCompanion());
  }

  Future<void> deleteTransaction(String id) async {
    await _deleteLocal(id);
    _cloud?.markDeleted(_collection, id);
  }

  Future<void> _deleteLocal(String id) async {
    final now = DateTime.now();
    await (_db.update(_db.transactions)..where((t) => t.id.equals(id))).write(
      TransactionsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  }
}

final transactionRepositoryProvider = Provider<TransactionRepository>((ref) {
  return TransactionRepository(ref);
});

class TransactionListNotifier
    extends StateNotifier<AsyncValue<List<TransactionModel>>> {
  final TransactionRepository _repo;

  /// Runs after each add, edit or delete made on this phone (the daily
  /// budget's overspend check). Not awaited: the save is done either way.
  final Future<void> Function()? afterSave;

  /// Reloads what a transaction changes elsewhere (account balances,
  /// budget spending), so every screen shows the save at once. Awaited.
  final Future<void> Function()? afterChange;

  TransactionListNotifier(this._repo, {this.afterSave, this.afterChange})
    : super(const AsyncValue.loading()) {
    refresh();
  }

  Future<void> _changed() async {
    await refresh();
    final hook = afterChange;
    if (hook != null) await hook();
  }

  void _saved() {
    final hook = afterSave;
    if (hook != null) unawaited(hook());
  }

  Future<void> refresh() async {
    // Keep showing the current list while it reloads, so a save never
    // flashes a spinner or loses the scroll position.
    if (!state.hasValue) state = const AsyncValue.loading();
    try {
      final list = await _repo.getTransactions();
      state = AsyncValue.data(list);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
    }
  }

  Future<void> add(TransactionModel tx) async {
    await _repo.addTransaction(tx);
    await _changed();
    _saved();
  }

  Future<void> update(TransactionModel oldTx, TransactionModel newTx) async {
    await _repo.updateTransaction(oldTx, newTx);
    await _changed();
    _saved();
  }

  Future<void> remove(String id) async {
    await _repo.deleteTransaction(id);
    await _changed();
    _saved();
  }
}

final transactionListProvider =
    StateNotifierProvider<
      TransactionListNotifier,
      AsyncValue<List<TransactionModel>>
    >((ref) {
      final repo = ref.watch(transactionRepositoryProvider);
      return TransactionListNotifier(
        repo,
        afterSave: () async {
          await ref.read(dailyBudgetControllerProvider).checkAfterSave();
        },
        afterChange: () async {
          await Future.wait([
            ref.read(accountListProvider.notifier).refresh(),
            ref.read(budgetListProvider.notifier).refresh(),
          ]);
        },
      );
    });
