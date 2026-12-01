import '../../../utils/month_key.dart';
import '../../transactions/domain/transaction.dart';

/// Picks one dashboard tip from facts computed from the user's own data for
/// the month containing [now]. Every number in a tip comes from
/// [transactions] or the budget totals -- nothing is assumed or invented.
/// This stands in until the StabilityEngine and Gemini tips (plan P3/P6).
String buildSimpleTip({
  required List<TransactionModel> transactions,
  required double monthlyBudget,
  required double spentThisMonth,
  required DateTime now,
  required String Function(double amount) formatMoney,
}) {
  final thisMonth = monthKeyOf(now);
  final monthTxs = transactions
      .where((t) => monthKeyOf(t.date) == thisMonth)
      .toList();
  final spending = monthTxs
      .where((t) => t.bucket != BudgetBucket.income)
      .toList();

  if (spending.isEmpty) {
    return 'Tip: Log your spending this month to get tips based on your '
        'own numbers.';
  }

  // 1. Budget pressure.
  if (monthlyBudget > 0 && spentThisMonth / monthlyBudget > 0.85) {
    final percent = (spentThisMonth / monthlyBudget * 100).round();
    final daysLeft = daysLeftInMonth(now);
    return 'Tip: You have used $percent% of this month\'s budget with '
        '$daysLeft ${daysLeft == 1 ? 'day' : 'days'} left. Hold off on '
        'Wants where you can.';
  }

  // 2. Dining out.
  final diningOut = spending
      .where((t) => t.category == 'Dining Out')
      .fold(0.0, (sum, t) => sum + t.amount);
  if (diningOut > 4000) {
    return 'Tip: You have spent ${formatMoney(diningOut)} on Dining Out '
        'this month.';
  }

  // 3. Top merchant this month.
  final byPayee = <String, double>{};
  final countByPayee = <String, int>{};
  for (final t in spending) {
    final payee = t.payee.trim();
    if (payee.isEmpty) continue;
    byPayee[payee] = (byPayee[payee] ?? 0) + t.amount;
    countByPayee[payee] = (countByPayee[payee] ?? 0) + 1;
  }
  if (byPayee.isNotEmpty) {
    final top = byPayee.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final count = countByPayee[top.key] ?? 0;
    if (top.value >= 2000 && count >= 2) {
      return 'Tip: Your top merchant this month is ${top.key}: '
          '${formatMoney(top.value)} across $count payments.';
    }
  }

  // 4. Savings share.
  final totalSpent = spending.fold(0.0, (sum, t) => sum + t.amount);
  final saved = spending
      .where((t) => t.bucket == BudgetBucket.savings)
      .fold(0.0, (sum, t) => sum + t.amount);
  if (saved > 0 && totalSpent > 0) {
    final share = (saved / totalSpent * 100).round();
    return 'Tip: ${formatMoney(saved)} went to Savings & Investments this '
        'month, $share% of your outflow. The 50/30/20 target is 20%.';
  }

  // 5. Plain summary.
  return 'Tip: This month you have spent ${formatMoney(totalSpent)} across '
      '${spending.length} '
      '${spending.length == 1 ? 'transaction' : 'transactions'}.';
}
