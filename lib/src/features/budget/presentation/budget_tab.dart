import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../../utils/month_key.dart';
import '../../insights/application/daily_budget_controller.dart';
import '../../transactions/domain/transaction.dart';
import '../data/budget_repository.dart';
import 'commitments_card.dart';
import 'move_money_sheet.dart';
import 'new_category_sheet.dart';
import 'salary_budget_planner_sheet.dart';
import 'salary_split_card.dart';

class BudgetTab extends ConsumerStatefulWidget {
  const BudgetTab({super.key});

  @override
  ConsumerState<BudgetTab> createState() => _BudgetTabState();
}

class _BudgetTabState extends ConsumerState<BudgetTab> {
  // Format currency
  String _formatCurrency(double amount) {
    return NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    ).format(amount);
  }

  // Determine progress bar color
  Color _getProgressColor(double ratio) {
    final colors = context.colors;
    if (ratio >= 1.0) return colors.error;
    if (ratio >= 0.8) return colors.warning;
    return colors.success;
  }

  void _showSalaryPlannerSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => const SalaryBudgetPlannerSheet(),
    );
  }

  // Create a new category envelope for the current month
  void _showAddBudgetDialog(BuildContext context, List<BudgetModel> budgets) {
    final budgetedCategories = budgets.map((b) => b.category).toSet();
    // Built-in and the user's own spending categories without a budget.
    final available = TransactionCategory.all
        .where(
          (c) =>
              c.bucket != BudgetBucket.income &&
              c.bucket != BudgetBucket.transfer &&
              !budgetedCategories.contains(c.name),
        )
        .toList();

    if (available.isEmpty) {
      // Everything has a budget: make a new category (with its budget).
      showNewCategorySheet(context);
      return;
    }

    TransactionCategory selected = available.first;
    final limitController = TextEditingController();
    final monthYear = budgets.isNotEmpty
        ? budgets.first.monthYear
        : DateTime.now().toIso8601String().substring(0, 7);
    final colors = context.colors;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return AlertDialog(
              backgroundColor: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppSizes.radiusMd),
              ),
              title: const Text(
                'New Budget Envelope',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<TransactionCategory>(
                    initialValue: selected,
                    dropdownColor: colors.surface,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Category',
                      labelStyle: TextStyle(color: colors.textSecondary),
                    ),
                    items: available.map((c) {
                      return DropdownMenuItem<TransactionCategory>(
                        value: c,
                        child: Text(
                          '${c.icon}  ${c.name} (${c.bucket.displayName})',
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setStateDialog(() => selected = val);
                      }
                    },
                  ),
                  AppSizes.h12,
                  TextField(
                    controller: limitController,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Monthly Limit',
                      labelStyle: TextStyle(color: colors.textSecondary),
                      fillColor: colors.cardBg,
                      filled: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppSizes.radiusSm),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    showNewCategorySheet(this.context);
                  },
                  icon: Icon(Icons.add, size: 16, color: colors.primary),
                  label: Text(
                    'New category',
                    style: TextStyle(color: colors.primary),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    'Cancel',
                    style: TextStyle(color: colors.textSecondary),
                  ),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final limit = double.tryParse(limitController.text) ?? 0.0;
                    if (limit <= 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Enter a valid limit')),
                      );
                      return;
                    }
                    await ref
                        .read(budgetListProvider.notifier)
                        .setLimit(selected.name, limit, monthYear);
                    if (context.mounted) Navigator.pop(context);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.primary,
                  ),
                  child: const Text(
                    'Create',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // Edit or delete an existing envelope
  void _showEditBudgetDialog(BuildContext context, BudgetModel budget) {
    final limitController = TextEditingController(
      text: budget.limitAmount.toStringAsFixed(0),
    );
    final colors = context.colors;
    var rollover = budget.rolloverEnabled;

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSizes.radiusMd),
          ),
          title: Text(
            'Edit ${budget.category}',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: StatefulBuilder(
            builder: (context, setDialogState) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: limitController,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: 'Monthly Limit',
                    labelStyle: TextStyle(color: colors.textSecondary),
                    fillColor: colors.cardBg,
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppSizes.radiusSm),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                if (budget.carriedIn > 0) ...[
                  AppSizes.h8,
                  Text(
                    'Includes ₹${budget.carriedIn.toStringAsFixed(0)} '
                    'carried over from last month.',
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                ],
                AppSizes.h8,
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Carry unspent money to next month',
                    style: TextStyle(color: colors.textPrimary, fontSize: 14),
                  ),
                  value: rollover,
                  activeThumbColor: colors.primary,
                  onChanged: (on) => setDialogState(() => rollover = on),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.pop(context);
                // Asks where its unspent money goes, so it never just
                // disappears from the budget.
                await confirmRemoveBudget(this.context, ref, budget);
              },
              child: Text('Delete', style: TextStyle(color: colors.error)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                'Cancel',
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
            ElevatedButton(
              onPressed: () async {
                final limit = double.tryParse(limitController.text) ?? 0.0;
                if (limit <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Enter a valid limit')),
                  );
                  return;
                }
                await ref
                    .read(budgetListProvider.notifier)
                    .setLimit(
                      budget.category,
                      limit,
                      budget.monthYear,
                      rolloverEnabled: rollover,
                      carriedIn: budget.carriedIn,
                    );
                if (context.mounted) Navigator.pop(context);
              },
              style: ElevatedButton.styleFrom(backgroundColor: colors.primary),
              child: const Text('Save', style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );
  }

  // Monthly History: pick a past month, view its (read-only) envelopes
  void _showHistorySheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      // Transparent here, not colors.surface -- showModalBottomSheet's
      // backgroundColor is fixed at call time, not re-evaluated inside
      // builder, so it wouldn't track a live theme change. The Material
      // below paints the real surface color reactively instead -- a plain
      // Container/DecoratedBox would hide the ListTiles' background/ink
      // splashes, which paint on the nearest Material ancestor.
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) {
        final colors = context.colors;
        return Material(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppSizes.radiusMd),
          ),
          clipBehavior: Clip.antiAlias,
          child: FutureBuilder<List<String>>(
            future: ref.read(budgetRepositoryProvider).getAvailableMonths(),
            builder: (context, snapshot) {
              if (!snapshot.hasData) {
                return const SizedBox(
                  height: 200,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final months = snapshot.data!;
              if (months.isEmpty) {
                return SizedBox(
                  height: 120,
                  child: Center(
                    child: Text(
                      'No budget history yet.',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                  ),
                );
              }
              return SafeArea(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(AppSizes.md),
                  itemCount: months.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return const Padding(
                        padding: EdgeInsets.only(bottom: AppSizes.sm),
                        child: Text(
                          'Monthly History',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      );
                    }
                    final month = months[index - 1];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        month,
                        style: const TextStyle(color: Colors.white),
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        color: colors.textSecondary,
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        _showMonthDetailSheet(context, month);
                      },
                    );
                  },
                ),
              );
            },
          ),
        );
      },
    );
  }

  void _showMonthDetailSheet(BuildContext context, String monthYear) {
    showModalBottomSheet(
      context: context,
      // Transparent here, not colors.surface -- see _showHistorySheet.
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) {
        final colors = context.colors;
        return Material(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppSizes.radiusMd),
          ),
          clipBehavior: Clip.antiAlias,
          child: FutureBuilder<List<BudgetModel>>(
            future: ref
                .read(budgetRepositoryProvider)
                .getBudgets(monthYear: monthYear),
            builder: (context, snapshot) {
              if (!snapshot.hasData) {
                return const SizedBox(
                  height: 200,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final budgets = snapshot.data!;
              return SafeArea(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(AppSizes.md),
                  itemCount: budgets.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: AppSizes.sm),
                        child: Text(
                          monthYear,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      );
                    }
                    final b = budgets[index - 1];
                    final cat = TransactionCategory.getByName(b.category);
                    final ratio = b.limitAmount > 0
                        ? (b.spentAmount / b.limitAmount)
                        : 0.0;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Text(
                        cat.icon,
                        style: const TextStyle(fontSize: 18),
                      ),
                      title: Text(
                        b.category,
                        style: const TextStyle(color: Colors.white),
                      ),
                      trailing: Text(
                        '${_formatCurrency(b.spentAmount)} / ${_formatCurrency(b.limitAmount)}',
                        style: TextStyle(
                          color: _getProgressColor(ratio),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final budgetsAsync = ref.watch(budgetListProvider);
    final income = ref
        .watch(monthlyIncomeProvider(budgetMonthOf(DateTime.now())))
        .valueOrNull;
    final colors = context.colors;

    return Scaffold(
      backgroundColor: colors.background,
      body: budgetsAsync.when(
        data: (budgets) {
          double limitOf(BudgetBucket bucket) => budgets
              .where(
                (b) =>
                    TransactionCategory.getByName(b.category).bucket == bucket,
              )
              .fold(0.0, (sum, b) => sum + b.limitAmount);
          double spentOf(BudgetBucket bucket) => budgets
              .where(
                (b) =>
                    TransactionCategory.getByName(b.category).bucket == bucket,
              )
              .fold(0.0, (sum, b) => sum + b.spentAmount);

          const buckets = [
            BudgetBucket.needs,
            BudgetBucket.wants,
            BudgetBucket.savings,
          ];
          final totalLimit = buckets.fold(0.0, (s, b) => s + limitOf(b));
          final totalSpent = buckets.fold(0.0, (s, b) => s + spentOf(b));

          return RefreshIndicator(
            onRefresh: () => ref.read(budgetListProvider.notifier).refresh(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSizes.md,
                AppSizes.md,
                AppSizes.md,
                96,
              ),
              children: [
                _summaryCard(totalLimit, totalSpent, income),
                AppSizes.h12,
                _actionsRow(context, budgets),
                AppSizes.h16,

                // How this month's salary is divided, and actuals against it.
                const SalarySplitCard(),
                // RD / SIP / chit instalments and EMIs, paid or still due.
                const CommitmentsCard(),

                // No category budgets yet: they're optional.
                if (budgets.isEmpty) _noBudgetsHint(budgets),

                // Category envelopes, grouped under Needs / Wants / Savings.
                for (final bucket in buckets)
                  ..._envelopeSection(
                    bucket,
                    budgets
                        .where(
                          (b) =>
                              TransactionCategory.getByName(
                                b.category,
                              ).bucket ==
                              bucket,
                        )
                        .toList(),
                  ),
              ],
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
      ),
    );
  }

  /// 'December 2026', or with a custom start day 'December 2026 ·
  /// 25 Nov – 24 Dec'.
  String _budgetMonthTitle() {
    final key = budgetMonthOf(DateTime.now());
    final parts = key.split('-').map(int.parse).toList();
    final name = DateFormat('MMMM yyyy').format(DateTime(parts[0], parts[1]));
    final span = budgetMonthSpan(key);
    return span == null ? name : '$name · $span';
  }

  /// Days left in the current month, today included.
  int _daysLeft() {
    return daysLeftInMonth(DateTime.now());
  }

  /// Month at a glance: spent of budget, what's left and per day.
  /// Shown when no category has a budget yet: they're optional, the
  /// daily limit already works from the salary.
  Widget _noBudgetsHint(List<BudgetModel> budgets) {
    final colors = context.colors;
    return Card(
      color: colors.cardBg,
      margin: const EdgeInsets.only(top: AppSizes.sm),
      child: Padding(
        padding: const EdgeInsets.all(AppSizes.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'No category budgets yet',
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.bold,
              ),
            ),
            AppSizes.h4,
            Text(
              'You don\'t need one for every category. Your daily limit '
              'already comes from your salary\'s needs and wants. Add '
              'budgets only for the categories you want to keep an eye on, '
              'like Dining Out or Shopping.',
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
            AppSizes.h12,
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => _showAddBudgetDialog(context, budgets),
                  child: const Text('Add a category budget'),
                ),
                TextButton(
                  onPressed: () => _showSalaryPlannerSheet(context),
                  child: const Text('Plan with my salary'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Income not yet given to a category, with Assign; or how far the
  /// categories go past the income; or a nudge to set the income.
  Widget _unallocatedRow(double limit, double? income) {
    final colors = context.colors;
    final free = income == null ? null : income - limit;
    final over = free != null && free < 0;
    final (
      String text,
      Color tint,
      String action,
      VoidCallback onTap,
    ) = switch (free) {
      null => (
        'Set your monthly income to see what\'s left to assign',
        colors.textSecondary,
        'Set income',
        () => _showSalaryPlannerSheet(context),
      ),
      _ when over => (
        'Categories are ${_formatCurrency(-free)} over your income',
        colors.error,
        'Fix',
        () {
          // Give back from the category with the most left unspent.
          final budgets = [...?ref.read(budgetListProvider).valueOrNull]
            ..sort(
              (a, b) => (b.limitAmount - b.spentAmount).compareTo(
                a.limitAmount - a.spentAmount,
              ),
            );
          showMoveMoney(
            context,
            from: budgets.isEmpty ? unallocated : budgets.first.category,
            to: unallocated,
          );
        },
      ),
      _ => (
        free == 0
            ? 'All of your income is assigned'
            : '${_formatCurrency(free)} unallocated',
        free == 0 ? colors.success : colors.textPrimary,
        'Assign',
        () => showMoveMoney(context),
      ),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppSizes.radiusSm),
      ),
      child: Row(
        children: [
          Icon(
            over ? Icons.warning_amber_rounded : Icons.savings_outlined,
            size: 18,
            color: tint,
          ),
          AppSizes.w8,
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: tint,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (free != 0) TextButton(onPressed: onTap, child: Text(action)),
        ],
      ),
    );
  }

  /// The month at a glance, always shown. With a salary (or a typical
  /// income) it's measured against that: everything spent and saved this
  /// month, and what's left. The daily limit comes from the salary's needs
  /// and wants, not from how many categories have budgets. Without an
  /// income it falls back to the category budgets.
  Widget _summaryCard(
    double envelopeLimit,
    double envelopeSpent,
    double? income,
  ) {
    final colors = context.colors;
    final split = ref.watch(salarySplitProvider).valueOrNull;
    final daily = ref.watch(dailyBudgetStatusProvider).valueOrNull?.budget;
    final fromSalary = split != null;
    final limit = fromSalary ? split.plan.income : envelopeLimit;
    final spent = fromSalary
        ? split.needs + split.wants + split.savings
        : envelopeSpent;
    final left = limit - spent;
    final ratio = limit > 0 ? spent / limit : 0.0;
    final days = _daysLeft();
    final perDay = left > 0 ? left / days : 0.0;
    final over = left < 0;

    Widget stat(String label, String value, Color color) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(color: colors.textSecondary, fontSize: 11),
          ),
          AppSizes.h4,
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                color: color,
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.all(AppSizes.md),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppSizes.radiusLg),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.primary.withValues(alpha: 0.22), colors.cardBg],
        ),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _budgetMonthTitle(),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                '$days ${days == 1 ? 'day' : 'days'} left',
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
              ),
            ],
          ),
          AppSizes.h12,
          Row(
            children: [
              stat(
                fromSalary ? 'Income' : 'Budget',
                _formatCurrency(limit),
                colors.textPrimary,
              ),
              stat('Spent', _formatCurrency(spent), colors.textPrimary),
              stat(
                'Left',
                _formatCurrency(left),
                over ? colors.error : colors.success,
              ),
            ],
          ),
          AppSizes.h12,
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio.clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: colors.border,
              valueColor: AlwaysStoppedAnimation<Color>(
                _getProgressColor(ratio),
              ),
            ),
          ),
          AppSizes.h8,
          Text(
            [
              if (daily != null)
                'You can spend ${_formatCurrency(daily.todayLimit)} today '
                    'on needs and wants'
              else if (!over && perDay > 0)
                'About ${_formatCurrency(perDay)} a day to stay on budget',
              if (over)
                fromSalary
                    ? 'You have spent more than this month\'s income'
                    : 'You have spent more than this month\'s budget',
              if (fromSalary && split.savings > 0)
                '${_formatCurrency(split.savings)} of it saved',
            ].join(' · '),
            style: TextStyle(color: colors.textSecondary, fontSize: 11),
          ),
          AppSizes.h12,
          _unallocatedRow(envelopeLimit, income ?? split?.plan.income),
        ],
      ),
    );
  }

  /// Plan, add, transfer and history, as four equal buttons.
  Widget _actionsRow(BuildContext context, List<BudgetModel> budgets) {
    final colors = context.colors;
    Widget action(IconData icon, String label, VoidCallback onTap) => Expanded(
      child: Material(
        color: colors.cardBg,
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppSizes.radiusMd),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              children: [
                Icon(icon, color: colors.primary, size: 20),
                AppSizes.h4,
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textPrimary, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Row(
      children: [
        action(
          Icons.calculate_outlined,
          'Plan salary',
          () => _showSalaryPlannerSheet(context),
        ),
        AppSizes.w8,
        action(
          Icons.add_rounded,
          'Add',
          () => _showAddBudgetDialog(context, budgets),
        ),
        AppSizes.w8,
        action(
          Icons.compare_arrows_rounded,
          'Move money',
          () => showMoveMoney(context),
        ),
        AppSizes.w8,
        action(
          Icons.history_rounded,
          'History',
          () => _showHistorySheet(context),
        ),
      ],
    );
  }

  /// A heading and the envelopes of one group; nothing when it's empty.
  List<Widget> _envelopeSection(BudgetBucket bucket, List<BudgetModel> list) {
    if (list.isEmpty) return const [];
    final colors = context.colors;
    list.sort((a, b) {
      double r(BudgetModel m) =>
          m.limitAmount > 0 ? m.spentAmount / m.limitAmount : 0;
      return r(b).compareTo(r(a)); // closest to the limit first
    });
    return [
      AppSizes.h24,
      Row(
        children: [
          Container(
            width: 4,
            height: 16,
            decoration: BoxDecoration(
              color: bucket.color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          AppSizes.w8,
          Text(
            bucket.displayName,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
          AppSizes.w8,
          Text(
            '${list.length}',
            style: TextStyle(color: colors.textMuted, fontSize: 12),
          ),
        ],
      ),
      AppSizes.h8,
      for (final b in list) _envelopeTile(b),
    ];
  }

  Widget _envelopeTile(BudgetModel b) {
    final colors = context.colors;
    final cat = TransactionCategory.getByName(b.category);
    final isSavings = cat.bucket == BudgetBucket.savings;
    final ratio = b.limitAmount > 0 ? b.spentAmount / b.limitAmount : 0.0;
    final left = b.limitAmount - b.spentAmount;
    // Savings envelopes are targets: filling them up is good.
    final barColor = isSavings
        ? (ratio >= 1 ? colors.success : cat.bucket.color)
        : _getProgressColor(ratio);
    final String status;
    final Color statusColor;
    if (isSavings) {
      status = left > 0 ? '${_formatCurrency(left)} to go' : 'Target reached';
      statusColor = left > 0 ? colors.textSecondary : colors.success;
    } else if (left < 0) {
      status = '⚠ Over budget · spent ${_formatCurrency(b.spentAmount)}';
      statusColor = colors.error;
    } else {
      final perDay = left / _daysLeft();
      status =
          'Spent ${_formatCurrency(b.spentAmount)} · '
          '${_formatCurrency(perDay)}/day left';
      statusColor = ratio >= 0.8 ? colors.warning : colors.textSecondary;
    }
    // Spending envelopes show what's left, counting down past zero into
    // negative; savings envelopes show what's been put in.
    final headline = isSavings ? b.spentAmount : left;
    final headlineColor = !isSavings && left < 0
        ? colors.error
        : colors.textPrimary;

    return Card(
      color: colors.cardBg,
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        onTap: () => _showEditBudgetDialog(context, b),
        child: Padding(
          padding: const EdgeInsets.all(AppSizes.md - 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: cat.bucket.color.withValues(alpha: 0.15),
                    child: Text(cat.icon, style: const TextStyle(fontSize: 18)),
                  ),
                  AppSizes.w12,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          b.category,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        AppSizes.h4,
                        Text(
                          status,
                          style: TextStyle(color: statusColor, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  AppSizes.w8,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _formatCurrency(headline),
                        style: TextStyle(
                          color: headlineColor,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        isSavings
                            ? 'of ${_formatCurrency(b.limitAmount)}'
                            : 'left of ${_formatCurrency(b.limitAmount)}',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              AppSizes.h12,
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: ratio.clamp(0.0, 1.0),
                  backgroundColor: colors.border,
                  valueColor: AlwaysStoppedAnimation<Color>(barColor),
                  minHeight: 6,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
