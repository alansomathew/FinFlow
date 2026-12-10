import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../../services/billing_service.dart';
import '../../../services/pro_tier_service.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../debt/data/debt_repository.dart';
import '../../goals/data/goals_repository.dart';
import '../../insights/domain/insight_quota.dart';
import '../../legal/domain/legal_document.dart';
import '../../legal/presentation/legal_screen.dart';
import '../../sms/data/sms_repository.dart';
import '../../transactions/data/recurring_repository.dart';

/// Opens the FinFlow Pro page.
Future<void> openPro(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute(builder: (_) => const ProScreen()));

/// A "Free tier allows ..." message with a button to the Pro page. The
/// navigator is taken now, so the button still works after the sheet that
/// showed it has closed.
SnackBar proSnackBar(BuildContext context, String message) {
  final nav = Navigator.of(context, rootNavigator: true);
  return SnackBar(
    content: Text(message),
    action: SnackBarAction(
      label: 'See Pro',
      onPressed: () =>
          nav.push(MaterialPageRoute(builder: (_) => const ProScreen())),
    ),
  );
}

const _benefits = [
  (
    Icons.account_balance_wallet_outlined,
    'Unlimited accounts',
    'Free: $kFreeAccountLimit',
  ),
  (
    Icons.trending_up_rounded,
    'Investments tracker',
    'Mutual fund prices from AMFI, SIP returns (XIRR), FDs, RDs, gold, chit funds',
  ),
  (Icons.flag_outlined, 'Unlimited savings goals', 'Free: $kFreeGoalLimit'),
  (
    Icons.account_balance_outlined,
    'Unlimited loans and EMIs',
    'Free: $kFreeLoanLimit',
  ),
  (
    Icons.repeat_rounded,
    'Unlimited recurring payments',
    'Free: $kFreeRecurringLimit',
  ),
  (
    Icons.sms_outlined,
    'Unlimited SMS reading',
    'Free: $kFreeSmsParseLimit messages a month',
  ),
  (
    Icons.insights_rounded,
    'Pro analytics',
    'Top categories, 6-month trend, net worth, PDF export',
  ),
  (
    Icons.auto_awesome,
    'More AI coach refreshes',
    '${InsightQuota.proPerDay} a day (free: ${InsightQuota.freePerWeek} a week)',
  ),
];

class ProScreen extends ConsumerStatefulWidget {
  const ProScreen({super.key});

  @override
  ConsumerState<ProScreen> createState() => _ProScreenState();
}

class _ProScreenState extends ConsumerState<ProScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => ref.read(billingProvider.notifier).start(),
    );
  }

  /// "Save 44%" on the yearly plan against twelve monthly payments.
  String? _saving(List<ProductDetails> products, ProductDetails p) {
    if (p.id != proYearlyId) return null;
    final monthly = products.where((x) => x.id == proMonthlyId).firstOrNull;
    if (monthly == null || monthly.rawPrice <= 0) return null;
    final save = 1 - p.rawPrice / (monthly.rawPrice * 12);
    return save > 0.05 ? 'Save ${(save * 100).round()}%' : null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final billing = ref.watch(billingProvider);
    final isPro = ref.watch(isProProvider).valueOrNull ?? false;
    final notifier = ref.read(billingProvider.notifier);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('FinFlow Pro')),
      body: ListView(
        padding: const EdgeInsets.all(AppSizes.md),
        children: [
          Icon(
            Icons.workspace_premium_rounded,
            color: colors.warning,
            size: 48,
          ),
          AppSizes.h8,
          Text(
            isPro ? 'You\'re on FinFlow Pro' : 'Everything, without limits',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          AppSizes.h16,
          Card(
            color: colors.cardBg,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSizes.sm),
              child: Column(
                children: [
                  for (final (icon, title, detail) in _benefits)
                    ListTile(
                      dense: true,
                      leading: Icon(icon, color: colors.primary),
                      title: Text(
                        title,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        detail,
                        style: TextStyle(color: colors.textSecondary),
                      ),
                    ),
                ],
              ),
            ),
          ),
          AppSizes.h16,
          if (isPro)
            Text(
              'Thank you! Manage or cancel your subscription in the Play '
              'Store app → Profile → Payments & subscriptions.',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary),
            )
          else if (!billing.available)
            Text(
              'Google Play billing isn\'t available on this phone right now. '
              'Check that the Play Store is installed and you\'re signed in.',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary),
            )
          else if (billing.products.isEmpty)
            const Center(child: CircularProgressIndicator())
          else
            for (final p in billing.products)
              Card(
                color: colors.cardBg,
                margin: const EdgeInsets.only(bottom: AppSizes.sm),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSizes.md,
                    vertical: AppSizes.xs,
                  ),
                  title: Text(
                    p.id == proYearlyId ? 'Yearly' : 'Monthly',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    [
                      '${p.price} ${p.id == proYearlyId ? 'a year' : 'a month'}',
                      ?_saving(billing.products, p),
                    ].join(' · '),
                    style: TextStyle(color: colors.textSecondary),
                  ),
                  trailing: FilledButton(
                    onPressed: billing.busy ? null : () => notifier.buy(p),
                    child: const Text('Subscribe'),
                  ),
                ),
              ),
          if (billing.busy) ...[AppSizes.h8, const LinearProgressIndicator()],
          if (billing.message != null) ...[
            AppSizes.h8,
            Text(
              billing.message!,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textPrimary),
            ),
          ],
          AppSizes.h8,
          TextButton(
            onPressed: billing.busy ? null : notifier.restore,
            child: const Text('Restore purchases'),
          ),
          AppSizes.h8,
          Text(
            'Subscriptions renew automatically until you cancel in Google '
            'Play. Cancel any time; Pro stays on until the end of the period '
            'you paid for. Payment is handled by Google Play.',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.textMuted, fontSize: 11),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: () => openLegal(context, LegalDoc.terms),
                child: const Text('Terms of Use'),
              ),
              TextButton(
                onPressed: () => openLegal(context, LegalDoc.privacy),
                child: const Text('Privacy Policy'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
