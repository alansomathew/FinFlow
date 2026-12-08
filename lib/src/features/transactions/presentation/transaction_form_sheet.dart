import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../../utils/month_key.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../accounts/presentation/account_form_sheet.dart';
import '../../budget/data/budget_repository.dart';
import '../../budget/presentation/new_category_sheet.dart';
import '../data/recurring_repository.dart';
import '../data/transaction_repository.dart';
import '../domain/transaction.dart';

/// Add/edit form for a single transaction. Pass [existing] to edit it in
/// place; omit it to add a new one. The recurring toggle is only offered
/// when adding, since retrofitting recurrence onto an already-materialized
/// transaction would need to locate/update its originating rule, which
/// isn't tracked back from the transaction row.
class TransactionFormSheet extends ConsumerStatefulWidget {
  final TransactionModel? existing;
  const TransactionFormSheet({super.key, this.existing});

  @override
  ConsumerState<TransactionFormSheet> createState() =>
      _TransactionFormSheetState();
}

const _frequencies = ['daily', 'weekly', 'monthly'];

enum _TxType { expense, income, transfer }

class _TransactionFormSheetState extends ConsumerState<TransactionFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  late final TextEditingController _payeeController;
  late final TextEditingController _noteController;

  late TransactionCategory _selectedCategory;
  AccountModel? _selectedAccount;
  late DateTime _selectedDate;
  bool _isRecurring = false;
  String _frequency = 'monthly';

  /// Expense, income or transfer. A transfer moves money from
  /// [_selectedAccount] to [_toAccount]: no category, and it counts as
  /// neither income nor spending.
  late _TxType _type;
  bool get _isTransfer => _type == _TxType.transfer;
  AccountModel? _toAccount;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _amountController = TextEditingController(
      text: existing != null ? existing.amount.toString() : '',
    );
    _payeeController = TextEditingController(text: existing?.payee ?? '');
    _noteController = TextEditingController(text: existing?.note ?? '');
    _selectedCategory = existing != null
        ? TransactionCategory.getByName(existing.category)
        : TransactionCategory.presets.first;
    _selectedDate = existing?.date ?? DateTime.now();
    _type = existing == null
        ? _TxType.expense
        : existing.isTransfer
        ? _TxType.transfer
        : existing.bucket == BudgetBucket.income
        ? _TxType.income
        : _TxType.expense;
    if (!_fitsType(_selectedCategory)) {
      _selectedCategory = _categoriesFor(_type).first;
    }
  }

  /// The preset categories offered for [type]: Salary, Freelance... for
  /// income; Needs, Wants and Savings ones for an expense.
  List<TransactionCategory> _categoriesFor(_TxType type) => [
    for (final c in TransactionCategory.all)
      if (c.bucket != BudgetBucket.transfer &&
          (c.bucket == BudgetBucket.income) == (type == _TxType.income))
        c,
  ];

  Future<void> _newCategory() async {
    final created = await showNewCategorySheet(
      context,
      income: _type == _TxType.income,
    );
    if (created != null && mounted) {
      setState(() => _selectedCategory = created);
    }
  }

  bool _fitsType(TransactionCategory c) =>
      (c.bucket == BudgetBucket.income) == (_type == _TxType.income);

  void _setType(_TxType type) {
    setState(() {
      _type = type;
      if (type != _TxType.transfer && !_fitsType(_selectedCategory)) {
        _selectedCategory = _categoriesFor(type).first;
      }
    });
  }

  @override
  void dispose() {
    _amountController.dispose();
    _payeeController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _selectDate(BuildContext context) async {
    final colors = context.colors;
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.dark(
              primary: colors.primary,
              onPrimary: Colors.white,
              surface: colors.surface,
              onSurface: colors.textPrimary,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
      });
    }
  }

  DateTime _firstOccurrenceAfter(DateTime date, String frequency) {
    switch (frequency) {
      case 'daily':
        return date.add(const Duration(days: 1));
      case 'weekly':
        return date.add(const Duration(days: 7));
      case 'monthly':
      default:
        return DateTime(date.year, date.month + 1, date.day);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _selectedAccount == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Fill in the amount and choose the account the money '
            'came from or went into',
          ),
        ),
      );
      return;
    }

    final amount = double.parse(_amountController.text);

    final toAccount = _toAccount;
    if (_isTransfer && (toAccount == null || toAccount == _selectedAccount)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pick two different accounts')),
      );
      return;
    }
    final category = !_isTransfer
        ? _selectedCategory
        : toAccount!.type == 'credit_card'
        ? TransactionCategory.cardPayment
        : TransactionCategory.transfer;
    final enteredPayee = _payeeController.text.trim();
    final payee = enteredPayee.isNotEmpty || !_isTransfer
        ? enteredPayee
        : 'Transfer to ${toAccount!.name}';
    final toAccountId = _isTransfer ? toAccount!.id : null;

    if (_isEditing) {
      final updated = TransactionModel(
        id: widget.existing!.id,
        amount: amount,
        category: category.name,
        bucket: category.bucket,
        accountId: _selectedAccount!.id,
        toAccountId: toAccountId,
        date: _selectedDate,
        payee: payee,
        note: _noteController.text.trim(),
        isRecurring: widget.existing!.isRecurring,
        refId: widget.existing!.refId,
      );
      await ref
          .read(transactionListProvider.notifier)
          .update(widget.existing!, updated);
      await ref.read(accountListProvider.notifier).refresh();
    } else {
      final tx = TransactionModel(
        id: const Uuid().v4(),
        amount: amount,
        category: category.name,
        bucket: category.bucket,
        accountId: _selectedAccount!.id,
        toAccountId: toAccountId,
        date: _selectedDate,
        payee: payee,
        note: _noteController.text.trim(),
        isRecurring: _isRecurring,
      );
      await ref.read(transactionListProvider.notifier).add(tx);
      await ref.read(accountListProvider.notifier).refresh();

      if (_isRecurring && !_isTransfer) {
        final recurringRepo = ref.read(recurringRepositoryProvider);
        if (await recurringRepo.canAddRule()) {
          await recurringRepo.addRule(
            amount: amount,
            category: _selectedCategory.name,
            bucket: _selectedCategory.bucket,
            accountId: _selectedAccount!.id,
            payee: _payeeController.text.trim(),
            note: _noteController.text.trim(),
            frequency: _frequency,
            nextDueDate: _firstOccurrenceAfter(_selectedDate, _frequency),
          );
        } else if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Free tier allows up to $kFreeRecurringLimit recurring transactions. This one was added once, but not scheduled to repeat.',
              ),
            ),
          );
        }
      }
    }

    if (!mounted) return;
    final warning = _budgetWarning(category, amount);
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    if (warning != null) messenger.showSnackBar(warning);
  }

  /// After a spending save: the category's budget this month, if it has
  /// one and is now over it (or close). Budgets reload before add() and
  /// update() return, so the figures already include this transaction.
  SnackBar? _budgetWarning(TransactionCategory category, double amount) {
    if (_type != _TxType.expense) return null;
    if (budgetMonthOf(_selectedDate) != budgetMonthOf(DateTime.now())) {
      return null;
    }
    final budgets = ref.read(budgetListProvider).valueOrNull ?? [];
    final budget = budgets
        .where((b) => b.category == category.name)
        .firstOrNull;
    if (budget == null || budget.limitAmount <= 0) return null;
    final left = budget.limitAmount - budget.spentAmount;
    final money = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    );
    final colors = context.colors;
    if (left < 0) {
      return SnackBar(
        backgroundColor: colors.error,
        duration: const Duration(seconds: 6),
        content: Text(
          '⚠ ${category.name} is over budget: ${money.format(left)} left '
          'of ${money.format(budget.limitAmount)} this month',
          style: const TextStyle(color: Colors.white),
        ),
      );
    }
    if (left <= budget.limitAmount * 0.1) {
      return SnackBar(
        backgroundColor: colors.warning,
        content: Text(
          '${category.name}: only ${money.format(left)} left of '
          '${money.format(budget.limitAmount)} this month',
          style: const TextStyle(color: Colors.black),
        ),
      );
    }
    return null;
  }

  Future<void> _addAccount() async {
    final before = (ref.read(accountListProvider).valueOrNull ?? [])
        .map((a) => a.id)
        .toSet();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const AccountFormSheet(),
    );
    if (!mounted) return;
    // Pick the account just created.
    final added = (ref.read(accountListProvider).valueOrNull ?? [])
        .where((a) => !before.contains(a.id))
        .firstOrNull;
    if (added != null) setState(() => _selectedAccount = added);
  }

  /// "Paid from" / "Received into": every account as a chip with its
  /// balance, and a chip to add one. Nothing is pre-picked for a new entry.
  Widget _accountChips(List<AccountModel> accounts, AppColorExtension colors) {
    final money = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    );
    IconData icon(String type) => switch (type) {
      'cash' => Icons.payments_outlined,
      'wallet' => Icons.account_balance_wallet_outlined,
      'credit_card' => Icons.credit_card,
      _ => Icons.account_balance_outlined,
    };
    final title = switch (_type) {
      _TxType.income => 'Received into',
      _TxType.transfer => 'From account',
      _TxType.expense => 'Paid from',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: _selectedAccount == null
                ? colors.warning
                : colors.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        AppSizes.h8,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final a in accounts)
              ChoiceChip(
                avatar: Icon(icon(a.type), size: 16),
                label: Text('${a.name} · ${money.format(a.balance)}'),
                selected: _selectedAccount?.id == a.id,
                onSelected: (_) => setState(() => _selectedAccount = a),
              ),
            ActionChip(
              avatar: Icon(Icons.add, size: 16, color: colors.primary),
              label: Text(
                accounts.isEmpty ? 'Add your first account' : 'Add account',
                style: TextStyle(color: colors.primary),
              ),
              onPressed: _addAccount,
            ),
          ],
        ),
        if (_isTransfer && accounts.length < 2)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'A transfer needs two accounts.',
              style: TextStyle(color: colors.textMuted, fontSize: 11),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final accountsAsync = ref.watch(accountListProvider);
    final colors = context.colors;

    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSizes.radiusLg),
        ),
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(AppSizes.md),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Handle Indicator
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  AppSizes.h12,
                  Text(
                    _isEditing ? 'Edit Transaction' : 'Add Transaction',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  AppSizes.h16,

                  // An edit can switch between expense and income, but a
                  // transfer stays a transfer (and the other way round).
                  SegmentedButton<_TxType>(
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(
                      selectedBackgroundColor: (switch (_type) {
                        _TxType.expense => colors.error,
                        _TxType.income => colors.success,
                        _TxType.transfer => colors.primary,
                      }).withValues(alpha: 0.2),
                    ),
                    segments: [
                      ButtonSegment(
                        value: _TxType.expense,
                        label: const Text('Expense'),
                        icon: const Icon(Icons.arrow_upward_rounded),
                        enabled: !(_isEditing && _isTransfer),
                      ),
                      ButtonSegment(
                        value: _TxType.income,
                        label: const Text('Income'),
                        icon: const Icon(Icons.arrow_downward_rounded),
                        enabled: !(_isEditing && _isTransfer),
                      ),
                      ButtonSegment(
                        value: _TxType.transfer,
                        label: const Text('Transfer'),
                        icon: const Icon(Icons.swap_horiz_rounded),
                        enabled: !_isEditing || _isTransfer,
                      ),
                    ],
                    selected: {_type},
                    onSelectionChanged: (selection) =>
                        _setType(selection.first),
                  ),
                  AppSizes.h16,

                  // Amount Field
                  TextFormField(
                    controller: _amountController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                    decoration: InputDecoration(
                      hintText: '₹ 0.00',
                      hintStyle: TextStyle(
                        color: colors.textMuted,
                        fontSize: 24,
                      ),
                      fillColor: colors.cardBg,
                      filled: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
                        borderSide: BorderSide.none,
                      ),
                      prefixIcon: Icon(
                        Icons.currency_rupee_rounded,
                        color: colors.primaryLight,
                        size: 24,
                      ),
                    ),
                    validator: (val) {
                      if (val == null || val.isEmpty) return 'Enter amount';
                      if (double.tryParse(val) == null) {
                        return 'Enter a valid number';
                      }
                      if (double.parse(val) <= 0) {
                        return 'Amount must be greater than zero';
                      }
                      return null;
                    },
                  ),
                  AppSizes.h16,

                  // Payee Field
                  TextFormField(
                    controller: _payeeController,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: switch (_type) {
                        _TxType.transfer => 'Description (optional)',
                        _TxType.income => 'Received from',
                        _TxType.expense => 'Payee / Merchant',
                      },
                      labelStyle: TextStyle(color: colors.textSecondary),
                      fillColor: colors.cardBg,
                      filled: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
                        borderSide: BorderSide.none,
                      ),
                      prefixIcon: Icon(
                        Icons.storefront_rounded,
                        color: colors.textSecondary,
                      ),
                    ),
                    validator: (val) =>
                        !_isTransfer && (val == null || val.isEmpty)
                        ? 'Enter payee'
                        : null,
                  ),
                  AppSizes.h12,

                  // Account Dropdown selection
                  accountsAsync.when(
                    data: (accounts) {
                      // An edit keeps its account; a new entry makes the
                      // user choose, so money in hand stays right.
                      if (_isEditing && accounts.isNotEmpty) {
                        _selectedAccount ??= accounts.firstWhere(
                          (a) => a.id == widget.existing!.accountId,
                          orElse: () => accounts.first,
                        );
                      }
                      if (!_isTransfer || accounts.length < 2) {
                        return _accountChips(accounts, colors);
                      }
                      if (!_isEditing) _selectedAccount ??= accounts.first;
                      _toAccount ??= accounts.firstWhere(
                        (a) => _isEditing
                            ? a.id == widget.existing!.toAccountId
                            : a != _selectedAccount,
                        orElse: () => accounts.last,
                      );

                      final fromPicker = Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: colors.cardBg,
                          borderRadius: BorderRadius.circular(
                            AppSizes.radiusMd,
                          ),
                        ),
                        child: DropdownButtonFormField<AccountModel>(
                          initialValue: _selectedAccount,
                          dropdownColor: colors.surface,
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            labelText: _isTransfer
                                ? 'From account'
                                : 'Debit/Credit Account',
                            labelStyle: TextStyle(color: colors.textSecondary),
                          ),
                          style: const TextStyle(color: Colors.white),
                          items: accounts.map((acc) {
                            return DropdownMenuItem<AccountModel>(
                              value: acc,
                              child: Text(
                                '${acc.name} (Bal: ₹${acc.balance.toStringAsFixed(0)})',
                              ),
                            );
                          }).toList(),
                          onChanged: (val) {
                            setState(() {
                              _selectedAccount = val;
                            });
                          },
                        ),
                      );
                      if (!_isTransfer) return fromPicker;

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          fromPicker,
                          AppSizes.h12,
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: colors.cardBg,
                              borderRadius: BorderRadius.circular(
                                AppSizes.radiusMd,
                              ),
                            ),
                            child: DropdownButtonFormField<AccountModel>(
                              initialValue: _toAccount,
                              dropdownColor: colors.surface,
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                labelText: 'To account',
                                labelStyle: TextStyle(
                                  color: colors.textSecondary,
                                ),
                              ),
                              style: const TextStyle(color: Colors.white),
                              items: accounts.map((acc) {
                                return DropdownMenuItem<AccountModel>(
                                  value: acc,
                                  child: Text(acc.name),
                                );
                              }).toList(),
                              onChanged: (val) {
                                setState(() => _toAccount = val);
                              },
                            ),
                          ),
                        ],
                      );
                    },
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (e, _) => Text('Error loading accounts: $e'),
                  ),
                  AppSizes.h12,

                  // Category Selector Dropdown (not for transfers)
                  if (!_isTransfer)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: colors.cardBg,
                        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
                      ),
                      child: DropdownButtonFormField<TransactionCategory>(
                        // Rebuilt when the type changes, so the list and
                        // the selection follow it.
                        key: ValueKey('$_type/${_selectedCategory.name}'),
                        // _selectedCategory can be a non-preset category for
                        // a transaction whose stored category name doesn't
                        // match any preset (e.g. an older SMS-imported
                        // transaction from before category confirmation was
                        // added) -- TransactionCategory.getByName() always
                        // succeeds via a fallback, so the dropdown's value
                        // must include that fallback instance too, or this
                        // throws "There should be exactly one item with
                        // [DropdownButton]'s value" since it wouldn't appear
                        // in a preset-only items list at all.
                        initialValue: _selectedCategory,
                        dropdownColor: colors.surface,
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          labelText: _type == _TxType.income
                              ? 'Income source'
                              : 'Category & Bucket',
                          labelStyle: TextStyle(color: colors.textSecondary),
                        ),
                        style: const TextStyle(color: Colors.white),
                        items:
                            [
                              ..._categoriesFor(_type),
                              if (!_categoriesFor(
                                _type,
                              ).any((c) => c.name == _selectedCategory.name))
                                _selectedCategory,
                            ].map((cat) {
                              return DropdownMenuItem<TransactionCategory>(
                                value: cat,
                                child: Text(
                                  _type == _TxType.income
                                      ? '${cat.icon} ${cat.name}'
                                      : '${cat.icon} ${cat.name} '
                                            '(${cat.bucket.displayName})',
                                ),
                              );
                            }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _selectedCategory = val;
                            });
                          }
                        },
                      ),
                    ),
                  if (!_isTransfer)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: _newCategory,
                        icon: Icon(Icons.add, size: 16, color: colors.primary),
                        label: Text(
                          _type == _TxType.income
                              ? 'New income source'
                              : 'New category',
                          style: TextStyle(color: colors.primary, fontSize: 12),
                        ),
                      ),
                    ),
                  AppSizes.h12,

                  // Date Picker
                  InkWell(
                    onTap: () => _selectDate(context),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 16,
                        horizontal: 12,
                      ),
                      decoration: BoxDecoration(
                        color: colors.cardBg,
                        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.calendar_month_rounded,
                            color: colors.textSecondary,
                            size: 20,
                          ),
                          AppSizes.w8,
                          Text(
                            DateFormat('dd MMM yyyy').format(_selectedDate),
                            style: const TextStyle(color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                  ),
                  AppSizes.h12,

                  // Description/Note Input
                  TextFormField(
                    controller: _noteController,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Add optional note...',
                      labelStyle: TextStyle(color: colors.textSecondary),
                      fillColor: colors.cardBg,
                      filled: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
                        borderSide: BorderSide.none,
                      ),
                      prefixIcon: Icon(
                        Icons.sticky_note_2_rounded,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),

                  if (!_isEditing && !_isTransfer) ...[
                    AppSizes.h12,
                    Material(
                      // Material, not Container/DecoratedBox: SwitchListTile
                      // paints its background/ink on the nearest Material
                      // ancestor, which an opaque DecoratedBox in between
                      // would hide.
                      color: colors.cardBg,
                      borderRadius: BorderRadius.circular(AppSizes.radiusMd),
                      clipBehavior: Clip.antiAlias,
                      child: SwitchListTile(
                        title: const Text(
                          'Repeat this transaction',
                          style: TextStyle(color: Colors.white),
                        ),
                        subtitle: Text(
                          'Free tier: up to $kFreeRecurringLimit active recurring transactions',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                        value: _isRecurring,
                        activeThumbColor: colors.primary,
                        onChanged: (val) => setState(() => _isRecurring = val),
                      ),
                    ),
                    if (_isRecurring) ...[
                      AppSizes.h8,
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: colors.cardBg,
                          borderRadius: BorderRadius.circular(
                            AppSizes.radiusMd,
                          ),
                        ),
                        child: DropdownButtonFormField<String>(
                          initialValue: _frequency,
                          dropdownColor: colors.surface,
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            labelText: 'Frequency',
                            labelStyle: TextStyle(color: colors.textSecondary),
                          ),
                          style: const TextStyle(color: Colors.white),
                          items: _frequencies
                              .map(
                                (f) => DropdownMenuItem(
                                  value: f,
                                  child: Text(
                                    f[0].toUpperCase() + f.substring(1),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (val) {
                            if (val != null) setState(() => _frequency = val);
                          },
                        ),
                      ),
                    ],
                  ],
                  AppSizes.h24,

                  // Submit Button
                  ElevatedButton(
                    onPressed: _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.primary,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
                      ),
                    ),
                    child: Text(
                      _isEditing ? 'Save Changes' : 'Save Transaction',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
