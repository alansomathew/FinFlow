import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../database/app_database.dart';
import '../../../database/database_provider.dart';
import '../../../database/soft_delete.dart';
import '../../auth/data/auth_repository.dart';
import '../domain/transaction.dart';

class TransactionRepository {
  final Ref _ref;
  TransactionRepository(this._ref);

  AppDatabase get _db => _ref.read(appDatabaseProvider);

  Future<List<TransactionModel>> getTransactions() async {
    final user = _ref.read(authProvider);
    if (user == null || user.isGuest) {
      return _getLocalTransactions();
    } else {
      try {
        final querySnapshot = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .collection('transactions')
            .orderBy('date', descending: true)
            .get();
        return querySnapshot.docs
            .where((doc) => isLiveDocument(doc.data()))
            .map((doc) => TransactionModel.fromMap(doc.data()))
            .toList();
      } catch (e) {
        // Fallback to local SQLite if Firebase is unconfigured or offline
        return _getLocalTransactions();
      }
    }
  }

  Future<List<TransactionModel>> _getLocalTransactions() async {
    final query = _db.select(_db.transactions)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([(t) => OrderingTerm.desc(t.date)]);
    final rows = await query.get();
    return rows.map(TransactionModel.fromRow).toList();
  }

  Future<void> addTransaction(TransactionModel tx) async {
    final user = _ref.read(authProvider);
    if (user == null || user.isGuest) {
      await _upsertLocal(tx);
    } else {
      try {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .collection('transactions')
            .doc(tx.id)
            .set(tx.toMap());
        await _upsertLocal(tx);
      } catch (e) {
        await _upsertLocal(tx);
      }
    }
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
    final user = _ref.read(authProvider);
    if (user == null || user.isGuest) {
      await _updateLocal(newTx);
    } else {
      try {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .collection('transactions')
            .doc(newTx.id)
            .set(newTx.toMap());
        await _updateLocal(newTx);
      } catch (e) {
        await _updateLocal(newTx);
      }
    }
  }

  Future<void> _updateLocal(TransactionModel newTx) async {
    await (_db.update(
      _db.transactions,
    )..where((t) => t.id.equals(newTx.id))).write(newTx.toCompanion());
  }

  Future<void> deleteTransaction(String id) async {
    final user = _ref.read(authProvider);
    if (user == null || user.isGuest) {
      await _deleteLocal(id);
    } else {
      try {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .collection('transactions')
            .doc(id)
            .set(softDeleteFields(), SetOptions(merge: true));
        await _deleteLocal(id);
      } catch (e) {
        await _deleteLocal(id);
      }
    }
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
  TransactionListNotifier(this._repo) : super(const AsyncValue.loading()) {
    refresh();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    try {
      final list = await _repo.getTransactions();
      state = AsyncValue.data(list);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
    }
  }

  Future<void> add(TransactionModel tx) async {
    await _repo.addTransaction(tx);
    await refresh();
  }

  Future<void> update(TransactionModel oldTx, TransactionModel newTx) async {
    await _repo.updateTransaction(oldTx, newTx);
    await refresh();
  }

  Future<void> remove(String id) async {
    await _repo.deleteTransaction(id);
    await refresh();
  }
}

final transactionListProvider =
    StateNotifierProvider<
      TransactionListNotifier,
      AsyncValue<List<TransactionModel>>
    >((ref) {
      final repo = ref.watch(transactionRepositoryProvider);
      return TransactionListNotifier(repo);
    });
