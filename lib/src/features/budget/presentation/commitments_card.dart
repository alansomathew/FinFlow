import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../debt/data/debt_repository.dart';
import '../../insights/data/daily_budget_repository.dart';
import '../../investments/data/investments_repository.dart';
import '../../investments/domain/investment_value.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../transactions/domain/transaction.dart';

/// Where this month's payment for a commitment stands.
enum CommitmentStatus { paid, due, untracked, onCard }

/// A fixed monthly payment: an investment instalment (RD, SIP, PPF,
/// chit...) or a loan EMI.
class Commitment {
  const Commitment({
    required this.name,
    required this.detail,
    required this.amount,
    required this.isSavings,
    required this.due,
    required this.status,
    required this.txId,
    required this.category,
    required this.note,
    this.accountId,
    this.investment,
    this.loan,
  });

  final String name;
  final String detail;
  final double amount;
  final bool isSavings;
  final DateTime due;
  final CommitmentStatus status;

  /// Id of this month's payment transaction. The same id the automatic
  /// posting uses, so a payment is never recorded twice.
  final String txId;
  final String category;
  final String note;

  /// The account it's paid from, when one is set.
  final String? accountId;
  final InvestmentModel? investment;
  final LoanModel? loan;

  BudgetBucket get bucket =>
      isSavings ? BudgetBucket.savings : BudgetBucket.needs;
}

int _monthsBetween(DateTime from, DateTime to) =>
    (to.year - from.year) * 12 + to.month - from.month;

/// This month's commitments, worked out from investments and loans, with
/// whether each payment has been recorded yet. Rebuilds as soon as an
/// investment, loan or transaction is saved.
final commitmentsProvider = Provider.autoDispose<List<Commitment>>((ref) {
  final investments = ref.watch(investmentListProvider).valueOrNull ?? [];
  final loans = ref.watch(loanListProvider).valueOrNull ?? [];
  final txs = ref.watch(transactionListProvider).valueOrNull ?? [];
  final now = ref.read(clockProvider)();
  final ids = {for (final t in txs) t.id};
  final out = <Commitment>[];

  for (final inv in investments) {
    final kind = inv.kind;
    final amount = inv.monthlyAmount ?? 0;
    final start = DateTime.tryParse(inv.startDate ?? '');
    if (!kind.monthlyDeposit || amount <= 0 || start == null) continue;
    final k = _monthsBetween(start, now);
    final tenure = inv.tenureMonths ?? 0;
    final payments = kind.depositMonths != null && tenure > 0
        ? (kind.depositMonths! < tenure ? kind.depositMonths! : tenure)
        : (tenure > 0 ? tenure : null);
    if (k < 0 || (payments != null && k >= payments)) continue;
    final due = monthsAfter(start, k);
    final account = inv.debitAccountId;
    final txId = 'inv_${inv.id}_${dayKeyOf(due)}';
    out.add(
      Commitment(
        name: inv.name,
        detail: payments == null
            ? kind.label
            : '${kind.label} · ${k + 1} of $payments',
        // With any yearly step-up.
        amount: inv.instalmentFor(k),
        isSavings: true,
        due: due,
        status: ids.contains(txId)
            ? CommitmentStatus.paid
            : (account == null || account.isEmpty)
            ? CommitmentStatus.untracked
            : CommitmentStatus.due,
        txId: txId,
        category: kind.postingCategory,
        note: payments == null
            ? 'Monthly instalment'
            : 'Instalment ${k + 1} of $payments',
        accountId: (account == null || account.isEmpty) ? null : account,
        investment: inv,
      ),
    );
  }

  for (final loan in loans) {
    final start = DateTime.tryParse(loan.startDate);
    if (start == null || loan.emiAmount <= 0) continue;
    // EMI k falls k months after the start date.
    final k = _monthsBetween(start, now);
    if (k < 1 || k > loan.tenureMonths) continue;
    final due = emiDueDate(start, k);
    final txId = 'emi_${loan.id}_${dayKeyOf(due)}';
    out.add(
      Commitment(
        name: loan.lenderName,
        detail: 'EMI · $k of ${loan.tenureMonths}',
        amount: loan.emiAmount,
        isSavings: false,
        due: due,
        status: ids.contains(txId)
            ? CommitmentStatus.paid
            : loan.isCardEmi
            ? CommitmentStatus.onCard
            : CommitmentStatus.due,
        txId: txId,
        category: 'EMI',
        note: 'EMI $k of ${loan.tenureMonths}',
        accountId: loan.debitAccountId.isEmpty ? null : loan.debitAccountId,
        loan: loan,
      ),
    );
  }

  out.sort((a, b) => a.due.compareTo(b.due));
  return out;
});

final _money = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

/// Budget page card: this month's fixed payments (investment instalments
/// and EMIs) and whether each has gone out yet.
class CommitmentsCard extends ConsumerWidget {
  const CommitmentsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final items = ref.watch(commitmentsProvider);
    if (items.isEmpty) return const SizedBox.shrink();

    final total = items.fold(0.0, (sum, c) => sum + c.amount);
    final paid = items
        .where((c) => c.status == CommitmentStatus.paid)
        .fold(0.0, (sum, c) => sum + c.amount);

    return Card(
      color: colors.cardBg,
      margin: const EdgeInsets.only(bottom: AppSizes.md),
      child: Padding(
        padding: const EdgeInsets.all(AppSizes.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Monthly commitments',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text(
                  _money.format(total),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            Text(
              '${_money.format(paid)} paid · '
              '${_money.format(total - paid)} still to go this month · '
              'tap one to mark it paid',
              style: TextStyle(color: colors.textSecondary, fontSize: 11),
            ),
            AppSizes.h8,
            for (final c in items)
              InkWell(
                borderRadius: BorderRadius.circular(AppSizes.radiusSm),
                onTap: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  backgroundColor: colors.surface,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(AppSizes.radiusLg),
                    ),
                  ),
                  builder: (_) => MarkPaidSheet(commitment: c),
                ),
                child: _tile(colors, c),
              ),
          ],
        ),
      ),
    );
  }

  Widget _tile(AppColorExtension colors, Commitment c) {
    final tint = c.isSavings ? colors.savings : colors.needs;
    final (label, color) = switch (c.status) {
      CommitmentStatus.paid => ('Paid', colors.success),
      CommitmentStatus.due => (
        'Due ${DateFormat('d MMM').format(c.due)}',
        colors.warning,
      ),
      CommitmentStatus.untracked => ('Mark paid', colors.primary),
      CommitmentStatus.onCard => ('On card', colors.textMuted),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: tint.withValues(alpha: 0.15),
            child: Icon(
              c.isSavings ? Icons.savings_outlined : Icons.receipt_long,
              size: 16,
              color: tint,
            ),
          ),
          AppSizes.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  c.detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textSecondary, fontSize: 11),
                ),
              ],
            ),
          ),
          AppSizes.w8,
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _money.format(c.amount),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Container(
                margin: const EdgeInsets.only(top: 2),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(AppSizes.radiusSm),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Records this month's payment for a commitment: amount, date and the
/// account it came from. The payment is saved as a transaction, so the
/// account balance, the budget envelopes and the 50/30/20 split all
/// update at once. Optionally remembers the account so future months are
/// posted automatically. A paid one can be marked unpaid again.
class MarkPaidSheet extends ConsumerStatefulWidget {
  const MarkPaidSheet({super.key, required this.commitment});

  final Commitment commitment;

  @override
  ConsumerState<MarkPaidSheet> createState() => _MarkPaidSheetState();
}

class _MarkPaidSheetState extends ConsumerState<MarkPaidSheet> {
  late final TextEditingController _amount;
  late DateTime _date;
  String? _accountId;
  bool _remember = true;
  bool _saving = false;

  Commitment get c => widget.commitment;
  bool get _isPaid => c.status == CommitmentStatus.paid;

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController(text: c.amount.toStringAsFixed(0));
    final today = ref.read(clockProvider)();
    final day = DateTime(today.year, today.month, today.day);
    // Paid early: today. Otherwise the due date.
    _date = c.due.isAfter(day) ? day : c.due;
    _accountId = c.accountId;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(c.due.year, c.due.month - 1),
      lastDate: DateTime(c.due.year, c.due.month + 1, 0),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _markPaid() async {
    final amount = double.tryParse(_amount.text.replaceAll(',', '').trim());
    final account = _accountId;
    if (amount == null || amount <= 0 || account == null) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await ref
          .read(transactionListProvider.notifier)
          .add(
            TransactionModel(
              id: c.txId,
              amount: amount,
              category: c.category,
              bucket: c.bucket,
              accountId: account,
              date: _date,
              payee: c.name,
              note: c.note,
              isRecurring: true,
            ),
          );
      if (_remember && account != c.accountId) await _rememberAccount(account);
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(content: Text('${c.name}: ${_money.format(amount)} paid')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text('Could not save: $e')));
    }
  }

  /// Saves [account] on the investment or loan, so later months are
  /// posted from it automatically.
  Future<void> _rememberAccount(String account) async {
    final inv = c.investment;
    if (inv != null) {
      await ref
          .read(investmentListProvider.notifier)
          .add(
            InvestmentModel.fromMap({
              ...inv.toMap(),
              'debit_account_id': account,
            }),
          );
    }
    final loan = c.loan;
    if (loan != null) {
      await ref
          .read(loanListProvider.notifier)
          .add(
            LoanModel.fromMap({...loan.toMap(), 'debit_account_id': account}),
          );
    }
  }

  Future<void> _markUnpaid() async {
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    // Stays deleted: automatic posting won't bring it back this month.
    await ref.read(transactionListProvider.notifier).remove(c.txId);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final accounts = ref.watch(accountListProvider).valueOrNull ?? [];
    final validAccount = accounts.any((a) => a.id == _accountId);
    final canSave =
        !_saving &&
        validAccount &&
        (double.tryParse(_amount.text.replaceAll(',', '').trim()) ?? 0) > 0;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSizes.md,
        AppSizes.md,
        AppSizes.md,
        MediaQuery.of(context).viewInsets.bottom + AppSizes.md,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            AppSizes.h16,
            Text(
              c.name,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              '${c.detail} · due ${DateFormat('d MMM').format(c.due)} · '
              'counts as ${c.bucket.displayName}',
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
            AppSizes.h16,
            if (_isPaid) ...[
              Row(
                children: [
                  Icon(Icons.check_circle, color: colors.success),
                  AppSizes.w8,
                  Expanded(
                    child: Text(
                      'This month\'s payment is recorded.',
                      style: TextStyle(color: colors.textPrimary),
                    ),
                  ),
                ],
              ),
              AppSizes.h16,
              OutlinedButton.icon(
                onPressed: _saving ? null : _markUnpaid,
                icon: Icon(Icons.undo_rounded, color: colors.error),
                label: Text(
                  'Mark as not paid',
                  style: TextStyle(color: colors.error),
                ),
              ),
            ] else ...[
              TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
                style: TextStyle(color: colors.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'Amount paid',
                  prefixText: '₹ ',
                ),
              ),
              AppSizes.h12,
              DropdownButtonFormField<String>(
                initialValue: validAccount ? _accountId : null,
                isExpanded: true,
                dropdownColor: colors.surface,
                decoration: const InputDecoration(labelText: 'Paid from'),
                hint: const Text('Choose an account'),
                items: [
                  for (final a in accounts)
                    DropdownMenuItem(
                      value: a.id,
                      child: Text(
                        '${a.name} · ${_money.format(a.balance)}',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colors.textPrimary),
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _accountId = v),
              ),
              AppSizes.h12,
              InkWell(
                onTap: _pickDate,
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Paid on'),
                  child: Text(
                    DateFormat('d MMM yyyy').format(_date),
                    style: TextStyle(color: colors.textPrimary),
                  ),
                ),
              ),
              if (_accountId != null && _accountId != c.accountId)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _remember,
                  activeThumbColor: colors.primary,
                  onChanged: (v) => setState(() => _remember = v),
                  title: Text(
                    'Use this account every month',
                    style: TextStyle(color: colors.textPrimary, fontSize: 13),
                  ),
                  subtitle: Text(
                    'Next months are recorded automatically on the due date',
                    style: TextStyle(color: colors.textSecondary, fontSize: 11),
                  ),
                ),
              AppSizes.h16,
              ElevatedButton.icon(
                onPressed: canSave ? _markPaid : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.primary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_rounded, color: Colors.white),
                label: const Text(
                  'Mark as paid',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
