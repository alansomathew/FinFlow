import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../database/app_database.dart';
import '../../../database/database_provider.dart';
import '../../../services/pro_tier_service.dart';
import '../domain/transaction.dart';
import '../../insights/data/daily_budget_repository.dart';
import 'transaction_repository.dart';

const int kFreeRecurringLimit = 5;

class RecurringRepository {
  final Ref _ref;
  RecurringRepository(this._ref);

  AppDatabase get _db => _ref.read(appDatabaseProvider);

  Future<List<RecurringRule>> getActiveRules() {
    return (_db.select(
      _db.recurringRules,
    )..where((t) => t.isActive.equals(true))).get();
  }

  Future<int> countActiveRules() async => (await getActiveRules()).length;

  /// Free tier is capped at [kFreeRecurringLimit] active rules; Pro is unlimited.
  Future<bool> canAddRule() async {
    final isPro = _ref.read(isProProvider).valueOrNull ?? false;
    if (isPro) return true;
    return (await countActiveRules()) < kFreeRecurringLimit;
  }

  Future<void> addRule({
    required double amount,
    required String category,
    required BudgetBucket bucket,
    required String accountId,
    required String payee,
    required String note,
    required String frequency,
    required DateTime nextDueDate,
  }) async {
    await _db
        .into(_db.recurringRules)
        .insert(
          RecurringRulesCompanion.insert(
            id: const Uuid().v4(),
            amount: amount,
            category: category,
            bucket: bucket.name,
            accountId: accountId,
            payee: payee,
            note: Value(note.isEmpty ? null : note),
            frequency: frequency,
            nextDueDate: nextDueDate,
          ),
        );
  }

  /// Stops a rule: nothing more is posted. Payments already posted stay.
  Future<void> deactivate(String id) async {
    await (_db.update(_db.recurringRules)..where((t) => t.id.equals(id))).write(
      RecurringRulesCompanion(
        isActive: const Value(false),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Changes a rule from its next payment on. Payments already posted are
  /// not touched.
  Future<void> updateRule(
    String id, {
    required double amount,
    required String payee,
    required String frequency,
    required DateTime nextDueDate,
    String? accountId,
  }) async {
    await (_db.update(_db.recurringRules)..where((t) => t.id.equals(id))).write(
      RecurringRulesCompanion(
        amount: Value(amount),
        payee: Value(payee),
        frequency: Value(frequency),
        nextDueDate: Value(nextDueDate),
        accountId: accountId == null ? const Value.absent() : Value(accountId),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  DateTime _advance(DateTime date, String frequency) {
    switch (frequency) {
      case 'daily':
        return date.add(const Duration(days: 1));
      case 'weekly':
        return date.add(const Duration(days: 7));
      case 'monthly':
      default:
        return DateTime(date.year, date.month + 1, date.day);
    }
  }

  /// Materializes every due occurrence of every active rule into a real
  /// transaction, catching up if several periods passed while nothing ran
  /// (e.g. a monthly rule due twice after two months). Runs on app open
  /// and from the background job.
  ///
  /// Each occurrence's id is `{ruleId}_{YYYY-MM-DD}`, so the app and the
  /// background job running at the same time can't post it twice, and an
  /// occurrence the user deleted isn't posted again.
  Future<int> materializeDueRules() async {
    final txRepo = _ref.read(transactionRepositoryProvider);
    final rules = await getActiveRules();
    final now = _ref.read(clockProvider)();
    var materialized = 0;

    for (final rule in rules) {
      var nextDue = rule.nextDueDate;
      while (!nextDue.isAfter(now)) {
        final bucket = BudgetBucket.values.firstWhere(
          (b) => b.name == rule.bucket,
          orElse: () => BudgetBucket.wants,
        );
        final id = '${rule.id}_${dayKeyOf(nextDue)}';
        if (await txRepo.exists(id)) {
          nextDue = _advance(nextDue, rule.frequency);
          continue;
        }
        await txRepo.addTransaction(
          TransactionModel(
            id: id,
            amount: rule.amount,
            category: rule.category,
            bucket: bucket,
            accountId: rule.accountId,
            date: nextDue,
            payee: rule.payee,
            note: rule.note ?? '',
            isRecurring: true,
          ),
        );
        materialized++;
        nextDue = _advance(nextDue, rule.frequency);
      }
      if (nextDue != rule.nextDueDate) {
        await (_db.update(
          _db.recurringRules,
        )..where((t) => t.id.equals(rule.id))).write(
          RecurringRulesCompanion(
            nextDueDate: Value(nextDue),
            updatedAt: Value(DateTime.now()),
          ),
        );
      }
    }
    return materialized;
  }
}

final recurringRepositoryProvider = Provider<RecurringRepository>((ref) {
  return RecurringRepository(ref);
});

/// Active recurring rules, soonest first. Invalidate after a change.
final recurringRuleListProvider =
    FutureProvider.autoDispose<List<RecurringRule>>((ref) async {
      final rules = await ref
          .read(recurringRepositoryProvider)
          .getActiveRules();
      return rules..sort((a, b) => a.nextDueDate.compareTo(b.nextDueDate));
    });
