import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../database/app_database.dart';
import '../../../database/database_provider.dart';
import '../../../services/pro_tier_service.dart';
import '../../../sync/cloud_writer.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../budget/data/budget_repository.dart';
import '../../insights/data/daily_budget_repository.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../domain/loan_progress.dart';

export '../domain/loan_progress.dart' show emiDueDate;

const int kFreeLoanLimit = 2;

class LoanModel {
  final String id;
  final String lenderName;
  final double loanAmount;
  final double interestRate; // Annual %
  final int tenureMonths;
  final String startDate;
  final double emiAmount;
  final String debitAccountId;

  /// True for a credit-card EMI (a purchase converted to installments)
  /// rather than a standalone bank loan -- [debitAccountId] is then the
  /// credit card account whose statement includes this EMI.
  final bool isCardEmi;

  LoanModel({
    required this.id,
    required this.lenderName,
    required this.loanAmount,
    required this.interestRate,
    required this.tenureMonths,
    required this.startDate,
    required this.emiAmount,
    required this.debitAccountId,
    this.isCardEmi = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'lender_name': lenderName,
      'loan_amount': loanAmount,
      'interest_rate': interestRate,
      'tenure_months': tenureMonths,
      'start_date': startDate,
      'emi_amount': emiAmount,
      'debit_account_id': debitAccountId,
      'is_card_emi': isCardEmi,
    };
  }

  factory LoanModel.fromMap(Map<String, dynamic> map) {
    return LoanModel(
      id: map['id'] ?? '',
      lenderName: map['lender_name'] ?? '',
      loanAmount: (map['loan_amount'] as num?)?.toDouble() ?? 0.0,
      interestRate: (map['interest_rate'] as num?)?.toDouble() ?? 0.0,
      tenureMonths: map['tenure_months'] as int? ?? 12,
      startDate: map['start_date'] ?? '',
      emiAmount: (map['emi_amount'] as num?)?.toDouble() ?? 0.0,
      debitAccountId: map['debit_account_id'] ?? '',
      isCardEmi: map['is_card_emi'] ?? false,
    );
  }

  factory LoanModel.fromRow(Loan row) {
    return LoanModel(
      id: row.id,
      lenderName: row.lenderName,
      loanAmount: row.loanAmount,
      interestRate: row.interestRate,
      tenureMonths: row.tenureMonths,
      startDate: row.startDate,
      emiAmount: row.emiAmount,
      debitAccountId: row.debitAccountId,
      isCardEmi: row.isCardEmi,
    );
  }

  LoansCompanion toCompanion() {
    return LoansCompanion(
      id: Value(id),
      lenderName: Value(lenderName),
      loanAmount: Value(loanAmount),
      interestRate: Value(interestRate),
      tenureMonths: Value(tenureMonths),
      startDate: Value(startDate),
      emiAmount: Value(emiAmount),
      debitAccountId: Value(debitAccountId),
      isCardEmi: Value(isCardEmi),
      // Saving an item always makes it live again.
      deletedAt: const Value(null),
      updatedAt: Value(DateTime.now()),
    );
  }
}

class DebtRepository {
  final Ref _ref;
  DebtRepository(this._ref);

  AppDatabase get _db => _ref.read(appDatabaseProvider);
  CloudWriter? get _cloud => _ref.read(cloudWriterProvider);
  static const _collection = 'loans';

  Future<List<LoanModel>> getLoans() async {
    final rows = await (_db.select(
      _db.loans,
    )..where((t) => t.deletedAt.isNull())).get();
    return rows.map(LoanModel.fromRow).toList();
  }

  Future<int> countLoans() async => (await getLoans()).length;

  /// Free tier is capped at [kFreeLoanLimit] loans; Pro is unlimited.
  Future<bool> canAddLoan() async {
    final isPro = _ref.read(isProProvider).valueOrNull ?? false;
    if (isPro) return true;
    return (await countLoans()) < kFreeLoanLimit;
  }

  Future<void> addLoan(LoanModel loan) async {
    await _upsertLocal(loan);
    _cloud?.set(_collection, loan.id, loan.toMap());
  }

  Future<void> _upsertLocal(LoanModel loan) async {
    await _db.into(_db.loans).insertOnConflictUpdate(loan.toCompanion());
  }

  Future<void> deleteLoan(String id) async {
    await _deleteLocal(id);
    _cloud?.markDeleted(_collection, id);
  }

  Future<void> _deleteLocal(String id) async {
    final now = DateTime.now();
    await (_db.update(_db.loans)..where((t) => t.id.equals(id))).write(
      LoansCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  }

  /// Posts every EMI that has fallen due since the loan was added, as a
  /// Needs expense on the loan's debit account, and returns how many were
  /// posted. Instalment k falls on the start date's day, k months after
  /// the start (the 31st becomes the month's last day). EMIs due before
  /// the loan was added to FinFlow are not back-filled: they were paid
  /// before the user started tracking here.
  ///
  /// Ids are `emi_{loanId}_{YYYY-MM-DD}`, so running twice never posts
  /// twice. Card EMIs are left alone: they show up on the card statement
  /// and are recorded from there. The outstanding principal is worked out
  /// from the schedule and the date (AmortizationEngine), so it follows
  /// the posted instalments without a stored balance.
  Future<int> postDueEmis() async {
    final txRepo = _ref.read(transactionRepositoryProvider);
    final now = _ref.read(clockProvider)();
    final rows = await (_db.select(
      _db.loans,
    )..where((l) => l.deletedAt.isNull() & l.isCardEmi.equals(false))).get();

    var posted = 0;
    for (final loan in rows) {
      final start = DateTime.tryParse(loan.startDate);
      if (start == null) continue;
      final added = DateTime(
        loan.createdAt.year,
        loan.createdAt.month,
        loan.createdAt.day,
      );
      for (var k = 1; k <= loan.tenureMonths; k++) {
        final due = emiDueDate(start, k);
        if (due.isAfter(now)) break;
        if (due.isBefore(added)) continue;
        final id = 'emi_${loan.id}_${dayKeyOf(due)}';
        if (await txRepo.exists(id)) continue;
        await txRepo.addTransaction(
          TransactionModel(
            id: id,
            amount: loan.emiAmount,
            category: 'EMI',
            bucket: BudgetBucket.needs,
            accountId: loan.debitAccountId,
            date: due,
            payee: loan.lenderName,
            note: 'EMI $k of ${loan.tenureMonths}',
            isRecurring: true,
          ),
        );
        posted++;
      }
    }
    return posted;
  }
}

final debtRepositoryProvider = Provider<DebtRepository>((ref) {
  return DebtRepository(ref);
});

class LoanListNotifier extends StateNotifier<AsyncValue<List<LoanModel>>> {
  final DebtRepository _repo;

  /// Posts anything now due and reloads what that changes elsewhere
  /// (transactions, balances, budgets), so every screen shows the save at
  /// once. Awaited.
  final Future<void> Function()? afterChange;

  LoanListNotifier(this._repo, {this.afterChange})
    : super(const AsyncValue.loading()) {
    refresh();
  }

  Future<void> refresh() async {
    // Keep showing the current list while it reloads, so a save never
    // flashes a spinner or loses the scroll position.
    if (!state.hasValue) state = const AsyncValue.loading();
    try {
      final list = await _repo.getLoans();
      state = AsyncValue.data(list);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
    }
  }

  Future<void> _changed() async {
    await refresh();
    final hook = afterChange;
    if (hook != null) await hook();
  }

  Future<void> add(LoanModel loan) async {
    await _repo.addLoan(loan);
    await _changed();
  }

  Future<void> remove(String id) async {
    await _repo.deleteLoan(id);
    await _changed();
  }
}

final loanListProvider =
    StateNotifierProvider<LoanListNotifier, AsyncValue<List<LoanModel>>>((ref) {
      final repo = ref.watch(debtRepositoryProvider);
      return LoanListNotifier(
        repo,
        afterChange: () async {
          final posted = await repo.postDueEmis();
          await Future.wait([
            if (posted > 0)
              ref.read(transactionListProvider.notifier).refresh(),
            ref.read(accountListProvider.notifier).refresh(),
            ref.read(budgetListProvider.notifier).refresh(),
          ]);
        },
      );
    });
