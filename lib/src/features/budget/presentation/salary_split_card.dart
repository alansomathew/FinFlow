import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../../utils/month_key.dart';
import '../../insights/data/monthly_plan_repository.dart';
import '../../investments/data/investments_repository.dart';
import '../../insights/domain/monthly_plan.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../data/budget_repository.dart';

/// This month's plan and what has actually happened against it.
class SalarySplit {
  const SalarySplit(this.plan, this.needs, this.wants, this.savings);

  final MonthlyPlan plan;
  final double needs;
  final double wants;
  final double savings;
}

/// Rebuilds when transactions or budgets change. Null when there's no
/// income to plan from.
final salarySplitProvider = FutureProvider.autoDispose<SalarySplit?>((
  ref,
) async {
  ref.watch(transactionListProvider);
  ref.watch(budgetListProvider);
  ref.watch(investmentListProvider);
  final repo = ref.read(monthlyPlanRepositoryProvider);
  final month = budgetMonthOf(DateTime.now());
  ref.watch(monthlyIncomeProvider(month));
  final plan = await repo.buildPlan(month);
  if (plan == null) return null;
  final a = await repo.actualsFor(month);
  return SalarySplit(plan, a.needs, a.wants, a.savings);
});

final _money = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

/// Budget page card: how the month's salary is divided (Needs / Wants /
/// Savings, adjusted for fixed bills and SIPs) and progress in each.
/// Needs and Wants are spending (staying under is good); Savings is a
/// target (reaching it is good).
class SalarySplitCard extends ConsumerWidget {
  const SalarySplitCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final split = ref.watch(salarySplitProvider).valueOrNull;
    if (split == null) return const SizedBox.shrink();
    final p = split.plan;

    return Card(
      color: colors.cardBg,
      margin: const EdgeInsets.only(bottom: AppSizes.md),
      child: Padding(
        padding: const EdgeInsets.all(AppSizes.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Needs, wants and savings',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text(
                  _money.format(p.income),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            Text(
              '${p.incomeSource == IncomeSource.planner ? 'Your salary' : 'Your typical income'}'
              ' shared out 50/30/20 (adjusted for bills and SIPs), and what '
              'you have used of each so far. Your daily limit comes from '
              'needs and wants.',
              style: TextStyle(color: colors.textSecondary, fontSize: 11),
            ),
            AppSizes.h12,
            _row(
              colors,
              bucket: BudgetBucket.needs,
              planned: p.needs,
              actual: split.needs,
              note: p.fixed > 0
                  ? 'Includes ${_money.format(p.fixed)} fixed bills and EMIs'
                  : null,
            ),
            _row(
              colors,
              bucket: BudgetBucket.wants,
              planned: p.wants,
              actual: split.wants,
            ),
            _row(
              colors,
              bucket: BudgetBucket.savings,
              planned: p.savings,
              actual: split.savings,
              isTarget: true,
            ),
            if (p.isOvercommitted)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Fixed bills and SIPs are ${_money.format(p.shortfall)} more '
                  'than this income.',
                  style: TextStyle(color: colors.error, fontSize: 11),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _row(
    AppColorExtension colors, {
    required BudgetBucket bucket,
    required double planned,
    required double actual,
    bool isTarget = false,
    String? note,
  }) {
    final ratio = planned > 0 ? actual / planned : (actual > 0 ? 1.5 : 0.0);
    final Color bar;
    final String status;
    if (isTarget) {
      bar = ratio >= 1 ? colors.success : bucket.color;
      final left = planned - actual;
      status = left > 0 ? '${_money.format(left)} to go' : 'Target reached';
    } else {
      bar = ratio > 1
          ? colors.error
          : ratio >= 0.8
          ? colors.warning
          : bucket.color;
      final left = planned - actual;
      status = left >= 0
          ? '${_money.format(left)} left'
          : '${_money.format(-left)} over';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSizes.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                bucket.displayName,
                style: TextStyle(
                  color: bucket.color,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              const Spacer(),
              Text(
                '${_money.format(actual)} of ${_money.format(planned)}',
                style: TextStyle(color: colors.textPrimary, fontSize: 12),
              ),
            ],
          ),
          AppSizes.h4,
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: ratio.clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: colors.border,
              valueColor: AlwaysStoppedAnimation(bar),
            ),
          ),
          AppSizes.h4,
          Text(
            note == null ? status : '$status · $note',
            style: TextStyle(color: colors.textSecondary, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
