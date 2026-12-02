import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../database/database_provider.dart';
import '../database/soft_delete.dart';
import '../features/accounts/data/accounts_repository.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/budget/data/budget_repository.dart';
import '../features/budget/data/custom_categories_repository.dart';
import '../features/debt/data/debt_repository.dart';
import '../features/goals/data/goals_repository.dart';
import '../features/investments/data/investments_repository.dart';
import '../features/transactions/data/transaction_repository.dart';
import '../features/transactions/domain/transaction.dart';

/// One Firestore document change as CloudSync applies it. [data] is null
/// when the document was removed from the server.
class CloudDoc {
  const CloudDoc(this.id, this.data);

  final String id;
  final Map<String, dynamic>? data;
}

/// Every per-user collection CloudSync mirrors into the phone database.
/// Accounts come first: transactions point at accounts.
const syncedCollections = [
  'accounts',
  'transactions',
  'budgets',
  'monthlyIncome',
  'customCategories',
  'loans',
  'goals',
  'investments',
];

/// Copies cloud documents of [collection] into the phone database.
///
/// A live document is inserted or overwritten (and un-deleted). A document
/// marked deleted, an account marked closed, or a removed document is
/// soft-deleted locally. One bad document is logged and skipped so it
/// can't block the rest. Returns how many documents were applied.
Future<int> applyCloudDocuments(
  AppDatabase db,
  String collection,
  List<CloudDoc> docs,
) async {
  var applied = 0;
  await db.transaction(() async {
    for (final doc in docs) {
      try {
        final data = doc.data;
        final live =
            data != null &&
            isLiveDocument(data) &&
            !(collection == 'accounts' && data['closed'] == true);
        if (live) {
          await _upsert(db, collection, doc.id, data);
        } else {
          await _markDeleted(db, collection, doc.id);
        }
        applied++;
      } catch (e) {
        debugPrint('CloudSync skipped $collection/${doc.id}: $e');
      }
    }
  });
  return applied;
}

/// Uses the document id when the stored 'id' field is missing or empty
/// (older documents written before every model carried its id).
Map<String, dynamic> _withId(String docId, Map<String, dynamic> data) {
  final id = data['id'];
  if (id is String && id.isNotEmpty) return data;
  return {...data, 'id': docId};
}

Future<void> _upsert(
  AppDatabase db,
  String collection,
  String docId,
  Map<String, dynamic> data,
) async {
  const live = Value<DateTime?>(null);
  switch (collection) {
    case 'accounts':
      final c = AccountModel.fromMap(_withId(docId, data)).toCompanion();
      await db
          .into(db.accounts)
          .insertOnConflictUpdate(c.copyWith(deletedAt: live));
    case 'transactions':
      final c = TransactionModel.fromMap(_withId(docId, data)).toCompanion();
      await db
          .into(db.transactions)
          .insertOnConflictUpdate(c.copyWith(deletedAt: live));
    case 'budgets':
      final c = BudgetModel.fromMap(data).toCompanion();
      await db
          .into(db.budgets)
          .insertOnConflictUpdate(c.copyWith(deletedAt: live));
    case 'monthlyIncome':
      final amount = (data['salary_amount'] as num?)?.toDouble();
      if (amount == null) return;
      await db
          .into(db.monthlyIncome)
          .insertOnConflictUpdate(
            MonthlyIncomeCompanion.insert(
              monthYear: (data['month_year'] as String?) ?? docId,
              salaryAmount: amount,
            ),
          );
    case 'customCategories':
      final c = CustomCategoryModel.fromMap(_withId(docId, data)).toCompanion();
      await db
          .into(db.customCategories)
          .insertOnConflictUpdate(c.copyWith(deletedAt: live));
    case 'loans':
      final c = LoanModel.fromMap(_withId(docId, data)).toCompanion();
      await db
          .into(db.loans)
          .insertOnConflictUpdate(c.copyWith(deletedAt: live));
    case 'goals':
      final c = GoalModel.fromMap(_withId(docId, data)).toCompanion();
      await db
          .into(db.goals)
          .insertOnConflictUpdate(c.copyWith(deletedAt: live));
    case 'investments':
      final c = InvestmentModel.fromMap(_withId(docId, data)).toCompanion();
      await db
          .into(db.investments)
          .insertOnConflictUpdate(c.copyWith(deletedAt: live));
  }
}

Future<void> _markDeleted(
  AppDatabase db,
  String collection,
  String docId,
) async {
  final now = DateTime.now();
  final gone = Value<DateTime?>(now);
  final at = Value(now);
  switch (collection) {
    case 'accounts':
      await (db.update(db.accounts)..where((t) => t.id.equals(docId))).write(
        AccountsCompanion(deletedAt: gone, updatedAt: at),
      );
    case 'transactions':
      await (db.update(db.transactions)..where((t) => t.id.equals(docId)))
          .write(TransactionsCompanion(deletedAt: gone, updatedAt: at));
    case 'budgets':
      // Budget document ids are '<category>_<YYYY-MM>' (see budgetDocId).
      final split = docId.lastIndexOf('_');
      if (split <= 0) return;
      final category = docId.substring(0, split);
      final monthYear = docId.substring(split + 1);
      await (db.update(db.budgets)..where(
            (t) => t.category.equals(category) & t.monthYear.equals(monthYear),
          ))
          .write(BudgetsCompanion(deletedAt: gone, updatedAt: at));
    case 'monthlyIncome':
      await (db.delete(
        db.monthlyIncome,
      )..where((t) => t.monthYear.equals(docId))).go();
    case 'customCategories':
      await (db.update(db.customCategories)..where((t) => t.id.equals(docId)))
          .write(CustomCategoriesCompanion(deletedAt: gone, updatedAt: at));
    case 'loans':
      await (db.update(db.loans)..where((t) => t.id.equals(docId))).write(
        LoansCompanion(deletedAt: gone, updatedAt: at),
      );
    case 'goals':
      await (db.update(db.goals)..where((t) => t.id.equals(docId))).write(
        GoalsCompanion(deletedAt: gone, updatedAt: at),
      );
    case 'investments':
      await (db.update(db.investments)..where((t) => t.id.equals(docId))).write(
        InvestmentsCompanion(deletedAt: gone, updatedAt: at),
      );
  }
}

/// Keeps the phone database in step with the signed-in user's cloud data.
///
/// Listens to every synced collection under `users/{uid}`. Each change from
/// another device (or from the server on first sign-in) is copied into the
/// phone database, then the screens showing that data reload. Changes this
/// phone made itself are skipped: they are already in the phone database.
class CloudSync {
  CloudSync(this._ref, this.uid, {this.firestore});

  final Ref _ref;
  final String uid;

  /// Firestore to use; defaults to the app's instance (tests pass a fake).
  final FirebaseFirestore? firestore;
  final _subscriptions = <StreamSubscription<void>>[];
  Future<void> _queue = Future.value();
  bool _disposed = false;

  FirebaseFirestore get _fs => firestore ?? FirebaseFirestore.instance;

  Future<void> start() async {
    // Accounts first, so transactions arriving next find their account.
    final accountsReady = Completer<void>();
    _listen('accounts', onFirst: accountsReady);
    await accountsReady.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {},
    );
    for (final collection in syncedCollections.skip(1)) {
      if (_disposed) return;
      _listen(collection);
    }
  }

  void _listen(String collection, {Completer<void>? onFirst}) {
    if (_disposed) {
      onFirst?.complete();
      return;
    }
    final query = _fs.collection('users').doc(uid).collection(collection);
    final sub = query.snapshots().listen(
      (snapshot) {
        final docs = [
          for (final change in snapshot.docChanges)
            if (!change.doc.metadata.hasPendingWrites)
              CloudDoc(
                change.doc.id,
                change.type == DocumentChangeType.removed
                    ? null
                    : change.doc.data(),
              ),
        ];
        // One snapshot at a time, in arrival order.
        _queue = _queue.then((_) async {
          await _apply(collection, docs);
          if (onFirst != null && !onFirst.isCompleted) onFirst.complete();
        });
      },
      onError: (Object e) {
        debugPrint('CloudSync listener for $collection failed: $e');
        if (onFirst != null && !onFirst.isCompleted) onFirst.complete();
      },
    );
    _subscriptions.add(sub);
  }

  Future<void> _apply(String collection, List<CloudDoc> docs) async {
    if (_disposed || docs.isEmpty) return;
    final db = _ref.read(appDatabaseProvider);
    final applied = await applyCloudDocuments(db, collection, docs);
    if (_disposed || applied == 0) return;
    _refreshScreens(collection);
  }

  void _refreshScreens(String collection) {
    switch (collection) {
      case 'accounts':
        _ref.read(accountListProvider.notifier).refresh();
      case 'transactions':
        // A transaction changes balances and budget spending too.
        _ref.read(transactionListProvider.notifier).refresh();
        _ref.read(accountListProvider.notifier).refresh();
        _ref.read(budgetListProvider.notifier).refresh();
      case 'budgets':
        _ref.read(budgetListProvider.notifier).refresh();
      case 'customCategories':
        _ref.read(customCategoryListProvider.notifier).refresh();
      case 'loans':
        _ref.read(loanListProvider.notifier).refresh();
      case 'goals':
        _ref.read(goalListProvider.notifier).refresh();
      case 'investments':
        _ref.read(investmentListProvider.notifier).refresh();
      case 'monthlyIncome':
        _ref.invalidate(monthlyIncomeProvider);
    }
  }

  void dispose() {
    _disposed = true;
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
  }
}

/// Runs CloudSync while a user is signed in; nothing for a guest.
/// Watched from the app root so it lives as long as the session.
final cloudSyncProvider = Provider<CloudSync?>((ref) {
  final uid = ref.watch(
    authProvider.select(
      (user) => user == null || user.isGuest ? null : user.uid,
    ),
  );
  if (uid == null) return null;
  final sync = CloudSync(ref, uid);
  ref.onDispose(sync.dispose);
  unawaited(sync.start());
  return sync;
});
