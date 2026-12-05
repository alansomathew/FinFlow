import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../../utils/month_key.dart';
import '../../transactions/domain/transaction.dart';
import '../data/budget_repository.dart';
import 'commitments_card.dart';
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

  // Envelope Transfer Dialog
  void _showTransferDialog(BuildContext context, List<BudgetModel> budgets) {
    if (budgets.length < 2) return;
    final colors = context.colors;

    BudgetModel source = budgets.first;
    BudgetModel destination = budgets[1];
    final amountController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            final crossBucket =
                TransactionCategory.getByName(source.category).bucket !=
                TransactionCategory.getByName(destination.category).bucket;

            return AlertDialog(
              backgroundColor: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppSizes.radiusMd),
              ),
              title: const Text(
                'Envelope Transfer',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Move money from one budget envelope to another.',
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                  AppSizes.h12,

                  // Source Dropdown
                  DropdownButtonFormField<BudgetModel>(
                    initialValue: source,
                    dropdownColor: colors.surface,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'From (Source Envelope)',
                      labelStyle: TextStyle(color: colors.textSecondary),
                    ),
                    items: budgets.map((b) {
                      return DropdownMenuItem<BudgetModel>(
                        value: b,
                        child: Text(
                          '${b.category} (Limit: ₹${b.limitAmount.toStringAsFixed(0)})',
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setStateDialog(() {
                          source = val;
                          if (destination.category == source.category) {
                            destination = budgets.firstWhere(
                              (b) => b.category != source.category,
                              orElse: () => destination,
                            );
                          }
                        });
                      }
                    },
                  ),
                  AppSizes.h12,

                  // Destination Dropdown
                  DropdownButtonFormField<BudgetModel>(
                    key: ValueKey(destination),
                    initialValue: destination,
                    dropdownColor: colors.surface,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'To (Destination Envelope)',
                      labelStyle: TextStyle(color: colors.textSecondary),
                    ),
                    items: budgets
                        .where((b) => b.category != source.category)
                        .map((b) {
                          return DropdownMenuItem<BudgetModel>(
                            value: b,
                            child: Text(b.category),
                          );
                        })
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setStateDialog(() {
                          destination = val;
                        });
                      }
                    },
                  ),
                  AppSizes.h12,

                  // Amount
                  TextField(
                    controller: amountController,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Transfer Amount',
                      labelStyle: TextStyle(color: colors.textSecondary),
                      fillColor: colors.cardBg,
                      filled: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppSizes.radiusSm),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),

                  if (crossBucket) ...[
                    AppSizes.h12,
                    Container(
                      padding: const EdgeInsets.all(AppSizes.sm),
                      decoration: BoxDecoration(
                        color: colors.warning.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(AppSizes.radiusSm),
                        border: Border.all(
                          color: colors.warning.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            color: colors.warning,
                            size: 18,
                          ),
                          AppSizes.w8,
                          Expanded(
                            child: Text(
                              'Cross-bucket transfer: moving money from '
                              '${TransactionCategory.getByName(source.category).bucket.displayName} '
                              'into ${TransactionCategory.getByName(destination.category).bucket.displayName} '
                              'shifts your 50/30/20 split.',
                              style: TextStyle(
                                color: colors.warning,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    'Cancel',
                    style: TextStyle(color: colors.textSecondary),
                  ),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final transferAmount =
                        double.tryParse(amountController.text) ?? 0.0;
                    if (transferAmount <= 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Enter a valid amount')),
                      );
                      return;
                    }
                    if (source.limitAmount < transferAmount) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Insufficient funds in source envelope',
                          ),
                        ),
                      );
                      return;
                    }

                    // Process envelopes limit modification
                    final notifier = ref.read(budgetListProvider.notifier);
                    await notifier.setLimit(
                      source.category,
                      source.limitAmount - transferAmount,
                      source.monthYear,
                      rolloverEnabled: source.rolloverEnabled,
                      carriedIn: source.carriedIn,
                    );
                    await notifier.setLimit(
                      destination.category,
                      destination.limitAmount + transferAmount,
                      destination.monthYear,
                      rolloverEnabled: destination.rolloverEnabled,
                      carriedIn: destination.carriedIn,
                    );

                    if (context.mounted) {
                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Transferred ${_formatCurrency(transferAmount)} from ${source.category} to ${destination.category}',
                          ),
                          backgroundColor: colors.success,
                        ),
                      );
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.primary,
                  ),
                  child: const Text(
                    'Transfer',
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

  void _showSalaryPlannerSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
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
                await ref
                    .read(budgetListProvider.notifier)
                    .remove(budget.category, budget.monthYear);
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
        .watch(monthlyIncomeProvider(monthKeyOf(DateTime.now())))
        .valueOrNull;
    final colors = context.colors;

    return Scaffold(
      backgroundColor: colors.background,
      body: budgetsAsync.when(
        data: (budgets) {
          if (budgets.isEmpty) {
            // Empty state leads with the salary planner (enter income, get
            // a suggested 50/30/20 split to allocate against) rather than
            // the bare per-category dialog -- a much better starting point
            // than picking categories one at a time with no sense yet of
            // how much should go to each.
            return SingleChildScrollView(
              padding: const EdgeInsets.all(AppSizes.lg),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SalarySplitCard(),
                    const CommitmentsCard(),
                    Icon(
                      Icons.calculate_outlined,
                      color: colors.textSecondary,
                      size: 40,
                    ),
                    AppSizes.h12,
                    Text(
                      income == null
                          ? 'No budgets defined yet.'
                          : 'Monthly income ${_formatCurrency(income)} saved.',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                    AppSizes.h4,
                    Text(
                      income == null
                          ? 'Enter your monthly salary to get a suggested '
                                '50/30/20 split, then allocate it across '
                                'categories.'
                          : 'Next, open the planner and give each Needs, '
                                'Wants and Savings category a limit. Your '
                                'income alone is not a budget yet.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.textMuted, fontSize: 12),
                    ),
                    AppSizes.h16,
                    ElevatedButton.icon(
                      onPressed: () => _showSalaryPlannerSheet(context),
                      icon: const Icon(
                        Icons.calculate_outlined,
                        color: Colors.white,
                      ),
                      label: Text(
                        income == null
                            ? 'Plan with My Salary'
                            : 'Split My Income',
                        style: const TextStyle(color: Colors.white),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.primary,
                      ),
                    ),
                    AppSizes.h8,
                    TextButton(
                      onPressed: () => _showAddBudgetDialog(context, budgets),
                      child: Text(
                        'Or add a single category budget',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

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

                // Envelope limits by group.
                Card(
                  color: colors.cardBg,
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSizes.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Envelopes by group',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        AppSizes.h12,
                        for (final bucket in buckets) ...[
                          _buildBucketAllocationRow(
                            totalLimit > 0
                                ? '${bucket.displayName} · '
                                      '${(limitOf(bucket) / totalLimit * 100).round()}% of budget'
                                : bucket.displayName,
                            spentOf(bucket),
                            limitOf(bucket),
                            bucket.color,
                            isTarget: bucket == BudgetBucket.savings,
                          ),
                          if (bucket != buckets.last) AppSizes.h12,
                        ],
                      ],
                    ),
                  ),
                ),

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

  /// Days left in the current month, today included.
  int _daysLeft() {
    final now = DateTime.now();
    final last = DateTime(now.year, now.month + 1, 0).day;
    return last - now.day + 1;
  }

  /// Month at a glance: spent of budget, what's left and per day.
  Widget _summaryCard(double limit, double spent, double? income) {
    final colors = context.colors;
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
                  DateFormat('MMMM yyyy').format(DateTime.now()),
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
              stat('Budget', _formatCurrency(limit), colors.textPrimary),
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
              if (!over && perDay > 0)
                'About ${_formatCurrency(perDay)} a day to stay on budget',
              if (over) 'You have spent more than this month\'s budget',
              if (income != null)
                limit <= income
                    ? '${_formatCurrency(income - limit)} of income not allocated'
                    : 'Budget is ${_formatCurrency(limit - income)} over income',
            ].join(' · '),
            style: TextStyle(color: colors.textSecondary, fontSize: 11),
          ),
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
          'Transfer',
          () => _showTransferDialog(context, budgets),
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

  Widget _buildBucketAllocationRow(
    String title,
    double spent,
    double limit,
    Color color, {
    bool isTarget = false,
  }) {
    final colors = context.colors;
    final ratio = limit > 0 ? (spent / limit) : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              title,
              style: TextStyle(color: colors.textSecondary, fontSize: 11),
            ),
            Text(
              '${_formatCurrency(spent)} / ${_formatCurrency(limit)}',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        AppSizes.h4,
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: ratio.clamp(0.0, 1.0),
            backgroundColor: colors.border,
            valueColor: AlwaysStoppedAnimation<Color>(
              ratio > 1 && !isTarget ? colors.error : color,
            ),
            minHeight: 6,
          ),
        ),
      ],
    );
  }
}
