import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../constants/app_colors.dart';
import '../../../constants/app_sizes.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../accounts/presentation/accounts_list_screen.dart';
import '../../analytics/domain/net_worth_calculator.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../../budget/data/budget_repository.dart';
import '../../budget/presentation/categories_screen.dart';
import '../../debt/data/debt_repository.dart';
import '../../goals/data/goals_repository.dart';
import '../../goals/presentation/goals_list_screen.dart';
import '../../insights/domain/simple_tips.dart';
import '../../insights/presentation/daily_budget_chip.dart';
import '../../insights/presentation/health_score_card.dart';
import '../../investments/data/investments_repository.dart';
import '../../investments/presentation/investments_screen.dart';
import '../../transactions/presentation/transaction_detail_screen.dart';
import '../../debt/presentation/debt_planner_sheet.dart';
import 'home_screen.dart';

class DashboardTab extends ConsumerWidget {
  const DashboardTab({super.key});

  // Helper to format currency in INR style
  String _formatINR(double amount) {
    final format = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    );
    return format.format(amount);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final accountsAsync = ref.watch(accountListProvider);
    final transactionsAsync = ref.watch(transactionListProvider);
    final budgetsAsync = ref.watch(budgetListProvider);
    final loansAsync = ref.watch(loanListProvider);
    final investmentsAsync = ref.watch(investmentListProvider);
    final goalsAsync = ref.watch(goalListProvider);

    return RefreshIndicator(
      onRefresh: () async {
        ref.read(accountListProvider.notifier).refresh();
        ref.read(transactionListProvider.notifier).refresh();
        ref.read(budgetListProvider.notifier).refresh();
        ref.read(loanListProvider.notifier).refresh();
        ref.read(investmentListProvider.notifier).refresh();
        ref.read(goalListProvider.notifier).refresh();
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Padding(
          padding: const EdgeInsets.all(AppSizes.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Money in hand: bank, cash and wallets; credit cards left
              // out (their balance is money owed, not money you have).
              accountsAsync.when(
                data: (accounts) {
                  final spendable = accounts
                      .where((a) => a.type != 'credit_card')
                      .toList();
                  final inHand = spendable.fold(
                    0.0,
                    (sum, a) => sum + a.balance,
                  );
                  final cardDues = accounts
                      .where((a) => a.type == 'credit_card')
                      .fold(0.0, (sum, a) => sum + a.balance.abs());

                  final now = DateTime.now();
                  var income = 0.0;
                  var expenses = 0.0;
                  for (final t in transactionsAsync.valueOrNull ?? const []) {
                    if (t.date.year != now.year || t.date.month != now.month) {
                      continue;
                    }
                    switch (t.bucket) {
                      case BudgetBucket.income:
                        income += t.amount;
                      case BudgetBucket.needs ||
                          BudgetBucket.wants ||
                          BudgetBucket.savings:
                        expenses += t.amount;
                      default:
                        break;
                    }
                  }

                  final totals = NetWorthCalculator.compute(
                    accounts: accounts,
                    investments: investmentsAsync.valueOrNull ?? [],
                    loans: loansAsync.valueOrNull ?? [],
                  );
                  final month = DateFormat('MMMM').format(now);

                  Widget flow(
                    IconData icon,
                    String label,
                    double amount,
                    Color tint,
                  ) => Expanded(
                    // Opens the ledger with this month's entries.
                    child: _Tap(
                      onTap: () =>
                          ref.read(activeTabProvider.notifier).state = 1,
                      radius: AppSizes.radiusSm,
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 14,
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.18,
                            ),
                            child: Icon(icon, size: 16, color: tint),
                          ),
                          AppSizes.w8,
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  label,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11,
                                  ),
                                ),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    _formatINR(amount),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(
                            AppSizes.radiusLg,
                          ),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) => const AccountsListScreen(),
                            ),
                          ),
                          child: Container(
                            padding: const EdgeInsets.all(AppSizes.lg),
                            decoration: BoxDecoration(
                              gradient: AppColors.primaryGradient,
                              borderRadius: BorderRadius.circular(
                                AppSizes.radiusLg,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.primary.withValues(
                                    alpha: 0.3,
                                  ),
                                  blurRadius: 15,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'MONEY IN HAND',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                                AppSizes.h8,
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    _formatINR(inHand),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 32,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                AppSizes.h4,
                                Text(
                                  [
                                    '${spendable.length} '
                                        '${spendable.length == 1 ? 'account' : 'accounts'}'
                                        ' · cards not included',
                                    if (cardDues > 0)
                                      'card dues ${_formatINR(cardDues)}',
                                  ].join(' · '),
                                  style: const TextStyle(
                                    color: Colors.white60,
                                    fontSize: 11,
                                  ),
                                ),
                                AppSizes.h16,
                                Divider(
                                  height: 1,
                                  color: Colors.white.withValues(alpha: 0.2),
                                ),
                                AppSizes.h12,
                                Row(
                                  children: [
                                    flow(
                                      Icons.south_west_rounded,
                                      'Income · $month',
                                      income,
                                      Colors.greenAccent,
                                    ),
                                    AppSizes.w12,
                                    flow(
                                      Icons.north_east_rounded,
                                      'Expenses · $month',
                                      expenses,
                                      Colors.orangeAccent,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      AppSizes.h12,

                      // Quick ways into the places people look for.
                      const _Shortcuts(),
                      AppSizes.h12,

                      // Total wealth: everything owned minus owed, smaller.
                      _Tap(
                        onTap: () =>
                            ref.read(activeTabProvider.notifier).state = 3,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSizes.md,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.cardBg,
                            borderRadius: BorderRadius.circular(
                              AppSizes.radiusMd,
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.account_balance_rounded,
                                color: AppColors.primary,
                                size: 20,
                              ),
                              AppSizes.w12,
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      l10n.dashboardNetWorth,
                                      style: const TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 11,
                                      ),
                                    ),
                                    Text(
                                      '${l10n.dashboardAssets} '
                                      '${_formatINR(totals.assets)} · '
                                      '${l10n.dashboardLiabilities} '
                                      '${_formatINR(totals.liabilities)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                _formatINR(totals.netWorth),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Text('Error: $e'),
              ),
              AppSizes.h16,

              // Daily Limit & Budget Remaining Chip Row
              Row(
                children: [
                  Expanded(
                    child: budgetsAsync.when(
                      data: (budgets) {
                        final totalLimit = budgets.fold(
                          0.0,
                          (sum, b) => sum + b.limitAmount,
                        );
                        final totalSpent = budgets.fold(
                          0.0,
                          (sum, b) => sum + b.spentAmount,
                        );
                        final remaining = totalLimit - totalSpent;

                        return _Tap(
                          onTap: () =>
                              ref.read(activeTabProvider.notifier).state = 2,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSizes.md,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.cardBg,
                              borderRadius: BorderRadius.circular(
                                AppSizes.radiusMd,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.dashboardRemainingBudget,
                                  style: const TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                                AppSizes.h4,
                                Text(
                                  _formatINR(remaining),
                                  style: TextStyle(
                                    color: remaining < 0
                                        ? AppColors.error
                                        : Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                      loading: () => Container(),
                      error: (_, _) => Container(),
                    ),
                  ),
                  AppSizes.w12,
                  Expanded(
                    child: _Tap(
                      onTap: () =>
                          ref.read(activeTabProvider.notifier).state = 2,
                      child: const DailyBudgetChip(),
                    ),
                  ),
                ],
              ),
              AppSizes.h16,

              _Tap(
                onTap: () => ref.read(activeTabProvider.notifier).state = 3,
                child: const HealthScoreCard(),
              ),
              AppSizes.h16,

              // Tips banner (facts from the user's own data)
              transactionsAsync.when(
                data: (txs) {
                  // Fetch budget numbers
                  double limit = 0;
                  double spent = 0;
                  budgetsAsync.whenData((budgets) {
                    limit = budgets.fold(0.0, (sum, b) => sum + b.limitAmount);
                    spent = budgets.fold(0.0, (sum, b) => sum + b.spentAmount);
                  });

                  final tip = buildSimpleTip(
                    transactions: txs,
                    monthlyBudget: limit,
                    spentThisMonth: spent,
                    now: DateTime.now(),
                    formatMoney: _formatINR,
                  );

                  return Container(
                    padding: const EdgeInsets.all(AppSizes.md),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(AppSizes.radiusMd),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.2),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.psychology_rounded,
                          color: AppColors.primaryLight,
                          size: 28,
                        ),
                        AppSizes.w12,
                        Expanded(
                          child: Text(
                            tip,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
                loading: () => Container(),
                error: (_, _) => Container(),
              ),
              AppSizes.h16,

              // Savings Goals preview (top 2 active, furthest from complete
              // ones surfaced first since they need the most attention)
              goalsAsync.when(
                data: (goals) {
                  if (goals.isEmpty) return const SizedBox.shrink();
                  final active = goals.where((g) => g.progress < 1.0).toList()
                    ..sort((a, b) => a.progress.compareTo(b.progress));
                  final preview = active.take(2).toList();
                  if (preview.isEmpty) return const SizedBox.shrink();

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            l10n.dashboardSavingsGoals,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const GoalsListScreen(),
                              ),
                            ),
                            child: Text(
                              l10n.dashboardViewAll,
                              style: const TextStyle(
                                color: AppColors.primaryLight,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      AppSizes.h8,
                      ...preview.map((g) {
                        final color = Color(
                          int.parse(g.colorHex.substring(1), radix: 16) +
                              0xFF000000,
                        );
                        return _Tap(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const GoalsListScreen(),
                            ),
                          ),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(AppSizes.md),
                            decoration: BoxDecoration(
                              color: AppColors.cardBg,
                              borderRadius: BorderRadius.circular(
                                AppSizes.radiusMd,
                              ),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor: color.withValues(alpha: 0.2),
                                  child: Text(
                                    g.icon,
                                    style: const TextStyle(fontSize: 16),
                                  ),
                                ),
                                AppSizes.w12,
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        g.name,
                                        style: const TextStyle(
                                          color: AppColors.textPrimary,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                        ),
                                      ),
                                      AppSizes.h4,
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(2),
                                        child: LinearProgressIndicator(
                                          value: g.progress,
                                          backgroundColor: AppColors.border,
                                          valueColor:
                                              AlwaysStoppedAnimation<Color>(
                                                color,
                                              ),
                                          minHeight: 5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                AppSizes.w12,
                                Text(
                                  '${(g.progress * 100).toStringAsFixed(0)}%',
                                  style: TextStyle(
                                    color: color,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                      AppSizes.h8,
                    ],
                  );
                },
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
              ),

              // Financial Module Overview Widgets
              Row(
                children: [
                  // Investments Card
                  Expanded(
                    child: investmentsAsync.when(
                      data: (investments) {
                        double totalValue = 0;
                        double invested = 0;
                        for (var inv in investments) {
                          final v = inv.valueOn();
                          totalValue += v.current;
                          invested += v.invested;
                        }
                        return _Tap(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const InvestmentsScreen(),
                            ),
                          ),
                          child: Container(
                            padding: const EdgeInsets.all(AppSizes.md),
                            decoration: BoxDecoration(
                              color: AppColors.cardBg,
                              borderRadius: BorderRadius.circular(
                                AppSizes.radiusMd,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.show_chart_rounded,
                                      color: AppColors.savings,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      l10n.dashboardInvestments,
                                      style: const TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                                AppSizes.h8,
                                Text(
                                  _formatINR(totalValue),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                if (investments.isNotEmpty)
                                  Text(
                                    '${investments.length} · '
                                    '${_formatINR(invested)} put in',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 10,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                      loading: () => Container(),
                      error: (_, _) => Container(),
                    ),
                  ),
                  AppSizes.w12,
                  // Loans Card
                  Expanded(
                    child: loansAsync.when(
                      data: (loans) {
                        double totalDebt = loans.fold(
                          0.0,
                          (sum, l) => sum + l.loanAmount,
                        );
                        return _Tap(
                          onTap: () => showModalBottomSheet(
                            context: context,
                            isScrollControlled: true,
                            backgroundColor: Colors.transparent,
                            builder: (_) => const DebtPlannerSheet(),
                          ),
                          child: Container(
                            padding: const EdgeInsets.all(AppSizes.md),
                            decoration: BoxDecoration(
                              color: AppColors.cardBg,
                              borderRadius: BorderRadius.circular(
                                AppSizes.radiusMd,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.credit_card_rounded,
                                      color: AppColors.error,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      l10n.dashboardActiveLoans,
                                      style: const TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                                AppSizes.h8,
                                Text(
                                  _formatINR(totalDebt),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                      loading: () => Container(),
                      error: (_, _) => Container(),
                    ),
                  ),
                ],
              ),
              AppSizes.h24,

              // Recent Transactions Heading
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    l10n.dashboardRecentLedger,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      ref.read(activeTabProvider.notifier).state =
                          1; // Navigate to Ledger
                    },
                    child: Text(
                      l10n.dashboardSeeAll,
                      style: const TextStyle(
                        color: AppColors.primaryLight,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),

              // Recent Transactions list (5)
              transactionsAsync.when(
                data: (txs) {
                  if (txs.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        l10n.dashboardNoTransactions,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    );
                  }

                  final recent = txs.take(5).toList();
                  return ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: recent.length,
                    separatorBuilder: (_, _) =>
                        const Divider(color: AppColors.border, height: 1),
                    itemBuilder: (context, idx) {
                      final t = recent[idx];
                      final category = TransactionCategory.getByName(
                        t.category,
                      );
                      final isDebit = t.bucket != BudgetBucket.income;

                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) =>
                                TransactionDetailScreen(transaction: t),
                          ),
                        ),
                        leading: CircleAvatar(
                          backgroundColor: t.bucket.color.withValues(
                            alpha: 0.15,
                          ),
                          child: Text(
                            category.icon,
                            style: const TextStyle(fontSize: 18),
                          ),
                        ),
                        title: Text(
                          t.payee.isNotEmpty ? t.payee : t.category,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          DateFormat('dd MMM yyyy').format(t.date),
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                        trailing: Text(
                          '${t.amountSign}${_formatINR(t.amount)}',
                          style: TextStyle(
                            color: isDebit
                                ? AppColors.textPrimary
                                : AppColors.success,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      );
                    },
                  );
                },
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Text('Error: $e'),
              ),
              AppSizes.h32, // Padding below ledger
            ],
          ),
        ),
      ),
    );
  }
}

/// Accounts, Investments, Goals and Categories, one tap from Home.
class _Shortcuts extends StatelessWidget {
  const _Shortcuts();

  @override
  Widget build(BuildContext context) {
    Widget tile(IconData icon, String label, Color tint, Widget page) =>
        Expanded(
          child: Material(
            color: AppColors.cardBg,
            borderRadius: BorderRadius.circular(AppSizes.radiusMd),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppSizes.radiusMd),
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => page)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: tint.withValues(alpha: 0.15),
                      child: Icon(icon, color: tint, size: 20),
                    ),
                    AppSizes.h8,
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

    return Row(
      children: [
        tile(
          Icons.account_balance_outlined,
          'Accounts',
          AppColors.primary,
          const AccountsListScreen(),
        ),
        AppSizes.w8,
        tile(
          Icons.show_chart_rounded,
          'Investments',
          AppColors.savings,
          const InvestmentsScreen(),
        ),
        AppSizes.w8,
        tile(
          Icons.flag_outlined,
          'Goals',
          AppColors.warning,
          const GoalsListScreen(),
        ),
        AppSizes.w8,
        tile(
          Icons.category_outlined,
          'Categories',
          AppColors.wants,
          const CategoriesScreen(),
        ),
      ],
    );
  }
}

/// Makes a Home card open its own page or tab.
class _Tap extends StatelessWidget {
  const _Tap({
    required this.onTap,
    required this.child,
    this.radius = AppSizes.radiusMd,
  });

  final VoidCallback onTap;
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: child,
      ),
    );
  }
}
