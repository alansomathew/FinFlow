import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../data/investments_repository.dart';

final _money = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

/// Closes an investment (FD broken early, RD matured, fund redeemed,
/// shares sold, chit settled...) and records the money received into an
/// account. The payout is saved as income ("Investments Return"), so the
/// account balance goes up at once; the investment leaves the portfolio.
/// Instalments already paid into it stay in the ledger.
class CloseInvestmentSheet extends ConsumerStatefulWidget {
  const CloseInvestmentSheet({super.key, required this.investment});

  final InvestmentModel investment;

  @override
  ConsumerState<CloseInvestmentSheet> createState() =>
      _CloseInvestmentSheetState();
}

class _CloseInvestmentSheetState extends ConsumerState<CloseInvestmentSheet> {
  late final TextEditingController _amount;
  DateTime _date = DateTime.now();
  String? _accountId;
  bool _saving = false;

  InvestmentModel get inv => widget.investment;

  @override
  void initState() {
    super.initState();
    final value = inv.valueOn().current;
    _amount = TextEditingController(
      text: value > 0 ? value.round().toString() : '',
    );
    final from = inv.debitAccountId;
    _accountId = (from == null || from.isEmpty) ? null : from;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  double? get _parsed =>
      double.tryParse(_amount.text.replaceAll(',', '').trim());

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _close() async {
    final amount = _parsed;
    final account = _accountId;
    if (amount == null || amount <= 0 || account == null) return;
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(transactionListProvider.notifier)
          .add(
            TransactionModel(
              // One payout per investment: closing twice can't double it.
              id: 'inv_close_${inv.id}',
              amount: amount,
              category: 'Investments Return',
              bucket: BudgetBucket.income,
              accountId: account,
              date: _date,
              payee: inv.name,
              note: '${inv.kind.label} closed',
            ),
          );
      await ref.read(investmentListProvider.notifier).remove(inv.id);
      navigator.pop(true);
      messenger.showSnackBar(
        SnackBar(
          content: Text('${inv.name} closed · ${_money.format(amount)} added'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text('Could not close: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final v = inv.valueOn();
    final accounts = (ref.watch(accountListProvider).valueOrNull ?? [])
        .where((a) => a.type != 'credit_card')
        .toList();
    final validAccount = accounts.any((a) => a.id == _accountId);
    final amount = _parsed ?? 0;
    final gain = amount - v.invested;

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
              'Close ${inv.name}',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              '${inv.kind.label} · put in ${_money.format(v.invested)} · '
              'worth about ${_money.format(v.current)} today',
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
            AppSizes.h16,
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
              style: TextStyle(color: colors.textPrimary),
              decoration: InputDecoration(
                labelText: 'Amount received',
                prefixText: '₹ ',
                helperText: v.invested > 0 && amount > 0
                    ? (gain >= 0
                          ? 'Gain ${_money.format(gain)}'
                          : 'Loss ${_money.format(-gain)} (penalty or fall)')
                    : 'After any penalty or tax deducted',
              ),
            ),
            AppSizes.h12,
            DropdownButtonFormField<String>(
              initialValue: validAccount ? _accountId : null,
              isExpanded: true,
              dropdownColor: colors.surface,
              decoration: const InputDecoration(labelText: 'Received into'),
              hint: const Text('Choose an account'),
              items: [
                for (final a in accounts)
                  DropdownMenuItem(
                    value: a.id,
                    child: Text(
                      a.name,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colors.textPrimary),
                    ),
                  ),
              ],
              onChanged: (id) => setState(() => _accountId = id),
            ),
            AppSizes.h12,
            InkWell(
              onTap: _pickDate,
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Received on'),
                child: Text(
                  DateFormat('d MMM yyyy').format(_date),
                  style: TextStyle(color: colors.textPrimary),
                ),
              ),
            ),
            AppSizes.h8,
            Text(
              'It leaves your portfolio. Instalments already paid stay in '
              'your transactions.',
              style: TextStyle(color: colors.textMuted, fontSize: 11),
            ),
            AppSizes.h16,
            ElevatedButton.icon(
              onPressed: !_saving && validAccount && amount > 0 ? _close : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primary,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: const Icon(Icons.savings_outlined, color: Colors.white),
              label: const Text(
                'Close and add to account',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
