import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../accounts/data/accounts_repository.dart';
import '../data/debt_repository.dart';
import '../domain/amortization_engine.dart';
import '../domain/loan_progress.dart';
import '../../pro/presentation/pro_screen.dart';

/// Add/edit form for a single loan. Pass [existing] to edit it in place;
/// omit it to add a new one. New loans are subject to the free-tier cap
/// ([kFreeLoanLimit]); editing an existing one never is. Pass
/// [presetCardAccount] (from a credit card's Account Detail screen) to open
/// pre-configured as a Card EMI against that specific card.
class LoanFormSheet extends ConsumerStatefulWidget {
  final LoanModel? existing;
  final AccountModel? presetCardAccount;
  const LoanFormSheet({super.key, this.existing, this.presetCardAccount});

  @override
  ConsumerState<LoanFormSheet> createState() => _LoanFormSheetState();
}

class _LoanFormSheetState extends ConsumerState<LoanFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _lenderController;
  late final TextEditingController _principalController;
  late final TextEditingController _rateController;
  late final TextEditingController _tenureController;
  late final TextEditingController _emiController;

  /// EMIs already paid. Kept in step with the start date: editing one
  /// moves the other, so the user can enter whichever they know.
  late final TextEditingController _paidController;

  AccountModel? _selectedAccount;
  late DateTime _startDate;
  bool _emiManuallyEdited = false;
  bool _saving = false;
  late bool _isCardEmi;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _lenderController = TextEditingController(text: existing?.lenderName ?? '');
    _principalController = TextEditingController(
      text: existing != null ? existing.loanAmount.toString() : '',
    );
    _rateController = TextEditingController(
      text: existing != null ? existing.interestRate.toString() : '',
    );
    _tenureController = TextEditingController(
      text: existing != null ? existing.tenureMonths.toString() : '',
    );
    _emiController = TextEditingController(
      text: existing != null ? existing.emiAmount.toString() : '',
    );
    _emiManuallyEdited = existing != null;
    _startDate = existing != null
        ? (DateTime.tryParse(existing.startDate) ?? DateTime.now())
        : DateTime.now();
    _paidController = TextEditingController(
      text: _paidSoFar(_startDate).toString(),
    );
    _isCardEmi = existing?.isCardEmi ?? (widget.presetCardAccount != null);
    if (widget.presetCardAccount != null) {
      _selectedAccount = widget.presetCardAccount;
    }

    for (final c in [
      _principalController,
      _rateController,
      _tenureController,
    ]) {
      c.addListener(_recalculateEmi);
    }
    // Redraw the progress summary as any loan figure changes.
    for (final c in [
      _principalController,
      _rateController,
      _tenureController,
      _emiController,
    ]) {
      c.addListener(_refresh);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  int? get _tenure => int.tryParse(_tenureController.text);

  /// EMIs due by today for a loan started on [start] (capped at the
  /// tenure when it's known).
  int _paidSoFar(DateTime start) {
    final today = DateTime.now();
    final cap = _tenure ?? 1200;
    var paid = 0;
    while (paid < cap && !emiDueDate(start, paid + 1).isAfter(today)) {
      paid++;
    }
    return paid;
  }

  void _onPaidChanged(String value) {
    final paid = int.tryParse(value);
    if (paid == null || paid < 0) return;
    final tenure = _tenure;
    if (tenure != null && paid > tenure) return;
    setState(() {
      _startDate = startDateForPaid(
        paid: paid,
        day: _startDate.day,
        today: DateTime.now(),
      );
    });
  }

  @override
  void dispose() {
    _lenderController.dispose();
    _principalController.dispose();
    _rateController.dispose();
    _tenureController.dispose();
    _emiController.dispose();
    _paidController.dispose();
    super.dispose();
  }

  void _recalculateEmi() {
    if (_emiManuallyEdited) return;
    final principal = double.tryParse(_principalController.text);
    final rate = double.tryParse(_rateController.text);
    final tenure = int.tryParse(_tenureController.text);
    if (principal == null || rate == null || tenure == null || tenure <= 0) {
      return;
    }
    final emi = AmortizationEngine.calculateEmi(
      principal: principal,
      annualRate: rate,
      tenureMonths: tenure,
    );
    _emiController.text = emi.toStringAsFixed(2);
  }

  Future<void> _pickStartDate() async {
    final colors = context.colors;
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2040),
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
    if (picked != null) {
      setState(() {
        _startDate = picked;
        _paidController.text = _paidSoFar(picked).toString();
      });
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _selectedAccount == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please fill all fields and select a debit account'),
        ),
      );
      return;
    }

    final repo = ref.read(debtRepositoryProvider);
    if (!_isEditing) {
      final allowed = await repo.canAddLoan();
      if (!allowed) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            proSnackBar(
              context,
              'Free tier allows up to $kFreeLoanLimit loans. Upgrade to Pro for unlimited.',
            ),
          );
        }
        return;
      }
    }

    setState(() => _saving = true);

    final loan = LoanModel(
      id: widget.existing?.id ?? const Uuid().v4(),
      lenderName: _lenderController.text.trim(),
      loanAmount: double.parse(_principalController.text),
      interestRate: double.parse(_rateController.text),
      tenureMonths: int.parse(_tenureController.text),
      startDate: DateFormat('yyyy-MM-dd').format(_startDate),
      emiAmount: double.parse(_emiController.text),
      debitAccountId: _selectedAccount!.id,
      isCardEmi: _isCardEmi,
    );

    await ref.read(loanListProvider.notifier).add(loan);
    if (mounted) Navigator.pop(context);
  }

  /// Paid / left / balance for the figures entered so far, or nothing
  /// until they're all valid.
  Widget _progressSummary(AppColorExtension colors) {
    final principal = double.tryParse(_principalController.text);
    final rate = double.tryParse(_rateController.text);
    final tenure = _tenure;
    final emi = double.tryParse(_emiController.text);
    if (principal == null ||
        rate == null ||
        tenure == null ||
        tenure <= 0 ||
        emi == null ||
        emi <= 0) {
      return const SizedBox.shrink();
    }

    final p = loanProgress(
      principal: principal,
      annualRate: rate,
      tenureMonths: tenure,
      emiAmount: emi,
      start: _startDate,
      asOf: DateTime.now(),
    );
    final money = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    );
    final date = DateFormat('dd MMM yyyy');

    final lines = <String>[];
    final String headline;
    if (p.paid == 0) {
      headline = 'No EMIs paid yet';
      lines.add(
        'First EMI ${date.format(p.nextDue!)} · last ${date.format(p.lastDue)}',
      );
    } else if (p.isClosed) {
      headline = 'All ${p.tenure} EMIs paid';
      lines.add('Nothing left to pay on this loan.');
    } else {
      headline = '${p.paid} of ${p.tenure} EMIs paid · ${p.remaining} left';
      lines.add(
        'Paid so far: ${money.format(p.principalPaid)} principal + '
        '${money.format(p.interestPaid)} interest',
      );
      lines.add(
        'Next EMI ${date.format(p.nextDue!)} · last ${date.format(p.lastDue)}',
      );
      if (!_isEditing) {
        lines.add(
          'EMIs already paid aren\'t added as expenses; FinFlow records '
          'them from the next one.',
        );
      }
    }

    return Container(
      padding: const EdgeInsets.all(AppSizes.md),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        border: Border.all(color: colors.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            headline,
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (!p.isClosed) ...[
            AppSizes.h8,
            Text(
              'Balance: ${money.format(p.outstanding)}',
              style: TextStyle(
                color: colors.primary,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              'Principal still owed after ${p.paid} EMI${p.paid == 1 ? '' : 's'}; '
              '${money.format(emi * p.remaining)} in EMIs left to pay',
              style: TextStyle(color: colors.textSecondary, fontSize: 11),
            ),
          ],
          for (final line in lines) ...[
            AppSizes.h4,
            Text(
              line,
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  InputDecoration _decoration(String label) {
    final colors = context.colors;
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: colors.textSecondary),
      fillColor: colors.cardBg,
      filled: true,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        borderSide: BorderSide.none,
      ),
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
                    _isEditing ? 'Edit Loan' : 'Add Loan',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  AppSizes.h16,

                  TextFormField(
                    controller: _lenderController,
                    style: const TextStyle(color: Colors.white),
                    decoration: _decoration('Lender Name'),
                    validator: (val) => val == null || val.trim().isEmpty
                        ? 'Enter a lender name'
                        : null,
                  ),
                  AppSizes.h16,

                  TextFormField(
                    controller: _principalController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: const TextStyle(color: Colors.white),
                    decoration: _decoration('Loan Amount (Principal)'),
                    validator: (val) {
                      if (val == null || val.isEmpty) return 'Enter an amount';
                      if (double.tryParse(val) == null) {
                        return 'Enter a valid number';
                      }
                      return null;
                    },
                  ),
                  AppSizes.h16,

                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _rateController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          style: const TextStyle(color: Colors.white),
                          decoration: _decoration('Interest Rate (% p.a.)'),
                          validator: (val) {
                            if (val == null || val.isEmpty) {
                              return 'Enter a rate';
                            }
                            if (double.tryParse(val) == null) {
                              return 'Invalid';
                            }
                            return null;
                          },
                        ),
                      ),
                      AppSizes.w12,
                      Expanded(
                        child: TextFormField(
                          controller: _tenureController,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(color: Colors.white),
                          decoration: _decoration('Tenure (months)'),
                          validator: (val) {
                            if (val == null || val.isEmpty) {
                              return 'Enter tenure';
                            }
                            if (int.tryParse(val) == null) return 'Invalid';
                            return null;
                          },
                        ),
                      ),
                    ],
                  ),
                  AppSizes.h16,

                  TextFormField(
                    controller: _emiController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: const TextStyle(color: Colors.white),
                    decoration: _decoration('Monthly EMI').copyWith(
                      helperText:
                          'Auto-calculated from amount/rate/tenure; edit to override',
                      helperStyle: TextStyle(
                        color: colors.textMuted,
                        fontSize: 11,
                      ),
                    ),
                    onChanged: (_) => _emiManuallyEdited = true,
                    validator: (val) {
                      if (val == null || val.isEmpty) return 'Enter an EMI';
                      if (double.tryParse(val) == null) {
                        return 'Enter a valid number';
                      }
                      return null;
                    },
                  ),
                  AppSizes.h16,

                  InkWell(
                    borderRadius: BorderRadius.circular(AppSizes.radiusMd),
                    onTap: _pickStartDate,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSizes.md,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: colors.cardBg,
                        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.event_rounded,
                            color: colors.textSecondary,
                            size: 20,
                          ),
                          AppSizes.w12,
                          Text(
                            'Start Date: ${DateFormat('dd MMM yyyy').format(_startDate)}',
                            style: const TextStyle(color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                  ),
                  AppSizes.h16,

                  TextFormField(
                    controller: _paidController,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: Colors.white),
                    decoration: _decoration('EMIs already paid').copyWith(
                      helperText:
                          'Worked out from the start date; or enter it and '
                          'the start date follows',
                      helperStyle: TextStyle(
                        color: colors.textMuted,
                        fontSize: 11,
                      ),
                    ),
                    onChanged: _onPaidChanged,
                    validator: (val) {
                      final paid = int.tryParse(val ?? '');
                      if (paid == null || paid < 0) {
                        return 'Enter how many EMIs are paid (0 if none)';
                      }
                      final tenure = _tenure;
                      if (tenure != null && paid > tenure) {
                        return 'Can\'t be more than the tenure ($tenure)';
                      }
                      return null;
                    },
                  ),
                  AppSizes.h12,
                  _progressSummary(colors),
                  AppSizes.h16,

                  accountsAsync.when(
                    data: (accounts) {
                      if (accounts.isEmpty) {
                        return Text(
                          'Add an account first to link this loan.',
                          style: TextStyle(color: colors.error),
                        );
                      }

                      final eligible = _isCardEmi
                          ? accounts
                                .where((a) => a.type == 'credit_card')
                                .toList()
                          : accounts;

                      if (_selectedAccount == null ||
                          !eligible.any((a) => a.id == _selectedAccount!.id)) {
                        _selectedAccount = _isEditing && !_isCardEmi
                            ? accounts.firstWhere(
                                (a) => a.id == widget.existing!.debitAccountId,
                                orElse: () =>
                                    eligible.firstOrNull ?? accounts.first,
                              )
                            : eligible.firstOrNull;
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Material(
                            color: colors.cardBg,
                            borderRadius: BorderRadius.circular(
                              AppSizes.radiusMd,
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: SwitchListTile(
                              value: _isCardEmi,
                              onChanged: (val) {
                                setState(() {
                                  _isCardEmi = val;
                                  final newEligible = val
                                      ? accounts
                                            .where(
                                              (a) => a.type == 'credit_card',
                                            )
                                            .toList()
                                      : accounts;
                                  if (_selectedAccount == null ||
                                      !newEligible.any(
                                        (a) => a.id == _selectedAccount!.id,
                                      )) {
                                    _selectedAccount = newEligible.firstOrNull;
                                  }
                                });
                              },
                              activeThumbColor: colors.primary,
                              title: Text(
                                'This is a Credit Card EMI',
                                style: TextStyle(color: colors.textPrimary),
                              ),
                              subtitle: Text(
                                'Bills as an installment on a credit card, '
                                'not debited from a bank account',
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ),
                          AppSizes.h16,
                          if (_isCardEmi && eligible.isEmpty)
                            Text(
                              'Add a credit card account first to track a card EMI.',
                              style: TextStyle(color: colors.error),
                            )
                          else
                            DropdownButtonFormField<AccountModel>(
                              initialValue: _selectedAccount,
                              dropdownColor: colors.surface,
                              style: const TextStyle(color: Colors.white),
                              decoration: _decoration(
                                _isCardEmi ? 'Credit Card' : 'Debit Account',
                              ),
                              items: eligible.map((acc) {
                                return DropdownMenuItem<AccountModel>(
                                  value: acc,
                                  child: Text(acc.name),
                                );
                              }).toList(),
                              onChanged: (val) {
                                setState(() => _selectedAccount = val);
                              },
                            ),
                        ],
                      );
                    },
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (e, _) => Text('Error: $e'),
                  ),
                  AppSizes.h24,

                  ElevatedButton(
                    onPressed: _saving ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.primary,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
                      ),
                    ),
                    child: Text(
                      _isEditing ? 'Save Changes' : 'Add Loan',
                      style: const TextStyle(
                        color: Colors.white,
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
