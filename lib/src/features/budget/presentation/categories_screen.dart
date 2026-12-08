import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../../utils/month_key.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../data/budget_repository.dart';
import '../data/custom_categories_repository.dart';
import 'move_money_sheet.dart';
import 'new_category_sheet.dart';

final _money = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

/// Every category, built-in and the user's own, grouped by Needs, Wants,
/// Savings and Income, with this month's spending (or income) and its
/// budget. Tap a spending category to set, change or remove its budget.
class CategoriesScreen extends ConsumerWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    // Loads the user's own categories into TransactionCategory.all.
    ref.watch(customCategoryListProvider);
    final budgets = ref.watch(budgetListProvider).valueOrNull ?? [];
    final txs = ref.watch(transactionListProvider).valueOrNull ?? [];
    final now = DateTime.now();
    final month = budgetMonthOf(now);

    // This month's total per category (transfers left out).
    final totals = <String, double>{};
    for (final t in txs) {
      if (t.isTransfer || budgetMonthOf(t.date) != month) continue;
      totals[t.category] = (totals[t.category] ?? 0) + t.amount;
    }
    final budgetOf = {for (final b in budgets) b.category: b};
    final customNames = {
      for (final c in TransactionCategory.custom) c.name.toLowerCase(),
    };

    const groups = [
      BudgetBucket.needs,
      BudgetBucket.wants,
      BudgetBucket.savings,
      BudgetBucket.income,
    ];
    final all = TransactionCategory.all;
    final spent = all
        .where((c) => c.bucket != BudgetBucket.income)
        .fold(0.0, (s, c) => s + (totals[c.name] ?? 0));
    final received = all
        .where((c) => c.bucket == BudgetBucket.income)
        .fold(0.0, (s, c) => s + (totals[c.name] ?? 0));

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        foregroundColor: colors.textPrimary,
        title: const Text('Categories'),
        actions: [
          TextButton.icon(
            onPressed: () => showNewCategorySheet(context),
            icon: Icon(Icons.add, color: colors.primary),
            label: Text('New', style: TextStyle(color: colors.primary)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSizes.md,
          AppSizes.sm,
          AppSizes.md,
          AppSizes.xl,
        ),
        children: [
          Text(
            '${DateFormat('MMMM').format(now)}: spent ${_money.format(spent)}'
            ' · received ${_money.format(received)}',
            style: TextStyle(color: colors.textSecondary, fontSize: 12),
          ),
          for (final group in groups) ...[
            AppSizes.h16,
            Row(
              children: [
                Container(
                  width: 4,
                  height: 16,
                  decoration: BoxDecoration(
                    color: group.color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                AppSizes.w8,
                Text(
                  group.displayName,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            AppSizes.h8,
            for (final c in _sorted(
              all.where((c) => c.bucket == group).toList(),
              totals,
              budgetOf,
            ))
              _CategoryTile(
                category: c,
                total: totals[c.name] ?? 0,
                budget: budgetOf[c.name],
                isCustom: customNames.contains(c.name.toLowerCase()),
                month: month,
              ),
          ],
        ],
      ),
    );
  }

  /// Budgeted first, then by this month's amount, then by name.
  static List<TransactionCategory> _sorted(
    List<TransactionCategory> list,
    Map<String, double> totals,
    Map<String, BudgetModel> budgets,
  ) {
    return list..sort((a, b) {
      final ab = budgets.containsKey(a.name) ? 0 : 1;
      final bb = budgets.containsKey(b.name) ? 0 : 1;
      if (ab != bb) return ab - bb;
      final byAmount = (totals[b.name] ?? 0).compareTo(totals[a.name] ?? 0);
      return byAmount != 0 ? byAmount : a.name.compareTo(b.name);
    });
  }
}

class _CategoryTile extends ConsumerWidget {
  const _CategoryTile({
    required this.category,
    required this.total,
    required this.budget,
    required this.isCustom,
    required this.month,
  });

  final TransactionCategory category;
  final double total;
  final BudgetModel? budget;
  final bool isCustom;
  final String month;

  bool get _isIncome => category.bucket == BudgetBucket.income;

  Future<void> _editBudget(BuildContext context, WidgetRef ref) async {
    final b = budget;
    final controller = TextEditingController(
      text: b == null ? '' : b.baseLimit.toStringAsFixed(0),
    );
    final colors = context.colors;
    final result = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: colors.surface,
        title: Text('${category.icon}  ${category.name}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Monthly budget',
            prefixText: '₹ ',
            helperText: 'Spent so far this month: ${_money.format(total)}',
          ),
        ),
        actions: [
          if (b != null)
            TextButton(
              // -1 means "remove the budget".
              onPressed: () => Navigator.pop(context, -1.0),
              child: Text('Remove', style: TextStyle(color: colors.error)),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(
              context,
              double.tryParse(controller.text.replaceAll(',', '').trim()),
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null) return;
    final notifier = ref.read(budgetListProvider.notifier);
    if (result < 0) {
      // Where its unspent money goes is asked, not lost.
      if (b != null && context.mounted) {
        await confirmRemoveBudget(context, ref, b);
      }
      return;
    }
    if (result == 0) return;
    await notifier.setLimit(
      category.name,
      // The user's own limit; money carried in from last month stays.
      result + (b?.carriedIn ?? 0),
      b?.monthYear ?? month,
      rolloverEnabled: b?.rolloverEnabled ?? false,
      carriedIn: b?.carriedIn ?? 0,
    );
  }

  CustomCategoryModel? _custom(WidgetRef ref) {
    final list = ref.read(customCategoryListProvider).valueOrNull ?? const [];
    for (final c in list) {
      if (c.name.toLowerCase() == category.name.toLowerCase()) return c;
    }
    return null;
  }

  Future<void> _refreshLists(WidgetRef ref) => Future.wait([
    ref.read(transactionListProvider.notifier).refresh(),
    ref.read(budgetListProvider.notifier).refresh(),
  ]);

  Future<void> _rename(BuildContext context, WidgetRef ref) async {
    final custom = _custom(ref);
    if (custom == null) return;
    final controller = TextEditingController(text: custom.name);
    final taken = {
      for (final c in TransactionCategory.all) c.name.toLowerCase(),
      TransactionCategory.transfer.name.toLowerCase(),
      TransactionCategory.cardPayment.name.toLowerCase(),
    }..remove(custom.name.toLowerCase());
    final newName = await showDialog<String>(
      context: context,
      builder: (dialog) {
        String? error;
        return StatefulBuilder(
          builder: (dialog, setState) => AlertDialog(
            title: const Text('Rename category'),
            content: TextField(
              controller: controller,
              autofocus: true,
              maxLength: 30,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Name',
                errorText: error,
                helperText: 'Its transactions and budgets keep it',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final name = controller.text.trim();
                  if (name.isEmpty) {
                    setState(() => error = 'Enter a name');
                  } else if (taken.contains(name.toLowerCase())) {
                    setState(() => error = 'A category has that name');
                  } else {
                    Navigator.pop(dialog, name);
                  }
                },
                child: const Text('Rename'),
              ),
            ],
          ),
        );
      },
    );
    controller.dispose();
    if (newName == null || newName == custom.name) return;
    await ref.read(customCategoryListProvider.notifier).rename(custom, newName);
    await _refreshLists(ref);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Renamed to $newName')),
      );
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final custom = _custom(ref);
    if (custom == null) return;
    // Its transactions need a new home: same group first.
    final options = [
      ...TransactionCategory.all.where(
        (c) =>
            c.name != custom.name &&
            c.bucket == custom.bucket,
      ),
      ...TransactionCategory.all.where(
        (c) =>
            c.name != custom.name &&
            c.bucket != custom.bucket &&
            (c.bucket == BudgetBucket.income) ==
                (custom.bucket == BudgetBucket.income),
      ),
    ];
    if (options.isEmpty) return;
    var moveTo = options.first;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setState) => AlertDialog(
          title: Text('Delete "${custom.name}"?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Its budgets are removed. Move its transactions and '
                'recurring payments to:',
              ),
              AppSizes.h12,
              DropdownButtonFormField<String>(
                initialValue: moveTo.name,
                isExpanded: true,
                items: [
                  for (final c in options)
                    DropdownMenuItem(
                      value: c.name,
                      child: Text('${c.icon}  ${c.name}'),
                    ),
                ],
                onChanged: (v) => setState(
                  () => moveTo = options.firstWhere((c) => c.name == v),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(
                'Delete',
                style: TextStyle(color: dialog.colors.error),
              ),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final moved = await ref
        .read(customCategoryListProvider.notifier)
        .delete(custom, moveTo);
    await _refreshLists(ref);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            moved == 0
                ? 'Deleted "${custom.name}"'
                : 'Deleted "${custom.name}"; $moved transaction'
                      '${moved == 1 ? '' : 's'} moved to ${moveTo.name}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final b = budget;
    final left = b == null ? 0.0 : b.limitAmount - b.spentAmount;
    final isSavings = category.bucket == BudgetBucket.savings;
    final ratio = b == null || b.limitAmount <= 0
        ? 0.0
        : b.spentAmount / b.limitAmount;

    final String subtitle;
    final Color subtitleColor;
    if (_isIncome) {
      subtitle = total > 0 ? 'Received this month' : 'Nothing yet this month';
      subtitleColor = colors.textSecondary;
    } else if (b == null) {
      subtitle = 'No budget · tap to set one';
      subtitleColor = colors.textMuted;
    } else if (isSavings) {
      subtitle = left > 0
          ? '${_money.format(left)} to go of ${_money.format(b.limitAmount)}'
          : 'Target of ${_money.format(b.limitAmount)} reached';
      subtitleColor = left > 0 ? colors.textSecondary : colors.success;
    } else {
      subtitle =
          '${_money.format(left)} left of ${_money.format(b.limitAmount)}';
      subtitleColor = left < 0
          ? colors.error
          : ratio >= 0.8
          ? colors.warning
          : colors.textSecondary;
    }
    final barColor = isSavings
        ? (ratio >= 1 ? colors.success : category.bucket.color)
        : ratio > 1
        ? colors.error
        : ratio >= 0.8
        ? colors.warning
        : colors.success;

    return Card(
      color: colors.cardBg,
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        onTap: _isIncome ? null : () => _editBudget(context, ref),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: category.bucket.color.withValues(
                      alpha: 0.15,
                    ),
                    child: Text(
                      category.icon,
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
                  AppSizes.w12,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                category.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (isCustom) ...[
                              AppSizes.w8,
                              Text(
                                'Yours',
                                style: TextStyle(
                                  color: colors.primary,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ],
                        ),
                        AppSizes.h4,
                        Text(
                          subtitle,
                          style: TextStyle(color: subtitleColor, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  AppSizes.w8,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _money.format(total),
                        style: TextStyle(
                          color: _isIncome
                              ? colors.success
                              : colors.textPrimary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        _isIncome ? 'received' : 'spent',
                        style: TextStyle(color: colors.textMuted, fontSize: 10),
                      ),
                    ],
                  ),
                  if (isCustom)
                    PopupMenuButton<String>(
                      tooltip: 'Rename or delete',
                      icon: Icon(Icons.more_vert, color: colors.textMuted),
                      onSelected: (action) => action == 'rename'
                          ? _rename(context, ref)
                          : _delete(context, ref),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'rename', child: Text('Rename')),
                        PopupMenuItem(value: 'delete', child: Text('Delete')),
                      ],
                    ),
                ],
              ),
              if (b != null) ...[
                AppSizes.h8,
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: ratio.clamp(0.0, 1.0),
                    minHeight: 5,
                    backgroundColor: colors.border,
                    valueColor: AlwaysStoppedAnimation(barColor),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
