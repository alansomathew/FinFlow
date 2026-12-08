import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../../utils/month_key.dart';
import '../../transactions/domain/transaction.dart';
import '../data/budget_repository.dart';

final _money = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

/// Where money moves from or to: a category, or the unallocated part of
/// the month's income.
const unallocated = '__unallocated__';

/// Income not given to any category this month (negative when categories
/// hold more than the income); null when no income is set.
double? unallocatedAmount(double? income, List<BudgetModel> budgets) {
  if (income == null) return null;
  return income - budgets.fold(0.0, (s, b) => s + b.limitAmount);
}

/// Saves [category]'s limit as [limit], keeping its rollover settings.
Future<void> _setLimit(
  WidgetRef ref,
  String category,
  double limit,
  String month,
  BudgetModel? existing,
) {
  return ref
      .read(budgetListProvider.notifier)
      .setLimit(
        category,
        limit < 0 ? 0 : limit,
        existing?.monthYear ?? month,
        rolloverEnabled: existing?.rolloverEnabled ?? false,
        carriedIn: existing?.carriedIn ?? 0,
      );
}

/// Opens "Move money": from Unallocated or a category, to a category (or
/// back to Unallocated). The total budget only changes when Unallocated
/// is one side.
Future<void> showMoveMoney(
  BuildContext context, {
  String from = unallocated,
  String? to,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: context.colors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppSizes.radiusLg),
      ),
    ),
    builder: (_) => _MoveMoneySheet(initialFrom: from, initialTo: to),
  );
}

class _MoveMoneySheet extends ConsumerStatefulWidget {
  const _MoveMoneySheet({required this.initialFrom, this.initialTo});

  final String initialFrom;
  final String? initialTo;

  @override
  ConsumerState<_MoveMoneySheet> createState() => _MoveMoneySheetState();
}

class _MoveMoneySheetState extends ConsumerState<_MoveMoneySheet> {
  late String _from = widget.initialFrom;
  String? _to;
  final _amount = TextEditingController();
  bool _saving = false;
  final _month = budgetMonthOf(DateTime.now());

  @override
  void initState() {
    super.initState();
    _to = widget.initialTo;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  double get _value =>
      double.tryParse(_amount.text.replaceAll(',', '').trim()) ?? 0;

  Future<void> _save(Map<String, BudgetModel> budgets) async {
    final to = _to;
    final amount = _value;
    if (to == null || amount <= 0 || to == _from) return;
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (_from != unallocated) {
      final source = budgets[_from]!;
      await _setLimit(ref, _from, source.limitAmount - amount, _month, source);
    }
    if (to != unallocated) {
      final target = budgets[to];
      await _setLimit(
        ref,
        to,
        (target?.limitAmount ?? 0) + amount,
        _month,
        target,
      );
    }
    navigator.pop();
    String label(String key) => key == unallocated ? 'Unallocated' : key;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Moved ${_money.format(amount)} from ${label(_from)} to ${label(to)}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final budgetList = ref.watch(budgetListProvider).valueOrNull ?? [];
    final budgets = {for (final b in budgetList) b.category: b};
    final income = ref.watch(monthlyIncomeProvider(_month)).valueOrNull;
    final free = unallocatedAmount(income, budgetList);
    final amount = _value;

    // Spending categories: budgeted ones (with what's unspent), then the
    // rest, which a move can give a first budget.
    final categories =
        TransactionCategory.all
            .where(
              (c) =>
                  c.bucket != BudgetBucket.income &&
                  c.bucket != BudgetBucket.transfer,
            )
            .toList()
          ..sort((a, b) {
            final ab = budgets.containsKey(a.name) ? 0 : 1;
            final bb = budgets.containsKey(b.name) ? 0 : 1;
            return ab != bb ? ab - bb : a.name.compareTo(b.name);
          });

    String describe(String key) {
      if (key == unallocated) {
        return free == null
            ? 'Unallocated (set your income first)'
            : 'Unallocated · ${_money.format(free)}';
      }
      final b = budgets[key];
      if (b == null) return '$key · no budget yet';
      final unspent = b.limitAmount - b.spentAmount;
      return '$key · ${_money.format(b.limitAmount)} '
          '(${_money.format(unspent)} unspent)';
    }

    final fromKeys = [
      unallocated,
      for (final c in categories)
        if (budgets.containsKey(c.name)) c.name,
    ];
    if (!fromKeys.contains(_from)) _from = unallocated;
    final toKeys = [
      if (_from != unallocated) unallocated,
      for (final c in categories)
        if (c.name != _from) c.name,
    ];
    if (_to != null && !toKeys.contains(_to)) _to = null;

    // What the move would do, so nothing goes over without a warning.
    String? warning;
    if (amount > 0) {
      if (_from == unallocated) {
        if (free == null) {
          warning =
              'No monthly income is set, so this adds to your budget '
              'without a limit. Set your income in the salary planner.';
        } else if (amount > free) {
          warning =
              'Only ${_money.format(free < 0 ? 0 : free)} is unallocated. '
              'This puts your budget ${_money.format(amount - free)} over '
              'your income. Take it from a category instead?';
        }
      } else {
        final source = budgets[_from]!;
        final unspent = source.limitAmount - source.spentAmount;
        if (amount > source.limitAmount) {
          warning =
              '$_from only has ${_money.format(source.limitAmount)}; it '
              'can\'t give more than that.';
        } else if (amount > unspent) {
          warning =
              '$_from has spent ${_money.format(source.spentAmount)} '
              'already: this leaves it ${_money.format(unspent - amount)} '
              '(over budget).';
        }
      }
    }
    final blocked =
        _from != unallocated &&
        amount > (budgets[_from]?.limitAmount ?? double.infinity);

    // Short on Unallocated: categories with the most left unspent,
    // Wants before Needs before Savings.
    final suggestions = (_from == unallocated && (free ?? 0) < amount)
        ? (budgetList
                  .where(
                    (b) =>
                        b.category != _to && b.limitAmount - b.spentAmount > 0,
                  )
                  .toList()
                ..sort((a, b) {
                  int order(BudgetModel m) =>
                      switch (TransactionCategory.getByName(
                        m.category,
                      ).bucket) {
                        BudgetBucket.wants => 0,
                        BudgetBucket.needs => 1,
                        _ => 2,
                      };
                  final o = order(a).compareTo(order(b));
                  return o != 0
                      ? o
                      : (b.limitAmount - b.spentAmount).compareTo(
                          a.limitAmount - a.spentAmount,
                        );
                }))
              .take(3)
              .toList()
        : const <BudgetModel>[];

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
            Text(
              'Move money',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              'Your income is shared out between categories. Moving keeps '
              'the total the same; only Unallocated changes it.',
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
            AppSizes.h16,
            DropdownButtonFormField<String>(
              key: ValueKey('from-$_from'),
              initialValue: _from,
              isExpanded: true,
              dropdownColor: colors.surface,
              decoration: const InputDecoration(labelText: 'From'),
              items: [
                for (final k in fromKeys)
                  DropdownMenuItem(
                    value: k,
                    child: Text(
                      describe(k),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colors.textPrimary),
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _from = v ?? unallocated),
            ),
            AppSizes.h12,
            DropdownButtonFormField<String>(
              key: ValueKey('to-$_from-$_to'),
              initialValue: _to,
              isExpanded: true,
              dropdownColor: colors.surface,
              decoration: const InputDecoration(labelText: 'To'),
              hint: const Text('Choose a category'),
              items: [
                for (final k in toKeys)
                  DropdownMenuItem(
                    value: k,
                    child: Text(
                      describe(k),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colors.textPrimary),
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _to = v),
            ),
            AppSizes.h12,
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
              style: TextStyle(color: colors.textPrimary),
              decoration: const InputDecoration(
                labelText: 'Amount',
                prefixText: '₹ ',
              ),
            ),
            if (warning != null) ...[
              AppSizes.h12,
              Container(
                padding: const EdgeInsets.all(AppSizes.sm),
                decoration: BoxDecoration(
                  color: colors.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(AppSizes.radiusSm),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: colors.warning,
                      size: 18,
                    ),
                    AppSizes.w8,
                    Expanded(
                      child: Text(
                        warning,
                        style: TextStyle(color: colors.warning, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (suggestions.isNotEmpty) ...[
              AppSizes.h8,
              Text(
                'Take it from:',
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
              ),
              AppSizes.h4,
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final b in suggestions)
                    ActionChip(
                      label: Text(
                        '${b.category} · '
                        '${_money.format(b.limitAmount - b.spentAmount)} free',
                      ),
                      onPressed: () => setState(() => _from = b.category),
                    ),
                ],
              ),
            ],
            AppSizes.h16,
            ElevatedButton(
              onPressed: _saving || _to == null || amount <= 0 || blocked
                  ? null
                  : () => _save(budgets),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primary,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: Text(
                warning != null && !blocked ? 'Move anyway' : 'Move',
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Removing a category's budget: asks where its unspent money goes
/// (another category, or back to Unallocated) instead of letting it
/// vanish from the total. Returns whether it was removed.
Future<bool> confirmRemoveBudget(
  BuildContext context,
  WidgetRef ref,
  BudgetModel budget,
) async {
  final colors = context.colors;
  final unspent = budget.limitAmount - budget.spentAmount;
  final others =
      (ref.read(budgetListProvider).valueOrNull ?? [])
          .where((b) => b.category != budget.category)
          .map((b) => b.category)
          .toList()
        ..sort();
  String target = unallocated;

  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        backgroundColor: colors.surface,
        title: Text('Remove ${budget.category}\'s budget?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              unspent > 0
                  ? '${_money.format(unspent)} of its '
                        '${_money.format(budget.limitAmount)} is unspent. '
                        'Where should it go?'
                  : 'It has no unspent money to move.',
              style: TextStyle(color: colors.textSecondary),
            ),
            if (unspent > 0) ...[
              AppSizes.h12,
              DropdownButtonFormField<String>(
                initialValue: target,
                isExpanded: true,
                dropdownColor: colors.surface,
                decoration: const InputDecoration(labelText: 'Move it to'),
                items: [
                  DropdownMenuItem(
                    value: unallocated,
                    child: Text(
                      'Unallocated (assign it later)',
                      style: TextStyle(color: colors.textPrimary),
                    ),
                  ),
                  for (final c in others)
                    DropdownMenuItem(
                      value: c,
                      child: Text(
                        c,
                        style: TextStyle(color: colors.textPrimary),
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => target = v ?? unallocated),
              ),
            ],
            if (budget.spentAmount > 0) ...[
              AppSizes.h8,
              Text(
                'What it already spent (${_money.format(budget.spentAmount)}) '
                'stays in your transactions.',
                style: TextStyle(color: colors.textMuted, fontSize: 11),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Remove', style: TextStyle(color: colors.error)),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return false;

  final notifier = ref.read(budgetListProvider.notifier);
  if (unspent > 0 && target != unallocated) {
    final dest = (ref.read(budgetListProvider).valueOrNull ?? [])
        .where((b) => b.category == target)
        .firstOrNull;
    await _setLimit(
      ref,
      target,
      (dest?.limitAmount ?? 0) + unspent,
      budget.monthYear,
      dest,
    );
  }
  await notifier.remove(budget.category, budget.monthYear);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          unspent > 0 && target != unallocated
              ? '${budget.category} removed · ${_money.format(unspent)} '
                    'moved to $target'
              : '${budget.category} removed · ${_money.format(unspent > 0 ? unspent : 0)} '
                    'is now unallocated',
        ),
      ),
    );
  }
  return true;
}
