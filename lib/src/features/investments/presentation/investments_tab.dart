import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../../services/pro_tier_service.dart';
import '../../transactions/data/transaction_repository.dart';
import '../data/investments_repository.dart';
import '../domain/investment_kinds.dart';
import '../domain/investment_value.dart';
import '../domain/sip.dart';
import 'close_investment_sheet.dart';
import 'investment_form_sheet.dart';
import '../../pro/presentation/pro_screen.dart';

class InvestmentsTab extends ConsumerStatefulWidget {
  const InvestmentsTab({super.key});

  @override
  ConsumerState<InvestmentsTab> createState() => _InvestmentsTabState();
}

class _InvestmentsTabState extends ConsumerState<InvestmentsTab>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: InvestmentGroup.values.length,
      vsync: this,
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  String _formatCurrency(double amount) {
    return NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    ).format(amount);
  }

  Future<void> _showAddSheet() async {
    final saved = await showModalBottomSheet<InvestmentModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const InvestmentFormSheet(),
    );
    _showGroupOf(saved);
  }

  Future<void> _showEditSheet(InvestmentModel investment) async {
    final saved = await showModalBottomSheet<InvestmentModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => InvestmentFormSheet(existing: investment),
    );
    _showGroupOf(saved);
  }

  /// Jumps to the tab that holds [saved], so a new entry is visible at once.
  void _showGroupOf(InvestmentModel? saved) {
    if (saved == null || !mounted) return;
    final index = InvestmentGroup.values.indexOf(saved.kind.group);
    if (index >= 0 && index != _tabController.index) {
      _tabController.animateTo(index);
    }
  }

  Future<void> _showCloseSheet(InvestmentModel investment) {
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
      builder: (_) => CloseInvestmentSheet(investment: investment),
    );
  }

  Future<void> _confirmDelete(InvestmentModel investment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final colors = context.colors;
        return AlertDialog(
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSizes.radiusMd),
          ),
          title: Text(
            'Delete Investment?',
            style: TextStyle(color: colors.textPrimary),
          ),
          content: Text(
            'This removes "${investment.name}" from your portfolio, as if '
            'it was never added. Payments already recorded stay in your '
            'transactions.\n\nGot money back from it? Use "Close and '
            'withdraw" instead, so it reaches your account.',
            style: TextStyle(color: colors.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(
                'Cancel',
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text('Delete', style: TextStyle(color: colors.error)),
            ),
          ],
        );
      },
    );
    if (confirmed == true) {
      await ref.read(investmentListProvider.notifier).remove(investment.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isPro = ref.watch(isProProvider).valueOrNull ?? false;

    if (!isPro) {
      return const _InvestmentsUpsell();
    }

    final investmentsAsync = ref.watch(investmentListProvider);

    return Scaffold(
      backgroundColor: colors.background,
      floatingActionButton: FloatingActionButton(
        backgroundColor: colors.primary,
        onPressed: _showAddSheet,
        child: const Icon(Icons.add, color: Colors.white),
      ),
      body: investmentsAsync.when(
        data: (investments) {
          double totalInvested = 0;
          double currentVal = 0;

          for (final inv in investments) {
            final v = inv.valueOn();
            totalInvested += v.invested;
            currentVal += v.current;
          }

          final returns = currentVal - totalInvested;
          final returnsPercent = totalInvested > 0
              ? (returns / totalInvested * 100)
              : 0.0;
          final isPositive = returns >= 0;

          return Padding(
            padding: const EdgeInsets.all(AppSizes.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Portfolio Header Summary Card
                Container(
                  padding: const EdgeInsets.all(AppSizes.md),
                  decoration: BoxDecoration(
                    color: colors.cardBg,
                    borderRadius: BorderRadius.circular(AppSizes.radiusMd),
                  ),
                  child: Column(
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Portfolio Value',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                      ),
                      AppSizes.h4,
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _formatCurrency(currentVal),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      AppSizes.h12,
                      Divider(color: colors.border, height: 1),
                      AppSizes.h12,
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Invested Amount',
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 10,
                                ),
                              ),
                              Text(
                                _formatCurrency(totalInvested),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'Total returns',
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 10,
                                ),
                              ),
                              Row(
                                children: [
                                  Icon(
                                    isPositive
                                        ? Icons.arrow_drop_up_rounded
                                        : Icons.arrow_drop_down_rounded,
                                    color: isPositive
                                        ? colors.success
                                        : colors.error,
                                    size: 16,
                                  ),
                                  Text(
                                    '${isPositive ? "+" : ""}${_formatCurrency(returns)} (${returnsPercent.toStringAsFixed(2)}%)',
                                    style: TextStyle(
                                      color: isPositive
                                          ? colors.success
                                          : colors.error,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                AppSizes.h16,

                // One tab per group: market, deposits & schemes, chits.
                TabBar(
                  controller: _tabController,
                  indicatorColor: colors.primary,
                  labelColor: colors.textPrimary,
                  unselectedLabelColor: colors.textSecondary,
                  isScrollable: true,
                  tabs: [
                    for (final g in InvestmentGroup.values) Tab(text: g.label),
                  ],
                ),
                AppSizes.h12,

                // Tab Content List
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      for (final g in InvestmentGroup.values)
                        _buildInvestmentList(
                          investments
                              .where((inv) => inv.kind.group == g)
                              .toList(),
                        ),
                    ],
                  ),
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

  Widget _buildInvestmentList(List<InvestmentModel> list) {
    final colors = context.colors;
    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'No assets logged in this category.',
              style: TextStyle(color: colors.textSecondary),
            ),
            AppSizes.h12,
            ElevatedButton.icon(
              onPressed: _showAddSheet,
              icon: const Icon(Icons.add_rounded, color: Colors.white),
              label: const Text(
                'Add Investment',
                style: TextStyle(color: Colors.white),
              ),
              style: ElevatedButton.styleFrom(backgroundColor: colors.primary),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      itemCount: list.length,
      itemBuilder: (context, index) => _card(list[index]),
    );
  }

  /// For a SIP: what was paid, its XIRR, and the next (stepped) instalment.
  List<String> _sipLines(InvestmentModel inv, double invested, double value) {
    final start = DateTime.tryParse(inv.startDate ?? '');
    final monthly = inv.monthlyAmount ?? 0;
    if (start == null || monthly <= 0) return const [];
    final prefix = 'inv_${inv.id}_';
    final txs = ref.watch(transactionListProvider).valueOrNull ?? const [];
    final paid = <CashFlow>[
      for (final t in txs)
        if (t.id.startsWith(prefix)) (date: t.date, amount: t.amount),
    ];
    final now = DateTime.now();
    final s = sipSummary(
      paid: paid,
      invested: invested,
      value: value,
      start: start,
      today: now,
    );
    final lines = <String>[];
    final rate = s.xirr;
    lines.add(
      [
        if (s.instalments > 0)
          'Paid ${_formatCurrency(paid.fold(0.0, (a, f) => a + f.amount))} '
              'in ${s.instalments} instalment${s.instalments == 1 ? '' : 's'}',
        if (rate != null) 'XIRR ${(rate * 100).toStringAsFixed(1)}% a year',
      ].join(' · '),
    );
    var k = inv.instalmentIndexOn(now) ?? 0;
    if (!monthsAfter(start, k).isAfter(now)) k++;
    final next = monthsAfter(start, k);
    final amount = inv.instalmentFor(k);
    final step = inv.stepUpPercent ?? 0;
    lines.add(
      'Next ${_formatCurrency(amount)} on '
      '${DateFormat('dd MMM').format(next)}'
      '${step > 0 ? ' · steps up $step% every year' : ''}',
    );
    return lines.where((l) => l.isNotEmpty).toList();
  }

  Widget _card(InvestmentModel inv) {
    final colors = context.colors;
    final kind = inv.kind;
    final v = inv.valueOn();
    final date = DateFormat('dd MMM yyyy');
    final gain = v.gain;
    final pct = v.invested > 0 ? gain / v.invested * 100 : 0.0;
    final up = gain >= 0;

    final details = <String>[];
    double? progress;
    switch (kind.method) {
      case ValueMethod.market:
        final whole = inv.unitsQuantity == inv.unitsQuantity.roundToDouble();
        details.add(
          'Qty ${inv.unitsQuantity.toStringAsFixed(whole ? 0 : 2)} '
          '· avg ${_formatCurrency(inv.purchasePrice)} '
          '· now ${_formatCurrency(inv.currentPrice)}',
        );
        if (kind.monthlyDeposit) {
          details.addAll(_sipLines(inv, v.invested, v.current));
        }
      case ValueMethod.chit:
        final total = inv.tenureMonths ?? 0;
        if (total > 0) progress = v.monthsDone / total;
        details.add('${v.monthsDone} of $total paid · ${v.monthsLeft} left');
        details.add(
          inv.prizedMonth != null
              ? 'Prize taken in month ${inv.prizedMonth}: '
                    '${_formatCurrency(inv.prizeAmount ?? 0)} · still to pay '
                    '${_formatCurrency(v.chitStillOwed ?? 0)}'
              : 'Chit value ${_formatCurrency(inv.chitValue ?? 0)} · prize '
                    'not taken yet',
        );
      default:
        final total = inv.tenureMonths ?? 0;
        if (total > 0) progress = v.monthsDone / total;
        final rate = inv.ratePercent;
        final payout = v.payoutPerPeriod;
        final monthly = inv.monthlyAmount ?? 0;
        details.add(
          [
            if (rate != null) '$rate%',
            if (payout != null)
              'pays ${_formatCurrency(payout)} a '
                  '${kind.payoutsPerYear == 12 ? 'month' : 'quarter'}',
            if (monthly > 0) '${_formatCurrency(monthly)}/month',
          ].join(' · '),
        );
        final maturity = v.maturityDate;
        final maturityValue = v.maturityValue;
        if (maturity != null && maturityValue != null) {
          details.add(
            '${_formatCurrency(maturityValue)} on ${date.format(maturity)}',
          );
        }
    }

    return Card(
      color: colors.cardBg,
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        onTap: () => _showEditSheet(inv),
        onLongPress: () => _confirmDelete(inv),
        child: Padding(
          padding: const EdgeInsets.all(AppSizes.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          inv.name,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          kind.label,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _formatCurrency(v.current),
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      if (kind.method != ValueMethod.chit && v.invested > 0)
                        Text(
                          '${up ? '+' : '−'}${_formatCurrency(gain.abs())} '
                          '(${pct.abs().toStringAsFixed(1)}%)',
                          style: TextStyle(
                            color: up ? colors.success : colors.error,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                    ],
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    color: colors.surface,
                    icon: Icon(Icons.more_vert, color: colors.textSecondary),
                    onSelected: (action) => switch (action) {
                      'edit' => _showEditSheet(inv),
                      'close' => _showCloseSheet(inv),
                      _ => _confirmDelete(inv),
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'edit',
                        child: ListTile(
                          leading: Icon(Icons.edit_outlined),
                          title: Text('Edit'),
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'close',
                        child: ListTile(
                          leading: Icon(Icons.savings_outlined),
                          title: Text('Close and withdraw'),
                          subtitle: Text('Money back into an account'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: ListTile(
                          leading: Icon(
                            Icons.delete_outline,
                            color: colors.error,
                          ),
                          title: Text(
                            'Delete',
                            style: TextStyle(color: colors.error),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              AppSizes.h8,
              for (final line in details.where((d) => d.isNotEmpty))
                Text(
                  line,
                  style: TextStyle(color: colors.textSecondary, fontSize: 11),
                ),
              if (progress != null) ...[
                AppSizes.h8,
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: progress.clamp(0.0, 1.0),
                    minHeight: 5,
                    backgroundColor: colors.border,
                    valueColor: AlwaysStoppedAnimation(colors.primary),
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

class _InvestmentsUpsell extends StatelessWidget {
  const _InvestmentsUpsell();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.background,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSizes.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.workspace_premium_rounded,
                color: colors.warning,
                size: 48,
              ),
              AppSizes.h16,
              Text(
                'Investments is a Pro Feature',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              AppSizes.h8,
              Text(
                'Track stocks, mutual funds, SIPs, FDs, RDs, Post Office schemes and chit funds in one place. Upgrade to Pro to unlock this module.',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
                textAlign: TextAlign.center,
              ),
              AppSizes.h16,
              FilledButton.icon(
                onPressed: () => openPro(context),
                icon: const Icon(Icons.workspace_premium_rounded),
                label: const Text('See FinFlow Pro'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
