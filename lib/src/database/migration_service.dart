import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../features/accounts/data/accounts_repository.dart';
import '../features/budget/data/budget_repository.dart';
import '../features/budget/data/custom_categories_repository.dart';
import '../features/debt/data/debt_repository.dart';
import '../features/goals/data/goals_repository.dart';
import '../features/investments/data/investments_repository.dart';
import '../features/transactions/domain/transaction.dart';
import 'app_database.dart';

/// Result of a guest-to-cloud migration attempt.
enum MigrationResult { success, failed }

class MigrationService {
  static const _batchSize = 450;

  /// Copies all local guest data to Firestore under [uid]. Local data is
  /// left in place either way: on success it stays the phone's copy for
  /// the newly-linked account (repositories read locally and CloudSync
  /// keeps it current); on failure ([MigrationResult.failed]) it's simply
  /// the only copy that still exists, since the Firestore write never
  /// verifiably committed.
  /// The caller should surface a failure rather than silently proceeding
  /// as if the backup succeeded. An upload that hasn't reached the server
  /// within [commitTimeout] (for example offline) also counts as failed.
  static Future<MigrationResult> migrateGuestDataToFirebase(
    String uid, {
    required AppDatabase db,
    FirebaseFirestore? firestore,
    Duration commitTimeout = const Duration(seconds: 30),
  }) async {
    try {
      // Every row to upload, as (collection, document id, data).
      final docs = <(String, String, Map<String, dynamic>)>[];

      // Closed accounts are uploaded too, marked closed, so old
      // transactions on them keep a valid account on other devices.
      for (final row in await db.select(db.accounts).get()) {
        docs.add((
          'accounts',
          row.id,
          {
            ...AccountModel.fromRow(row).toMap(),
            if (row.deletedAt != null) 'closed': true,
          },
        ));
      }
      for (final row in await (db.select(
        db.transactions,
      )..where((t) => t.deletedAt.isNull())).get()) {
        final tx = TransactionModel.fromRow(row);
        docs.add(('transactions', tx.id, tx.toMap()));
      }
      for (final row in await (db.select(
        db.budgets,
      )..where((t) => t.deletedAt.isNull())).get()) {
        final b = BudgetModel.fromRow(row);
        docs.add(('budgets', budgetDocId(b.category, b.monthYear), b.toMap()));
      }
      for (final row in await db.select(db.monthlyIncome).get()) {
        docs.add((
          'monthlyIncome',
          row.monthYear,
          {'month_year': row.monthYear, 'salary_amount': row.salaryAmount},
        ));
      }
      for (final row in await (db.select(
        db.customCategories,
      )..where((t) => t.deletedAt.isNull())).get()) {
        final c = CustomCategoryModel.fromRow(row);
        docs.add(('customCategories', c.id, c.toMap()));
      }
      for (final row in await (db.select(
        db.loans,
      )..where((t) => t.deletedAt.isNull())).get()) {
        final loan = LoanModel.fromRow(row);
        docs.add(('loans', loan.id, loan.toMap()));
      }
      for (final row in await (db.select(
        db.goals,
      )..where((t) => t.deletedAt.isNull())).get()) {
        final goal = GoalModel.fromRow(row);
        docs.add(('goals', goal.id, goal.toMap()));
      }
      for (final row in await (db.select(
        db.investments,
      )..where((t) => t.deletedAt.isNull())).get()) {
        final inv = InvestmentModel.fromRow(row);
        docs.add(('investments', inv.id, inv.toMap()));
      }
      // SMS bodies stay on the phone: raw bank messages are never uploaded.

      debugPrint('Migration started: uploading ${docs.length} documents.');

      final fs = firestore ?? FirebaseFirestore.instance;
      final userDoc = fs.collection('users').doc(uid);

      // Firestore allows at most 500 writes per batch.
      for (var i = 0; i < docs.length; i += _batchSize) {
        final batch = fs.batch();
        for (final (collection, id, data) in docs.skip(i).take(_batchSize)) {
          batch.set(userDoc.collection(collection).doc(id), data);
        }
        // Let this throw on failure — do NOT catch-and-continue. A caught
        // failure here previously fell through to clearAllData() regardless,
        // which deleted the user's only copy of their data. Propagate instead.
        await batch.commit().timeout(commitTimeout);
      }

      // Deliberately NOT clearing local data here: the phone database is
      // the app's source of truth for signed-in users too, and it now holds
      // the same rows under the same ids as Firestore.
      debugPrint("Migration completed successfully!");
      return MigrationResult.success;
    } catch (e) {
      debugPrint("Migration failed, local data left intact: $e");
      return MigrationResult.failed;
    }
  }
}
