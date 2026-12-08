import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../../database/app_database.dart';
import '../../accounts/data/accounts_repository.dart';
import '../data/recurring_repository.dart';

final _money = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

const _frequencyLabels = {
  'daily': 'Every day',
  'weekly': 'Every week',
  'monthly': 'Every month',
};

/// Every repeating transaction (rent, subscriptions...): when it is next
/// posted, and ways to change or stop it. Loan EMIs and investment
/// instalments are managed on their own pages.
class RecurringPaymentsScreen extends ConsumerWidget {
  const RecurringPaymentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final rules = ref.watch(recurringRuleListProvider);
    final accounts = ref.watch(accountListProvider).valueOrNull ?? const [];
    final accountName = {for (final a in accounts) a.id: a.name};

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('Recurring payments')),
      body: rules.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Couldn\'t load: $e')),
        data: (list) {
          if (list.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSizes.lg),
                child: Text(
                  'Nothing repeats yet. When you add a transaction, turn on '
                  '"Repeat" to post it automatically every day, week or '
                  'month.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.textSecondary),
                ),
              ),
            );
          }
          final monthly = list
              .where((r) => r.frequency == 'monthly')
              .fold(0.0, (s, r) => s + r.amount);
          return ListView(
            padding: const EdgeInsets.all(AppSizes.md),
            children: [
              Text(
                '${list.length} repeating · ${_money.format(monthly)} a month '
                'from monthly ones',
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
              ),
              AppSizes.h8,
              for (final r in list)
                Card(
                  color: colors.cardBg,
                  margin: const EdgeInsets.only(bottom: AppSizes.sm),
                  child: ListTile(
                    title: Text(
                      r.payee.isNotEmpty ? r.payee : r.category,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      '${_frequencyLabels[r.frequency] ?? r.frequency} · '
                      'next ${DateFormat('d MMM yyyy').format(r.nextDueDate)}'
                      '\n${r.category}'
                      '${accountName[r.accountId] != null ? ' · ${accountName[r.accountId]}' : ''}',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                    isThreeLine: true,
                    trailing: Text(
                      _money.format(r.amount),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onTap: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      showDragHandle: true,
                      builder: (_) => _EditRuleSheet(rule: r),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _EditRuleSheet extends ConsumerStatefulWidget {
  const _EditRuleSheet({required this.rule});

  final RecurringRule rule;

  @override
  ConsumerState<_EditRuleSheet> createState() => _EditRuleSheetState();
}

class _EditRuleSheetState extends ConsumerState<_EditRuleSheet> {
  late final _amount = TextEditingController(
    text: widget.rule.amount.toStringAsFixed(
      widget.rule.amount == widget.rule.amount.roundToDouble() ? 0 : 2,
    ),
  );
  late final _payee = TextEditingController(text: widget.rule.payee);
  late String _frequency = widget.rule.frequency;
  late DateTime _next = widget.rule.nextDueDate;
  late String _accountId = widget.rule.accountId;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _payee.dispose();
    super.dispose();
  }

  Future<void> _done(Future<void> Function() action, String message) async {
    setState(() => _busy = true);
    await action();
    ref.invalidate(recurringRuleListProvider);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text.replaceAll(',', ''));
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter an amount above zero')),
      );
      return;
    }
    await _done(
      () => ref
          .read(recurringRepositoryProvider)
          .updateRule(
            widget.rule.id,
            amount: amount,
            payee: _payee.text.trim(),
            frequency: _frequency,
            nextDueDate: _next,
            accountId: _accountId,
          ),
      'Saved. Changes apply from the next payment.',
    );
  }

  Future<void> _stop() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Stop repeating?'),
        content: const Text(
          'Nothing more will be posted. Payments already recorded stay in '
          'your transactions; delete them there if they were a mistake.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Stop repeating'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await _done(
      () => ref.read(recurringRepositoryProvider).deactivate(widget.rule.id),
      'Stopped. It won\'t be posted again.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final accounts = ref.watch(accountListProvider).valueOrNull ?? const [];
    final today = DateTime.now();

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSizes.lg,
        0,
        AppSizes.lg,
        AppSizes.lg + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.rule.category,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            AppSizes.h16,
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Amount',
                prefixText: '₹ ',
              ),
            ),
            AppSizes.h12,
            TextField(
              controller: _payee,
              decoration: const InputDecoration(labelText: 'Paid to'),
            ),
            AppSizes.h12,
            DropdownButtonFormField<String>(
              initialValue: _frequency,
              decoration: const InputDecoration(labelText: 'Repeats'),
              items: [
                for (final e in _frequencyLabels.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _frequency = v ?? _frequency),
            ),
            AppSizes.h12,
            if (accounts.isNotEmpty)
              DropdownButtonFormField<String>(
                initialValue: accounts.any((a) => a.id == _accountId)
                    ? _accountId
                    : null,
                decoration: const InputDecoration(labelText: 'From account'),
                items: [
                  for (final a in accounts)
                    DropdownMenuItem(value: a.id, child: Text(a.name)),
                ],
                onChanged: (v) => setState(() => _accountId = v ?? _accountId),
              ),
            AppSizes.h12,
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Next payment'),
              subtitle: Text(DateFormat('d MMM yyyy').format(_next)),
              trailing: const Icon(Icons.edit_calendar_rounded),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _next.isBefore(today) ? today : _next,
                  firstDate: DateTime(today.year, today.month, today.day),
                  lastDate: DateTime(today.year + 5),
                );
                if (picked != null) setState(() => _next = picked);
              },
            ),
            AppSizes.h16,
            FilledButton(
              onPressed: _busy ? null : _save,
              child: const Text('Save changes'),
            ),
            AppSizes.h8,
            OutlinedButton.icon(
              onPressed: _busy ? null : _stop,
              icon: Icon(Icons.stop_circle_outlined, color: colors.error),
              label: Text(
                'Stop repeating',
                style: TextStyle(color: colors.error),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
