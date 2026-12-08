import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../../utils/month_key.dart';
import '../../transactions/domain/transaction.dart';
import '../data/budget_repository.dart';
import '../data/custom_categories_repository.dart';

const _icons = [
  '🐾', '👶', '🎁', '💇', '🏋️', '📚', '🚗', '⛽', '🏠', '🧾', //
  '🍔', '☕', '🎮', '🎬', '✈️', '💊', '📱', '🛒', '💡', '🙏',
  '💼', '🧑‍🏫', '🏦', '💰',
];

const _colors = [
  '#6366F1', '#EC4899', '#F59E0B', '#10B981', //
  '#3B82F6', '#EF4444', '#8B5CF6', '#14B8A6',
];

/// Opens the sheet to create a category, and returns it (null when
/// cancelled). [income] creates an income source instead of a spending
/// category. A spending category can get a monthly budget right away.
Future<TransactionCategory?> showNewCategorySheet(
  BuildContext context, {
  bool income = false,
  bool askBudget = true,
}) {
  return showModalBottomSheet<TransactionCategory>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: context.colors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppSizes.radiusLg),
      ),
    ),
    builder: (_) => _NewCategorySheet(income: income, askBudget: askBudget),
  );
}

class _NewCategorySheet extends ConsumerStatefulWidget {
  const _NewCategorySheet({required this.income, required this.askBudget});

  final bool income;
  final bool askBudget;

  @override
  ConsumerState<_NewCategorySheet> createState() => _NewCategorySheetState();
}

class _NewCategorySheetState extends ConsumerState<_NewCategorySheet> {
  final _name = TextEditingController();
  final _budget = TextEditingController();
  String _icon = _icons.first;
  String _color = _colors.first;
  late BudgetBucket _bucket = widget.income
      ? BudgetBucket.income
      : BudgetBucket.wants;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _budget.dispose();
    super.dispose();
  }

  bool _exists(String name) {
    final lower = name.toLowerCase();
    return [
      ...TransactionCategory.presets,
      ...TransactionCategory.custom,
      TransactionCategory.transfer,
      TransactionCategory.cardPayment,
    ].any((c) => c.name.toLowerCase() == lower);
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name');
      return;
    }
    if (_exists(name)) {
      setState(() => _error = '"$name" already exists');
      return;
    }
    final budget = double.tryParse(_budget.text.replaceAll(',', '').trim());
    setState(() {
      _error = null;
      _saving = true;
    });
    final navigator = Navigator.of(context);
    final custom = CustomCategoryModel(
      id: const Uuid().v4(),
      name: name,
      icon: _icon,
      colorHex: _color,
      bucket: _bucket,
    );
    await ref.read(customCategoryListProvider.notifier).add(custom);
    if (!widget.income && budget != null && budget > 0) {
      await ref
          .read(budgetListProvider.notifier)
          .setLimit(name, budget, budgetMonthOf(DateTime.now()));
    }
    navigator.pop(custom.toTransactionCategory());
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    Color hex(String h) => Color(int.parse('FF${h.substring(1)}', radix: 16));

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
              widget.income ? 'New income source' : 'New category',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            AppSizes.h16,
            TextField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              style: TextStyle(color: colors.textPrimary),
              decoration: InputDecoration(
                labelText: 'Name',
                hintText: widget.income ? 'e.g. Rent received' : 'e.g. Pets',
                errorText: _error,
                prefixIcon: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_icon, style: const TextStyle(fontSize: 20)),
                ),
              ),
            ),
            AppSizes.h12,
            Text(
              'Icon',
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
            AppSizes.h8,
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final i in _icons)
                  InkWell(
                    borderRadius: BorderRadius.circular(AppSizes.radiusSm),
                    onTap: () => setState(() => _icon = i),
                    child: Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: i == _icon
                            ? colors.primary.withValues(alpha: 0.2)
                            : colors.cardBg,
                        borderRadius: BorderRadius.circular(AppSizes.radiusSm),
                        border: Border.all(
                          color: i == _icon ? colors.primary : colors.border,
                        ),
                      ),
                      child: Text(i, style: const TextStyle(fontSize: 20)),
                    ),
                  ),
              ],
            ),
            AppSizes.h12,
            Row(
              children: [
                for (final c in _colors)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => setState(() => _color = c),
                      child: CircleAvatar(
                        radius: 14,
                        backgroundColor: hex(c),
                        child: c == _color
                            ? const Icon(
                                Icons.check,
                                size: 16,
                                color: Colors.white,
                              )
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
            if (!widget.income) ...[
              AppSizes.h16,
              Text(
                'Counts as',
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
              ),
              AppSizes.h8,
              SegmentedButton<BudgetBucket>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: BudgetBucket.needs,
                    label: Text('Needs'),
                  ),
                  ButtonSegment(
                    value: BudgetBucket.wants,
                    label: Text('Wants'),
                  ),
                  ButtonSegment(
                    value: BudgetBucket.savings,
                    label: Text('Savings'),
                  ),
                ],
                selected: {_bucket},
                onSelectionChanged: (s) => setState(() => _bucket = s.first),
              ),
              if (widget.askBudget) ...[
                AppSizes.h16,
                TextField(
                  controller: _budget,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  style: TextStyle(color: colors.textPrimary),
                  decoration: const InputDecoration(
                    labelText: 'Monthly budget (optional)',
                    prefixText: '₹ ',
                    helperText:
                        'Each expense in this category comes off this amount',
                  ),
                ),
              ],
            ],
            AppSizes.h24,
            ElevatedButton(
              onPressed: _saving ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primary,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: const Text(
                'Create',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
