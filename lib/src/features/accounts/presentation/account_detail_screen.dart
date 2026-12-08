import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../debt/data/debt_repository.dart';
import '../../debt/domain/amortization_engine.dart';
import '../../debt/presentation/loan_form_sheet.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../../transactions/presentation/transaction_detail_screen.dart';
import '../data/accounts_repository.dart';
import 'account_form_sheet.dart';

const _typeLabels = {
  'bank': 'Bank Account',
  'cash': 'Cash',
  'wallet': 'Wallet',
  'credit_card': 'Credit Card',
};

const _typeIcons = {
  'bank': Icons.account_balance_rounded,
  'cash': Icons.payments_rounded,
  'wallet': Icons.account_balance_wallet_rounded,
  'credit_card': Icons.credit_card_rounded,
};

class AccountDetailScreen extends ConsumerWidget {
  final AccountModel account;
  const AccountDetailScreen({super.key, required this.account});

  String _formatCurrency(double amount) {
    return NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    ).format(amount);
  }

  Color _hexToColor(String hex) {
    return Color(int.parse(hex.substring(1), radix: 16) + 0xFF000000);
  }

  void _edit(BuildContext context, AccountModel current) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => AccountFormSheet(existing: current),
    );
  }

  Future<void> _close(
    BuildContext context,
    WidgetRef ref,
    AccountModel current,
  ) async {
    final colors = context.colors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        ),
        title: Text(
          'Close Account?',
          style: TextStyle(color: colors.textPrimary),
        ),
        content: Text(
          '"${current.name}" will be hidden from your account list, but its '
          'transaction history is kept intact.',
          style: TextStyle(color: colors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(
              'Cancel',
              style: TextStyle(color: colors.textSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Close Account', style: TextStyle(color: colors.error)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await ref.read(accountListProvider.notifier).close(current.id);
    if (context.mounted) Navigator.of(context).pop();
  }

  Widget _buildDueDateBanner(AppColorExtension colors, String cardDueDate) {
    final due = DateTime.tryParse(cardDueDate);
    if (due == null) return const SizedBox.shrink();

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final daysLeft = due.difference(today).inDays;

    late String text;
    late Color color;
    if (daysLeft < 0) {
      text = 'Overdue by ${-daysLeft} day${-daysLeft == 1 ? '' : 's'}';
      color = colors.error;
    } else if (daysLeft == 0) {
      text = 'Due today';
      color = colors.error;
    } else if (daysLeft <= 7) {
      text = 'Due in $daysLeft day${daysLeft == 1 ? '' : 's'}';
      color = colors.warning;
    } else {
      text = 'Due ${DateFormat('dd MMM yyyy').format(due)}';
      color = colors.success;
    }

    return Container(
      margin: const EdgeInsets.only(top: AppSizes.sm),
      padding: const EdgeInsets.symmetric(horizontal: AppSizes.sm, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppSizes.radiusSm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.event_rounded, color: color, size: 16),
          AppSizes.w8,
          Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final accountsAsync = ref.watch(accountListProvider);
    final current =
        accountsAsync.valueOrNull
            ?.where((a) => a.id == account.id)
            .firstOrNull ??
        account;

    final transactionsAsync = ref.watch(transactionListProvider);
    final linkedTransactions =
        transactionsAsync.valueOrNull
            ?.where((t) => t.touches(current.id))
            .toList()
          ?..sort((a, b) => b.date.compareTo(a.date));

    final isCreditCard = current.type == 'credit_card';
    final utilization = isCreditCard && current.creditLimit > 0
        ? (current.balance.abs() / current.creditLimit).clamp(0.0, 1.0)
        : 0.0;
    final utilizationColor = utilization >= 1.0
        ? colors.error
        : utilization >= 0.8
        ? colors.warning
        : colors.success;

    // Every figure below is derived live from each loan's
    // (principal, rate, tenure, start date) via AmortizationEngine, same as
    // the Debt Planner -- nothing here is a stored running balance.
    final loansAsync = ref.watch(loanListProvider);
    final cardEmis = isCreditCard
        ? (loansAsync.valueOrNull ?? [])
              .where((l) => l.isCardEmi && l.debitAccountId == current.id)
              .map((l) {
                final outstanding = AmortizationEngine.outstandingBalance(
                  principal: l.loanAmount,
                  annualRate: l.interestRate,
                  tenureMonths: l.tenureMonths,
                  emiAmount: l.emiAmount,
                  startDate: DateTime.tryParse(l.startDate) ?? DateTime.now(),
                );
                return (loan: l, outstanding: outstanding);
              })
              .where((s) => s.outstanding > 0.01)
              .toList()
        : const <({LoanModel loan, double outstanding})>[];
    final emiDueThisMonth = cardEmis.fold(
      0.0,
      (sum, s) => sum + s.loan.emiAmount,
    );
    final totalEmiOutstanding = cardEmis.fold(
      0.0,
      (sum, s) => sum + s.outstanding,
    );
    final regularCardDue = (current.balance.abs() - totalEmiOutstanding).clamp(
      0.0,
      double.infinity,
    );

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        elevation: 0,
        title: Text(current.name, style: TextStyle(color: colors.textPrimary)),
        iconTheme: IconThemeData(color: colors.textPrimary),
        actions: [
          IconButton(
            icon: Icon(Icons.edit_rounded, color: colors.primaryLight),
            onPressed: () => _edit(context, current),
          ),
          IconButton(
            icon: Icon(
              Icons.remove_circle_outline_rounded,
              color: colors.error,
            ),
            tooltip: 'Close Account',
            onPressed: () => _close(context, ref, current),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSizes.md),
          children: [
            Container(
              padding: const EdgeInsets.all(AppSizes.lg),
              decoration: BoxDecoration(
                color: _hexToColor(current.colorHex),
                borderRadius: BorderRadius.circular(AppSizes.radiusLg),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        _typeIcons[current.type] ??
                            Icons.account_balance_rounded,
                        color: Colors.white70,
                        size: 18,
                      ),
                      AppSizes.w8,
                      Text(
                        _typeLabels[current.type] ?? current.type,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                  AppSizes.h8,
                  Text(
                    _formatCurrency(current.balance),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (isCreditCard) ...[
                    AppSizes.h16,
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: utilization,
                        backgroundColor: Colors.white24,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          utilizationColor,
                        ),
                        minHeight: 6,
                      ),
                    ),
                    AppSizes.h4,
                    Text(
                      '${_formatCurrency(current.balance.abs())} of ${_formatCurrency(current.creditLimit)} used (${(utilization * 100).toStringAsFixed(0)}%)',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                    if (current.cardDueDate.isNotEmpty)
                      _buildDueDateBanner(colors, current.cardDueDate),
                  ],
                ],
              ),
            ),
            if (isCreditCard) ...[
              AppSizes.h24,
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    "This Month's Payment",
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      backgroundColor: Colors.transparent,
                      builder: (context) =>
                          LoanFormSheet(presetCardAccount: current),
                    ),
                    icon: Icon(
                      Icons.add_circle_outline_rounded,
                      size: 16,
                      color: colors.primaryLight,
                    ),
                    label: Text(
                      'Add EMI',
                      style: TextStyle(
                        color: colors.primaryLight,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              AppSizes.h8,
              Container(
                padding: const EdgeInsets.all(AppSizes.md),
                decoration: BoxDecoration(
                  color: colors.cardBg,
                  borderRadius: BorderRadius.circular(AppSizes.radiusMd),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Regular Card Spend',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        Text(
                          _formatCurrency(regularCardDue),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    AppSizes.h8,
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          cardEmis.isEmpty
                              ? 'EMI Installments'
                              : 'EMI Installments (${cardEmis.length} active)',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        Text(
                          _formatCurrency(emiDueThisMonth),
                          style: TextStyle(
                            color: cardEmis.isEmpty
                                ? colors.textSecondary
                                : colors.warning,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    if (cardEmis.isNotEmpty) ...[
                      AppSizes.h12,
                      Divider(color: colors.border, height: 1),
                      AppSizes.h12,
                      ...cardEmis.map((s) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Icon(
                                Icons.credit_score_rounded,
                                color: colors.warning,
                                size: 16,
                              ),
                              AppSizes.w8,
                              Expanded(
                                child: Text(
                                  s.loan.lenderName,
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              Text(
                                '${_formatCurrency(s.loan.emiAmount)}/mo '
                                '(${_formatCurrency(s.outstanding)} left)',
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
            ],
            AppSizes.h24,
            const Text(
              'Recent Transactions',
              style: TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
            AppSizes.h8,
            if (linkedTransactions == null)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(AppSizes.lg),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (linkedTransactions.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSizes.lg),
                child: Center(
                  child: Text(
                    'No transactions on this account yet.',
                    style: TextStyle(color: colors.textSecondary),
                  ),
                ),
              )
            else
              ...linkedTransactions.map((t) {
                final category = TransactionCategory.getByName(t.category);
                // Signed by its effect on *this* account, so a card bill
                // payment shows as money in on the card and out on the bank.
                final effect = t.effectOn(current.id);
                final isDebit = effect < 0;
                return Card(
                  color: colors.cardBg,
                  margin: const EdgeInsets.only(bottom: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppSizes.radiusMd),
                  ),
                  child: ListTile(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) =>
                            TransactionDetailScreen(transaction: t),
                      ),
                    ),
                    leading: CircleAvatar(
                      backgroundColor: t.bucket.color.withValues(alpha: 0.15),
                      child: Text(
                        category.icon,
                        style: const TextStyle(fontSize: 18),
                      ),
                    ),
                    title: Text(
                      t.payee.isNotEmpty ? t.payee : t.category,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      DateFormat('dd MMM yyyy').format(t.date),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    trailing: Text(
                      '${isDebit ? "-" : "+"}${_formatCurrency(t.amount)}',
                      style: TextStyle(
                        color: isDebit ? colors.textPrimary : colors.success,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
