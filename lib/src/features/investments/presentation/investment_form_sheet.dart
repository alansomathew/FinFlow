import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../accounts/data/accounts_repository.dart';
import '../data/investments_repository.dart';
import '../domain/investment_kinds.dart';
import 'fund_search_sheet.dart';

final _money = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);
final _date = DateFormat('dd MMM yyyy');

/// Add/edit form for any investment: market holdings (price updated by
/// the user), deposits and small savings schemes (value worked out from
/// rate and tenure), and chit funds. The fields change with the kind, and
/// a summary shows what it's worth today and at maturity as you type.
class InvestmentFormSheet extends ConsumerStatefulWidget {
  final InvestmentModel? existing;
  const InvestmentFormSheet({super.key, this.existing});

  @override
  ConsumerState<InvestmentFormSheet> createState() =>
      _InvestmentFormSheetState();
}

class _InvestmentFormSheetState extends ConsumerState<InvestmentFormSheet> {
  final _formKey = GlobalKey<FormState>();

  late InvestmentKind _kind;
  late final TextEditingController _name;
  // Market.
  late final TextEditingController _units;
  late final TextEditingController _buyPrice;
  late final TextEditingController _currentPrice;
  // Deposits and chits.
  late final TextEditingController _principal;
  late final TextEditingController _monthly;
  late final TextEditingController _rate;
  late final TextEditingController _tenure;
  late final TextEditingController _chitValue;
  late final TextEditingController _prizedMonth;
  late final TextEditingController _prizeAmount;
  late final TextEditingController _dividends;
  late final TextEditingController _stepUp;

  late DateTime _start;
  String? _accountId;
  bool _prized = false;
  bool _saving = false;

  /// AMFI scheme code of the fund picked from the search; while set, the
  /// price follows the daily NAV.
  String? _schemeCode;
  String? _navNote;

  /// Mutual funds can be looked up in AMFI's daily list.
  bool get _canLink => _kind.id == 'mf' || _kind.id == 'sip';

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _kind = e?.kind ?? InvestmentKind.byId('po_rd');
    _schemeCode = e?.schemeCode;
    if (_schemeCode != null) _navNote = 'Price updates daily from AMFI';
    String num(double? v) =>
        v == null ? '' : (v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v');
    _name = TextEditingController(text: e?.name ?? '');
    _units = TextEditingController(text: e == null ? '' : '${e.unitsQuantity}');
    _buyPrice = TextEditingController(text: num(e?.purchasePrice));
    _currentPrice = TextEditingController(text: num(e?.currentPrice));
    _principal = TextEditingController(text: num(e?.principal));
    _monthly = TextEditingController(text: num(e?.monthlyAmount));
    _rate = TextEditingController(
      text: e?.ratePercent?.toString() ?? _kind.defaultRate?.toString() ?? '',
    );
    _tenure = TextEditingController(
      text:
          e?.tenureMonths?.toString() ??
          _kind.defaultTenureMonths?.toString() ??
          '',
    );
    _chitValue = TextEditingController(text: num(e?.chitValue));
    _prizedMonth = TextEditingController(
      text: e?.prizedMonth?.toString() ?? '',
    );
    _prizeAmount = TextEditingController(text: num(e?.prizeAmount));
    _dividends = TextEditingController(text: num(e?.dividends));
    _stepUp = TextEditingController(
      text: e?.stepUpPercent == null ? '' : '${e!.stepUpPercent}',
    );
    _prized = e?.prizedMonth != null;
    _start =
        DateTime.tryParse(e?.startDate ?? e?.datePurchased ?? '') ??
        DateTime.now();
    _accountId = e?.debitAccountId;

    for (final c in _controllers) {
      c.addListener(_refresh);
    }
  }

  List<TextEditingController> get _controllers => [
    _name,
    _units,
    _buyPrice,
    _currentPrice,
    _principal,
    _monthly,
    _rate,
    _tenure,
    _chitValue,
    _prizedMonth,
    _prizeAmount,
    _dividends,
    _stepUp,
  ];

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  double? _d(TextEditingController c) =>
      double.tryParse(c.text.replaceAll(',', '').trim());
  int? _i(TextEditingController c) => int.tryParse(c.text.trim());

  void _selectKind(InvestmentKind kind) {
    setState(() {
      _kind = kind;
      // Prefill the scheme's rate and term; the user can still change them.
      if (kind.defaultRate != null) _rate.text = '${kind.defaultRate}';
      if (kind.defaultTenureMonths != null) {
        _tenure.text = '${kind.defaultTenureMonths}';
      }
    });
  }

  Future<void> _pickStart() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: DateTime(1990),
      lastDate: DateTime.now().add(const Duration(days: 366)),
    );
    if (picked != null) setState(() => _start = picked);
  }

  bool get _usesPrincipal => switch (_kind.method) {
    ValueMethod.lumpSum || ValueMethod.payout || ValueMethod.doubling => true,
    _ => false,
  };

  bool get _usesRate => switch (_kind.method) {
    ValueMethod.market || ValueMethod.chit || ValueMethod.doubling => false,
    _ => true,
  };

  /// The model for what's entered so far (used for the summary and save).
  InvestmentModel _model() {
    final kind = _kind;
    final isMarket = kind.method == ValueMethod.market;
    final isChit = kind.method == ValueMethod.chit;
    final startText = DateFormat('yyyy-MM-dd').format(_start);
    return InvestmentModel(
      id: widget.existing?.id ?? const Uuid().v4(),
      type: kind.label,
      name: _name.text.trim(),
      unitsQuantity: isMarket ? (_d(_units) ?? 0) : 1,
      purchasePrice: isMarket ? (_d(_buyPrice) ?? 0) : (_d(_principal) ?? 0),
      currentPrice: isMarket ? (_d(_currentPrice) ?? 0) : 0,
      datePurchased: startText,
      kindId: kind.id,
      principal: _usesPrincipal ? _d(_principal) : null,
      monthlyAmount: kind.monthlyDeposit ? _d(_monthly) : null,
      ratePercent: _usesRate
          ? _d(_rate)
          : (kind.method == ValueMethod.doubling ? kind.defaultRate : null),
      startDate: startText,
      tenureMonths: isMarket ? null : _i(_tenure),
      debitAccountId: kind.monthlyDeposit ? _accountId : null,
      chitValue: isChit ? _d(_chitValue) : null,
      prizedMonth: isChit && _prized ? _i(_prizedMonth) : null,
      prizeAmount: isChit && _prized ? _d(_prizeAmount) : null,
      dividends: isChit ? _d(_dividends) : null,
      stepUpPercent: kind.id == 'sip' ? _d(_stepUp) : null,
      schemeCode: isMarket && _canLink ? _schemeCode : null,
    );
  }

  Future<void> _findFund() async {
    final fund = await showFundSearch(context);
    if (fund == null || !mounted) return;
    setState(() {
      _schemeCode = fund.schemeCode;
      _name.text = fund.fullName;
      _currentPrice.text = fund.nav.toStringAsFixed(4);
      _navNote =
          'NAV ₹${fund.nav.toStringAsFixed(2)} on '
          '${DateFormat('d MMM').format(fund.date)} · updates daily';
    });
  }

  /// "Find fund" before linking; the linked fund with a way to unlink
  /// (and price it by hand) after.
  Widget _fundLink(AppColorExtension colors) {
    if (_schemeCode == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSizes.md),
        child: OutlinedButton.icon(
          onPressed: _findFund,
          icon: const Icon(Icons.search),
          label: const Text('Find fund for daily NAV (AMFI)'),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSizes.md),
      child: Row(
        children: [
          Icon(Icons.sync, size: 16, color: colors.success),
          AppSizes.w8,
          Expanded(
            child: Text(
              _navNote ?? 'Price updates daily from AMFI',
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
          ),
          TextButton(
            onPressed: () => setState(() {
              _schemeCode = null;
              _navNote = null;
            }),
            child: const Text('Set price myself'),
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final model = _model();
    try {
      await ref.read(investmentListProvider.notifier).add(model);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not save investment: $e')));
      return;
    }
    if (mounted) Navigator.pop(context, model);
  }

  InputDecoration _decoration(String label, {String? helper}) {
    final colors = context.colors;
    return InputDecoration(
      labelText: label,
      helperText: helper,
      helperMaxLines: 3,
      labelStyle: TextStyle(color: colors.textSecondary),
      helperStyle: TextStyle(color: colors.textMuted, fontSize: 11),
      fillColor: colors.cardBg,
      filled: true,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        borderSide: BorderSide.none,
      ),
    );
  }

  Widget _numberField(
    TextEditingController c,
    String label, {
    String? helper,
    bool required = true,
    bool whole = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSizes.md),
      child: TextFormField(
        controller: c,
        keyboardType: TextInputType.numberWithOptions(decimal: !whole),
        style: TextStyle(color: context.colors.textPrimary),
        decoration: _decoration(label, helper: helper),
        validator: (v) {
          final text = (v ?? '').trim();
          if (text.isEmpty) return required ? 'Enter $label' : null;
          final num? value = whole ? int.tryParse(text) : double.tryParse(text);
          if (value == null || value < 0) return 'Enter a valid number';
          return null;
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final kind = _kind;
    final method = kind.method;

    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppSizes.radiusLg),
        ),
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSizes.lg),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _isEditing ? 'Edit investment' : 'Add investment',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                AppSizes.h16,
                _kindPicker(colors),
                if (kind.hint != null) ...[
                  AppSizes.h4,
                  Text(
                    kind.hint!,
                    style: TextStyle(color: colors.textMuted, fontSize: 11),
                  ),
                ],
                AppSizes.h16,
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSizes.md),
                  child: TextFormField(
                    controller: _name,
                    style: TextStyle(color: colors.textPrimary),
                    decoration: _decoration(
                      method == ValueMethod.chit
                          ? 'Chit name / foreman'
                          : 'Name (e.g. SBI FD, HDFC Flexi Cap)',
                    ),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? 'Enter a name' : null,
                  ),
                ),
                if (method == ValueMethod.market) ...[
                  if (_canLink) _fundLink(colors),
                  _numberField(_units, 'Units / quantity'),
                  _numberField(_buyPrice, 'Average buy price (per unit)'),
                  _numberField(
                    _currentPrice,
                    'Current price (per unit)',
                    helper: _schemeCode != null
                        ? 'Filled in from AMFI every day.'
                        : 'Update this when you check the price.',
                  ),
                ],
                if (_usesPrincipal)
                  _numberField(_principal, 'Amount deposited'),
                if (method == ValueMethod.chit)
                  _numberField(_chitValue, 'Chit value (total)'),
                if (kind.monthlyDeposit)
                  _numberField(
                    _monthly,
                    method == ValueMethod.chit
                        ? 'Monthly instalment'
                        : 'Monthly amount',
                    required: method != ValueMethod.market,
                  ),
                if (kind.id == 'sip')
                  _numberField(
                    _stepUp,
                    'Yearly step-up (%)',
                    required: false,
                    helper:
                        'Raises the SIP every 12 instalments, e.g. 10 makes '
                        '₹5,000 become ₹5,500 in the second year.',
                  ),
                if (_usesRate)
                  _numberField(
                    _rate,
                    'Interest rate (% a year)',
                    helper: kind.defaultRate != null
                        ? 'Prefilled with the current Post Office rate; use '
                              'the rate on your passbook if it differs.'
                        : null,
                  ),
                if (method != ValueMethod.market)
                  _numberField(
                    _tenure,
                    method == ValueMethod.chit
                        ? 'Number of months (members)'
                        : 'Tenure (months)',
                    whole: true,
                  ),
                _startTile(colors),
                if (kind.monthlyDeposit) _accountPicker(colors),
                if (method == ValueMethod.chit) ..._chitFields(colors),
                _summary(colors),
                AppSizes.h24,
                ElevatedButton(
                  onPressed: _saving ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(
                    _isEditing ? 'Save changes' : 'Add investment',
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _kindPicker(AppColorExtension colors) {
    final items = <DropdownMenuItem<String>>[];
    for (final group in InvestmentGroup.values) {
      items.add(
        DropdownMenuItem<String>(
          enabled: false,
          value: '__${group.name}',
          child: Text(
            group.label.toUpperCase(),
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      );
      for (final k in InvestmentKind.all.where((k) => k.group == group)) {
        items.add(DropdownMenuItem(value: k.id, child: Text(k.label)));
      }
    }
    return DropdownButtonFormField<String>(
      initialValue: _kind.id,
      isExpanded: true,
      dropdownColor: colors.surface,
      style: TextStyle(color: colors.textPrimary),
      decoration: _decoration('Type'),
      items: items,
      onChanged: (id) {
        if (id != null) _selectKind(InvestmentKind.byId(id));
      },
    );
  }

  Widget _startTile(AppColorExtension colors) {
    final label = switch (_kind.method) {
      ValueMethod.market => 'Bought on',
      ValueMethod.chit => 'Chit started',
      _ => _kind.monthlyDeposit ? 'First instalment' : 'Deposited on',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSizes.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        onTap: _pickStart,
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
              Icon(Icons.event_rounded, color: colors.textSecondary, size: 20),
              AppSizes.w12,
              Text(
                '$label: ${_date.format(_start)}',
                style: TextStyle(color: colors.textPrimary),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _accountPicker(AppColorExtension colors) {
    final accounts = ref.watch(accountListProvider).valueOrNull ?? const [];
    final ids = accounts.map((a) => a.id).toSet();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSizes.md),
      child: DropdownButtonFormField<String?>(
        initialValue: ids.contains(_accountId) ? _accountId : null,
        isExpanded: true,
        dropdownColor: colors.surface,
        style: TextStyle(color: colors.textPrimary),
        decoration: _decoration(
          'Paid from',
          helper:
              'Each month\'s payment is added as a Savings transaction from '
              'this account. Choose "Don\'t add" if it\'s already cut from '
              'your salary.',
        ),
        items: [
          const DropdownMenuItem<String?>(
            value: null,
            child: Text('Don\'t add'),
          ),
          for (final a in accounts)
            DropdownMenuItem<String?>(value: a.id, child: Text(a.name)),
        ],
        onChanged: (id) => setState(() => _accountId = id),
      ),
    );
  }

  List<Widget> _chitFields(AppColorExtension colors) {
    return [
      _numberField(
        _dividends,
        'Dividends received so far',
        helper:
            'The discount shared among members each month after the '
            'auction.',
        required: false,
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(
          'I have taken the prize',
          style: TextStyle(color: colors.textPrimary),
        ),
        value: _prized,
        activeThumbColor: colors.primary,
        onChanged: (v) => setState(() => _prized = v),
      ),
      if (_prized) ...[
        _numberField(
          _prizedMonth,
          'Month taken (1 = first month)',
          whole: true,
        ),
        _numberField(_prizeAmount, 'Amount received'),
      ],
    ];
  }

  Widget _summary(AppColorExtension colors) {
    final model = _model();
    final v = model.valueOn();
    final method = _kind.method;
    final lines = <String>[];

    if (method == ValueMethod.market) {
      if (v.invested <= 0) return const SizedBox.shrink();
      final gain = v.gain;
      lines.add('Invested ${_money.format(v.invested)}');
      lines.add(
        'Worth ${_money.format(v.current)} '
        '(${gain >= 0 ? '+' : '−'}${_money.format(gain.abs())})',
      );
    } else if (method == ValueMethod.chit) {
      if ((model.monthlyAmount ?? 0) <= 0 || (model.tenureMonths ?? 0) <= 0) {
        return const SizedBox.shrink();
      }
      lines.add(
        '${v.monthsDone} of ${model.tenureMonths} instalments paid · '
        '${v.monthsLeft} left',
      );
      lines.add('Paid so far: ${_money.format(v.invested)} (after dividends)');
      lines.add('Still to pay: ${_money.format(v.chitStillOwed ?? 0)}');
      final net = v.chitNet ?? 0;
      lines.add(
        _prized
            ? 'Over the whole chit this ${net >= 0 ? 'gains' : 'costs'} you '
                  'about ${_money.format(net.abs())} (prize vs everything '
                  'paid).'
            : 'Taking the full chit value at the end would '
                  '${net >= 0 ? 'gain' : 'cost'} you about '
                  '${_money.format(net.abs())} (before future dividends).',
      );
    } else {
      if (v.invested <= 0 && (model.monthlyAmount ?? 0) <= 0) {
        return const SizedBox.shrink();
      }
      lines.add('Invested so far: ${_money.format(v.invested)}');
      lines.add('Worth today: ${_money.format(v.current)}');
      final payout = v.payoutPerPeriod;
      if (payout != null) {
        final period = _kind.payoutsPerYear == 12 ? 'month' : 'quarter';
        lines.add('Pays ${_money.format(payout)} a $period');
      }
      final maturity = v.maturityDate;
      if (v.maturityValue != null && maturity != null) {
        lines.add(
          'At maturity (${_date.format(maturity)}): '
          '${_money.format(v.maturityValue)}',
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
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                line,
                style: TextStyle(color: colors.textPrimary, fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }
}
