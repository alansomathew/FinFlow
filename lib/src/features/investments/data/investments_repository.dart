import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../database/app_database.dart';
import '../../../database/database_provider.dart';
import '../../../sync/cloud_writer.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../budget/data/budget_repository.dart';
import '../../insights/data/daily_budget_repository.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../domain/investment_kinds.dart';
import '../domain/investment_value.dart';
import '../domain/sip.dart';
import 'amfi_nav_source.dart';

class InvestmentModel {
  final String id;

  /// Legacy free-text type ('Stock', 'Mutual Fund', 'SIP'); new records
  /// store the kind's label here and its id in [kindId].
  final String type;
  final String name;
  final double unitsQuantity;
  final double purchasePrice;
  final double currentPrice;
  final String datePurchased;

  /// InvestmentKind.id; null on records made before deposits and chits.
  final String? kindId;
  final double? principal;
  final double? monthlyAmount;
  final double? ratePercent;

  /// 'YYYY-MM-DD'.
  final String? startDate;
  final int? tenureMonths;

  /// Account the monthly payment is posted from; null = not posted.
  final String? debitAccountId;
  final double? chitValue;
  final int? prizedMonth;
  final double? prizeAmount;
  final double? dividends;

  /// AMFI scheme code: the price follows the daily NAV while set.
  final String? schemeCode;

  /// SIP step-up: % added to the instalment every 12 instalments.
  final double? stepUpPercent;

  InvestmentModel({
    required this.id,
    required this.type,
    required this.name,
    required this.unitsQuantity,
    required this.purchasePrice,
    required this.currentPrice,
    required this.datePurchased,
    this.kindId,
    this.principal,
    this.monthlyAmount,
    this.ratePercent,
    this.startDate,
    this.tenureMonths,
    this.debitAccountId,
    this.chitValue,
    this.prizedMonth,
    this.prizeAmount,
    this.dividends,
    this.schemeCode,
    this.stepUpPercent,
  });

  /// Instalment [k] (0 = the first), with any yearly step-up.
  double instalmentFor(int k) =>
      steppedInstalment(monthlyAmount ?? 0, stepUpPercent, k);

  /// The instalment of the month containing [day], counted from the start
  /// month; null before the start.
  int? instalmentIndexOn(DateTime day) {
    final start = DateTime.tryParse(startDate ?? '');
    if (start == null) return null;
    final k = (day.year - start.year) * 12 + day.month - start.month;
    return k < 0 ? null : k;
  }

  /// The same holding priced at [nav] (from AMFI).
  InvestmentModel withPrice(double nav) =>
      InvestmentModel.fromMap({...toMap(), 'current_price': nav});

  InvestmentKind get kind => InvestmentKind.byId(kindId ?? type);

  InvestmentTerms get terms => InvestmentTerms(
    kind: kind,
    units: unitsQuantity,
    buyPrice: purchasePrice,
    currentPrice: currentPrice,
    principal: principal ?? 0,
    monthlyAmount: monthlyAmount ?? 0,
    ratePercent: ratePercent ?? 0,
    start: DateTime.tryParse(startDate ?? datePurchased),
    tenureMonths: tenureMonths ?? 0,
    chitValue: chitValue ?? 0,
    prizedMonth: prizedMonth,
    prizeAmount: prizeAmount ?? 0,
    dividends: dividends ?? 0,
  );

  /// Value on [asOf] (default today).
  InvestmentValue valueOn([DateTime? asOf]) =>
      valueInvestment(terms, asOf ?? DateTime.now());

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'type': type,
      'name': name,
      'units_quantity': unitsQuantity,
      'purchase_price': purchasePrice,
      'current_price': currentPrice,
      'date_purchased': datePurchased,
      'kind': kindId,
      'principal': principal,
      'monthly_amount': monthlyAmount,
      'rate_percent': ratePercent,
      'start_date': startDate,
      'tenure_months': tenureMonths,
      'debit_account_id': debitAccountId,
      'chit_value': chitValue,
      'prized_month': prizedMonth,
      'prize_amount': prizeAmount,
      'dividends': dividends,
      'scheme_code': schemeCode,
      'step_up_percent': stepUpPercent,
    };
  }

  static double? _num(Object? v) => (v as num?)?.toDouble();

  factory InvestmentModel.fromMap(Map<String, dynamic> map) {
    return InvestmentModel(
      id: map['id'] ?? '',
      type: map['type'] ?? 'Stock',
      name: map['name'] ?? '',
      unitsQuantity: _num(map['units_quantity']) ?? 0.0,
      purchasePrice: _num(map['purchase_price']) ?? 0.0,
      currentPrice: _num(map['current_price']) ?? 0.0,
      datePurchased: map['date_purchased'] ?? '',
      kindId: map['kind'] as String?,
      principal: _num(map['principal']),
      monthlyAmount: _num(map['monthly_amount']),
      ratePercent: _num(map['rate_percent']),
      startDate: map['start_date'] as String?,
      tenureMonths: (map['tenure_months'] as num?)?.toInt(),
      debitAccountId: map['debit_account_id'] as String?,
      chitValue: _num(map['chit_value']),
      prizedMonth: (map['prized_month'] as num?)?.toInt(),
      prizeAmount: _num(map['prize_amount']),
      dividends: _num(map['dividends']),
      schemeCode: map['scheme_code'] as String?,
      stepUpPercent: _num(map['step_up_percent']),
    );
  }

  factory InvestmentModel.fromRow(Investment row) {
    return InvestmentModel(
      id: row.id,
      type: row.type,
      name: row.name,
      unitsQuantity: row.unitsQuantity,
      purchasePrice: row.purchasePrice,
      currentPrice: row.currentPrice,
      datePurchased: row.datePurchased,
      kindId: row.kind,
      principal: row.principal,
      monthlyAmount: row.monthlyAmount,
      ratePercent: row.ratePercent,
      startDate: row.startDate,
      tenureMonths: row.tenureMonths,
      debitAccountId: row.debitAccountId,
      chitValue: row.chitValue,
      prizedMonth: row.prizedMonth,
      prizeAmount: row.prizeAmount,
      dividends: row.dividends,
      schemeCode: row.schemeCode,
      stepUpPercent: row.stepUpPercent,
    );
  }

  InvestmentsCompanion toCompanion() {
    return InvestmentsCompanion(
      id: Value(id),
      type: Value(type),
      name: Value(name),
      unitsQuantity: Value(unitsQuantity),
      purchasePrice: Value(purchasePrice),
      currentPrice: Value(currentPrice),
      datePurchased: Value(datePurchased),
      kind: Value(kindId),
      principal: Value(principal),
      monthlyAmount: Value(monthlyAmount),
      ratePercent: Value(ratePercent),
      startDate: Value(startDate),
      tenureMonths: Value(tenureMonths),
      debitAccountId: Value(debitAccountId),
      chitValue: Value(chitValue),
      prizedMonth: Value(prizedMonth),
      prizeAmount: Value(prizeAmount),
      dividends: Value(dividends),
      schemeCode: Value(schemeCode),
      stepUpPercent: Value(stepUpPercent),
      // Saving an item always makes it live again.
      deletedAt: const Value(null),
      updatedAt: Value(DateTime.now()),
    );
  }
}

class InvestmentsRepository {
  final Ref _ref;
  InvestmentsRepository(this._ref);

  AppDatabase get _db => _ref.read(appDatabaseProvider);
  CloudWriter? get _cloud => _ref.read(cloudWriterProvider);
  static const _collection = 'investments';

  Future<List<InvestmentModel>> getInvestments() async {
    final rows = await (_db.select(
      _db.investments,
    )..where((t) => t.deletedAt.isNull())).get();
    return rows.map(InvestmentModel.fromRow).toList();
  }

  Future<void> addInvestment(InvestmentModel investment) async {
    await _upsertLocal(investment);
    _cloud?.set(_collection, investment.id, investment.toMap());
  }

  Future<void> _upsertLocal(InvestmentModel investment) async {
    await _db
        .into(_db.investments)
        .insertOnConflictUpdate(investment.toCompanion());
  }

  /// Posts each monthly payment that has fallen due (RD, SIP, PPF, SSY,
  /// chit instalments...) as a Savings expense from the investment's
  /// paying account, and returns how many were posted. Payment k falls k
  /// months after the start date (the first on the start date itself);
  /// payments from months before the investment was added to FinFlow
  /// aren't back-filled (the month it was added does count). Ids `inv_{id}_{YYYY-MM-DD}` mean nothing is posted
  /// twice, and a payment the user deleted stays deleted.
  Future<int> postDueInstalments() async {
    final txRepo = _ref.read(transactionRepositoryProvider);
    final now = _ref.read(clockProvider)();
    final rows = await (_db.select(
      _db.investments,
    )..where((t) => t.deletedAt.isNull())).get();

    var posted = 0;
    for (final row in rows) {
      final inv = InvestmentModel.fromRow(row);
      final kind = inv.kind;
      final amount = inv.monthlyAmount ?? 0; // the first instalment
      final account = inv.debitAccountId;
      final start = DateTime.tryParse(inv.startDate ?? '');
      if (!kind.monthlyDeposit ||
          amount <= 0 ||
          account == null ||
          account.isEmpty ||
          start == null) {
        continue;
      }
      final tenure = inv.tenureMonths ?? 0;
      final payments = kind.depositMonths != null && tenure > 0
          ? (kind.depositMonths! < tenure ? kind.depositMonths! : tenure)
          : (tenure > 0 ? tenure : 1200);
      // From the month it was added: that month's instalment counts.
      final added = DateTime(row.createdAt.year, row.createdAt.month);
      for (var k = 0; k < payments; k++) {
        final due = monthsAfter(start, k);
        if (due.isAfter(now)) break;
        if (due.isBefore(added)) continue;
        final id = 'inv_${inv.id}_${dayKeyOf(due)}';
        if (await txRepo.exists(id)) continue;
        final instalment = inv.instalmentFor(k);
        await txRepo.addTransaction(
          TransactionModel(
            id: id,
            amount: instalment,
            category: kind.postingCategory,
            bucket: BudgetBucket.savings,
            accountId: account,
            date: due,
            payee: inv.name,
            note: tenure > 0
                ? 'Instalment ${k + 1} of $payments'
                : 'Monthly instalment',
            isRecurring: true,
          ),
        );
        posted++;
        // A fund linked to its AMFI scheme buys units at the latest NAV.
        await _buyUnits(inv.id, instalment);
      }
    }
    return posted;
  }

  /// Adds the units [amount] buys at the scheme's latest NAV to a linked
  /// fund, keeping the average buy price right. Not linked, or no NAV
  /// yet: the holding is left as it is (priced by hand).
  Future<void> _buyUnits(String id, double amount) async {
    final row = await (_db.select(
      _db.investments,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return;
    final inv = InvestmentModel.fromRow(row);
    final code = inv.schemeCode;
    if (code == null || code.isEmpty) return;
    final nav = await _ref.read(fundNavRepositoryProvider).navFor(code);
    if (nav == null || nav.nav <= 0) return;
    final units = inv.unitsQuantity + amount / nav.nav;
    final avg = (inv.unitsQuantity * inv.purchasePrice + amount) / units;
    await addInvestment(
      InvestmentModel.fromMap({
        ...inv.toMap(),
        'units_quantity': double.parse(units.toStringAsFixed(4)),
        'purchase_price': avg,
        'current_price': nav.nav,
      }),
    );
  }

  Future<void> deleteInvestment(String id) async {
    await _deleteLocal(id);
    _cloud?.markDeleted(_collection, id);
  }

  Future<void> _deleteLocal(String id) async {
    final now = DateTime.now();
    await (_db.update(_db.investments)..where((t) => t.id.equals(id))).write(
      InvestmentsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  }
}

final investmentsRepositoryProvider = Provider<InvestmentsRepository>((ref) {
  return InvestmentsRepository(ref);
});

class InvestmentListNotifier
    extends StateNotifier<AsyncValue<List<InvestmentModel>>> {
  final InvestmentsRepository _repo;

  /// Posts anything now due and reloads what that changes elsewhere
  /// (transactions, balances, budgets), so every screen shows the save at
  /// once. Awaited.
  final Future<void> Function()? afterChange;

  InvestmentListNotifier(this._repo, {this.afterChange})
    : super(const AsyncValue.loading()) {
    refresh();
  }

  Future<void> refresh() async {
    // Keep showing the current list while it reloads, so a save never
    // flashes a spinner or loses the scroll position.
    if (!state.hasValue) state = const AsyncValue.loading();
    try {
      final list = await _repo.getInvestments();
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

  Future<void> add(InvestmentModel investment) async {
    await _repo.addInvestment(investment);
    await _changed();
  }

  Future<void> remove(String id) async {
    await _repo.deleteInvestment(id);
    await _changed();
  }
}

final investmentListProvider =
    StateNotifierProvider<
      InvestmentListNotifier,
      AsyncValue<List<InvestmentModel>>
    >((ref) {
      final repo = ref.watch(investmentsRepositoryProvider);
      return InvestmentListNotifier(
        repo,
        afterChange: () async {
          // This month's instalment shows in Savings right away.
          final posted = await repo.postDueInstalments();
          await Future.wait([
            if (posted > 0)
              ref.read(transactionListProvider.notifier).refresh(),
            ref.read(accountListProvider.notifier).refresh(),
            ref.read(budgetListProvider.notifier).refresh(),
          ]);
        },
      );
    });
