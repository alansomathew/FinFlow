import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../../services/notification_service.dart';
import '../../../utils/month_key.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../budget/data/budget_repository.dart';
import '../../insights/data/monthly_plan_repository.dart';
import '../../insights/domain/monthly_plan.dart';
import '../../sms/data/sms_device_service.dart';
import '../../transactions/domain/transaction.dart';

final _money = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

/// Whether the current user finished (or skipped through) the set-up
/// guide. Kept per user on the phone.
class OnboardingNotifier extends StateNotifier<AsyncValue<bool>> {
  OnboardingNotifier(this._uid) : super(const AsyncValue.loading()) {
    _load();
  }

  final String? _uid;

  String get _key => 'onboarding_done_$_uid';

  Future<void> _load() async {
    if (_uid == null) {
      state = const AsyncValue.data(true);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    state = AsyncValue.data(prefs.getBool(_key) ?? false);
  }

  Future<void> markDone() async {
    if (_uid != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, true);
    }
    state = const AsyncValue.data(true);
  }
}

final onboardingDoneProvider =
    StateNotifierProvider<OnboardingNotifier, AsyncValue<bool>>((ref) {
      return OnboardingNotifier(ref.watch(authProvider)?.uid);
    });

/// After the profile: the set-up guide for a new user, then [child].
/// Someone who already has accounts (an existing user, or a guest with
/// demo data) goes straight to [child].
class OnboardingGate extends ConsumerWidget {
  const OnboardingGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final done = ref.watch(onboardingDoneProvider);
    final accounts = ref.watch(accountListProvider);
    if (done.valueOrNull == true || done.hasError) return child;
    if (done.isLoading || accounts.isLoading) {
      return Scaffold(
        backgroundColor: context.colors.background,
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if ((accounts.valueOrNull ?? []).isNotEmpty) {
      // Already set up: never show the guide to them.
      Future.microtask(
        () => ref.read(onboardingDoneProvider.notifier).markDone(),
      );
      return child;
    }
    return OnboardingScreen(
      onDone: () => ref.read(onboardingDoneProvider.notifier).markDone(),
    );
  }
}

/// Five skippable steps: currency, first account, monthly income, a
/// suggested budget, and notification and SMS permissions. Reopened from
/// Settings → Set-up guide.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const _steps = 5;
  final _pages = PageController();
  int _step = 0;

  // Step 2: account.
  final _accountName = TextEditingController(text: 'Bank account');
  final _accountBalance = TextEditingController();
  String _accountType = 'bank';

  // Step 3: income.
  final _income = TextEditingController();

  // Step 4: suggested budget categories.
  final _picked = <String>{
    'Rent',
    'Groceries',
    'Utilities',
    'Transport',
    'Dining Out',
    'Shopping',
    'Entertainment',
    'Emergency Fund',
  };
  bool _budgetsCreated = false;

  // Step 5: permissions.
  bool? _notificationsOn;
  bool? _smsOn;

  bool _busy = false;
  final _month = budgetMonthOf(DateTime.now());

  static const _suggested = {
    BudgetBucket.needs: ['Rent', 'Groceries', 'Utilities', 'Transport'],
    BudgetBucket.wants: ['Dining Out', 'Shopping', 'Entertainment'],
    BudgetBucket.savings: ['Emergency Fund', 'SIP'],
  };

  @override
  void initState() {
    super.initState();
    ref
        .read(budgetRepositoryProvider)
        .getMonthlyIncome(_month)
        .then((saved) {
          if (saved != null && mounted && _income.text.isEmpty) {
            _income.text = saved.toStringAsFixed(0);
          }
        })
        .catchError((Object _) {});
  }

  @override
  void dispose() {
    _pages.dispose();
    _accountName.dispose();
    _accountBalance.dispose();
    _income.dispose();
    super.dispose();
  }

  double? _parse(TextEditingController c) =>
      double.tryParse(c.text.replaceAll(',', '').trim());

  void _go(int step) {
    FocusScope.of(context).unfocus();
    setState(() => _step = step);
    _pages.animateToPage(
      step,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  Future<void> _next() async {
    // Typed but not yet saved: keep it rather than lose it.
    if (_step == 1 && _accountName.text.trim().isNotEmpty) {
      final accounts = ref.read(accountListProvider).valueOrNull ?? [];
      if (accounts.isEmpty && _parse(_accountBalance) != null) {
        await _addAccount();
      }
    }
    if (_step == 2) await _saveIncome();
    if (_step < _steps - 1) {
      _go(_step + 1);
    } else {
      widget.onDone();
    }
  }

  Future<void> _addAccount() async {
    final name = _accountName.text.trim();
    if (name.isEmpty) return;
    final balance = _parse(_accountBalance) ?? 0;
    setState(() => _busy = true);
    await ref
        .read(accountListProvider.notifier)
        .add(
          AccountModel(
            id: const Uuid().v4(),
            name: name,
            type: _accountType,
            balance: _accountType == 'credit_card' ? -balance.abs() : balance,
            colorHex: switch (_accountType) {
              'cash' => '#059669',
              'wallet' => '#D97706',
              'credit_card' => '#DC2626',
              _ => '#6366F1',
            },
          ),
        );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _accountName.clear();
      _accountBalance.clear();
    });
  }

  Future<void> _saveIncome() async {
    final income = _parse(_income);
    if (income == null || income <= 0) return;
    await ref.read(budgetRepositoryProvider).setMonthlyIncome(_month, income);
    await ref.read(monthlyPlanRepositoryProvider).savePlan(_month);
    ref.invalidate(monthlyIncomeProvider(_month));
  }

  /// Splits each pool of the suggested plan evenly across the picked
  /// categories in it (rounded to ₹100); the user tunes them later.
  Future<void> _createBudgets(MonthlyPlan plan) async {
    setState(() => _busy = true);
    final notifier = ref.read(budgetListProvider.notifier);
    for (final entry in _suggested.entries) {
      final names = entry.value.where(_picked.contains).toList();
      if (names.isEmpty) continue;
      final pool = switch (entry.key) {
        BudgetBucket.needs => plan.needs,
        BudgetBucket.wants => plan.wants,
        _ => plan.savings,
      };
      final each = (pool / names.length / 100).floor() * 100.0;
      if (each <= 0) continue;
      for (final name in names) {
        await notifier.setLimit(name, each, _month);
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _budgetsCreated = true;
    });
  }

  Future<void> _askNotifications() async {
    final service = ref.read(notificationServiceProvider);
    await service.init();
    final on = await service.requestPermission();
    final prefs = await SharedPreferences.getInstance();
    // Home won't ask again.
    await prefs.setBool('notification_permission_asked', true);
    if (mounted) setState(() => _notificationsOn = on);
  }

  Future<void> _askSms() async {
    final status = await ref.read(smsDeviceServiceProvider).requestPermission();
    if (mounted) setState(() => _smsOn = status.isGranted);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final last = _step == _steps - 1;

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSizes.lg,
                AppSizes.md,
                AppSizes.sm,
                0,
              ),
              child: Row(
                children: [
                  for (var i = 0; i < _steps; i++)
                    Expanded(
                      child: Container(
                        height: 4,
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: i <= _step ? colors.primary : colors.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  TextButton(
                    onPressed: widget.onDone,
                    child: Text(
                      'Skip all',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _currencyStep(colors),
                  _accountStep(colors),
                  _incomeStep(colors),
                  _budgetStep(colors),
                  _permissionsStep(colors),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSizes.lg),
              child: Row(
                children: [
                  if (_step > 0)
                    TextButton(
                      onPressed: _busy ? null : () => _go(_step - 1),
                      child: const Text('Back'),
                    ),
                  const Spacer(),
                  if (!last)
                    TextButton(
                      onPressed: _busy ? null : () => _go(_step + 1),
                      child: Text(
                        'Skip',
                        style: TextStyle(color: colors.textSecondary),
                      ),
                    ),
                  AppSizes.w8,
                  ElevatedButton(
                    onPressed: _busy ? null : _next,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.primary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSizes.lg,
                        vertical: 14,
                      ),
                    ),
                    child: Text(
                      last ? 'Start using FinFlow' : 'Next',
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _page(
    AppColorExtension colors, {
    required IconData icon,
    required String title,
    required String text,
    required List<Widget> children,
  }) {
    return ListView(
      padding: const EdgeInsets.all(AppSizes.lg),
      children: [
        CircleAvatar(
          radius: 28,
          backgroundColor: colors.primary.withValues(alpha: 0.15),
          child: Icon(icon, color: colors.primary, size: 28),
        ),
        AppSizes.h16,
        Text(
          title,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
        ),
        AppSizes.h8,
        Text(text, style: TextStyle(color: colors.textSecondary, height: 1.4)),
        AppSizes.h24,
        ...children,
      ],
    );
  }

  Widget _currencyStep(AppColorExtension colors) => _page(
    colors,
    icon: Icons.currency_rupee_rounded,
    title: 'Your money, in ₹',
    text:
        'FinFlow keeps every amount in Indian Rupees, written the Indian '
        'way (₹1,25,000).',
    children: [
      Card(
        color: colors.cardBg,
        child: ListTile(
          leading: const Text('🇮🇳', style: TextStyle(fontSize: 24)),
          title: Text(
            'Indian Rupee (₹)',
            style: TextStyle(color: colors.textPrimary),
          ),
          subtitle: Text(
            'Other currencies are not supported yet',
            style: TextStyle(color: colors.textMuted, fontSize: 12),
          ),
          trailing: Icon(Icons.check_circle, color: colors.success),
        ),
      ),
    ],
  );

  Widget _accountStep(AppColorExtension colors) {
    final accounts = ref.watch(accountListProvider).valueOrNull ?? [];
    return _page(
      colors,
      icon: Icons.account_balance_outlined,
      title: 'Where your money is',
      text:
          'Add your bank account, cash or wallet with what it holds today. '
          'Every expense and income is then taken from or added to one, so '
          'money in hand stays right.',
      children: [
        if (accounts.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final a in accounts)
                Chip(
                  avatar: Icon(Icons.check, size: 16, color: colors.success),
                  label: Text('${a.name} · ${_money.format(a.balance)}'),
                ),
            ],
          ),
          AppSizes.h16,
        ],
        Wrap(
          spacing: 8,
          children: [
            for (final t in const {
              'bank': 'Bank',
              'cash': 'Cash',
              'wallet': 'Wallet / UPI',
              'credit_card': 'Credit card',
            }.entries)
              ChoiceChip(
                label: Text(t.value),
                selected: _accountType == t.key,
                onSelected: (_) => setState(() => _accountType = t.key),
              ),
          ],
        ),
        AppSizes.h12,
        TextField(
          controller: _accountName,
          textCapitalization: TextCapitalization.words,
          style: TextStyle(color: colors.textPrimary),
          decoration: const InputDecoration(labelText: 'Name, e.g. HDFC'),
        ),
        AppSizes.h12,
        TextField(
          controller: _accountBalance,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: TextStyle(color: colors.textPrimary),
          decoration: InputDecoration(
            labelText: _accountType == 'credit_card'
                ? 'Amount owed today'
                : 'Balance today',
            prefixText: '₹ ',
          ),
        ),
        AppSizes.h12,
        OutlinedButton.icon(
          onPressed: _busy ? null : _addAccount,
          icon: const Icon(Icons.add),
          label: Text(accounts.isEmpty ? 'Add account' : 'Add another'),
        ),
      ],
    );
  }

  Widget _incomeStep(AppColorExtension colors) => _page(
    colors,
    icon: Icons.payments_outlined,
    title: 'Your monthly income',
    text:
        'Your take-home pay each month. FinFlow uses it to suggest how much '
        'to spend on needs, on wants, and how much to save.',
    children: [
      TextField(
        controller: _income,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: TextStyle(color: colors.textPrimary, fontSize: 20),
        decoration: const InputDecoration(
          labelText: 'Monthly take-home',
          prefixText: '₹ ',
        ),
      ),
    ],
  );

  Widget _budgetStep(AppColorExtension colors) {
    final income = _parse(_income);
    if (income == null || income <= 0) {
      return _page(
        colors,
        icon: Icons.pie_chart_outline,
        title: 'A budget to start with',
        text:
            'Add your monthly income in the previous step to get a suggested '
            'budget. You can also set one up later on the Budget tab.',
        children: const [],
      );
    }
    final inputs = ref.watch(planInputsProvider(_month)).valueOrNull;
    final plan = planMonth(
      period: _month,
      income: income,
      fixed: inputs?.fixed ?? 0,
      committedSavings: inputs?.committedSavings ?? 0,
    );
    Widget pool(BudgetBucket bucket, double amount) {
      final names = _suggested[bucket]!;
      return Card(
        color: colors.cardBg,
        margin: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    bucket.displayName,
                    style: TextStyle(
                      color: bucket.color,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    _money.format(amount),
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              AppSizes.h8,
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final n in names)
                    FilterChip(
                      label: Text(
                        '${TransactionCategory.getByName(n).icon} $n',
                      ),
                      selected: _picked.contains(n),
                      onSelected: _budgetsCreated
                          ? null
                          : (on) => setState(
                              () => on ? _picked.add(n) : _picked.remove(n),
                            ),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return _page(
      colors,
      icon: Icons.pie_chart_outline,
      title: 'A budget to start with',
      text:
          'Suggested from ${_money.format(income)} a month (50/30/20, adjusted '
          'for bills and savings you already have). Pick the categories you '
          'use; each part is split evenly across them. You can change any '
          'amount later.',
      children: [
        pool(BudgetBucket.needs, plan.needs),
        pool(BudgetBucket.wants, plan.wants),
        pool(BudgetBucket.savings, plan.savings),
        AppSizes.h8,
        _budgetsCreated
            ? Row(
                children: [
                  Icon(Icons.check_circle, color: colors.success),
                  AppSizes.w8,
                  Text(
                    'Budgets created',
                    style: TextStyle(color: colors.textPrimary),
                  ),
                ],
              )
            : OutlinedButton.icon(
                onPressed: _busy || _picked.isEmpty
                    ? null
                    : () async {
                        await _saveIncome();
                        await _createBudgets(plan);
                      },
                icon: const Icon(Icons.auto_awesome_outlined),
                label: const Text('Create these budgets'),
              ),
      ],
    );
  }

  Widget _permissionsStep(AppColorExtension colors) {
    Widget tile({
      required IconData icon,
      required String title,
      required String text,
      required bool? granted,
      required VoidCallback onAllow,
    }) {
      return Card(
        color: colors.cardBg,
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(AppSizes.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: colors.primary),
              AppSizes.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    AppSizes.h4,
                    Text(
                      text,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    AppSizes.h8,
                    granted == null
                        ? OutlinedButton(
                            onPressed: onAllow,
                            child: const Text('Allow'),
                          )
                        : Text(
                            granted
                                ? 'Allowed'
                                : 'Not allowed: change it '
                                      'any time in phone settings',
                            style: TextStyle(
                              color: granted
                                  ? colors.success
                                  : colors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return _page(
      colors,
      icon: Icons.notifications_active_outlined,
      title: 'Stay on track',
      text: 'Two optional permissions that make FinFlow work for you.',
      children: [
        tile(
          icon: Icons.notifications_outlined,
          title: 'Budget alerts',
          text:
              'A note the moment you go over today\'s limit, bill and EMI '
              'reminders, and a morning and evening summary.',
          granted: _notificationsOn,
          onAllow: _askNotifications,
        ),
        tile(
          icon: Icons.sms_outlined,
          title: 'Read bank SMS',
          text:
              'Spots bank and UPI messages and offers them as transactions '
              'for you to confirm. Messages never leave your phone.',
          granted: _smsOn,
          onAllow: _askSms,
        ),
      ],
    );
  }
}
