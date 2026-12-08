import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../constants/app_colors.dart';
import '../../../constants/app_sizes.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../debt/data/debt_repository.dart';
import '../../goals/data/goals_repository.dart';
import '../../investments/data/investments_repository.dart';
import '../../profile/data/profile_repository.dart';
import '../../transactions/data/transaction_repository.dart';
import '../application/ai_tips_controller.dart';
import '../domain/insight_prompt.dart';
import 'ai_coach_consent_sheet.dart';
import 'money_coach_screen.dart';

/// Home's money coach. Analyses spending, merchants, loans, investments,
/// goals and the profile by itself (no button) and shows the headline and
/// the three most important tips; the full analysis is a tap away. Shows
/// the built-in tip while there's no analysis, offline, or when switched
/// off in Settings.
class AiTipsCard extends ConsumerStatefulWidget {
  const AiTipsCard({super.key, required this.templateTip});

  final String templateTip;

  @override
  ConsumerState<AiTipsCard> createState() => _AiTipsCardState();
}

class _AiTipsCardState extends ConsumerState<AiTipsCard> {
  int? _lastData;

  /// Lets the coach check whether a new analysis is due whenever the data
  /// it looks at changes (it does nothing when none is due).
  void _maybeAnalyse() {
    final txs = ref.watch(transactionListProvider);
    final loans = ref.watch(loanListProvider);
    final investments = ref.watch(investmentListProvider);
    final goals = ref.watch(goalListProvider);
    final accounts = ref.watch(accountListProvider);
    final profile = ref.watch(personalProfileProvider);
    final enabled = ref.watch(aiTipsEnabledProvider);
    final loaded = [
      txs,
      loans,
      investments,
      goals,
      accounts,
    ].every((a) => a.hasValue);
    if (!enabled || !loaded) return;
    final data = Object.hashAll([
      identityHashCode(txs.value),
      identityHashCode(loans.value),
      identityHashCode(investments.value),
      identityHashCode(goals.value),
      identityHashCode(accounts.value),
      identityHashCode(profile.valueOrNull),
    ]);
    if (data == _lastData) return;
    _lastData = data;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(aiTipsProvider.notifier).autoRefresh();
    });
  }

  void _openFull() => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => const MoneyCoachScreen()));

  @override
  Widget build(BuildContext context) {
    _maybeAnalyse();
    final enabled = ref.watch(aiTipsEnabledProvider);
    final state = ref.watch(aiTipsProvider);
    final advice = enabled ? state.advice : null;

    return Container(
      padding: const EdgeInsets.all(AppSizes.md),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
      ),
      child: InkWell(
        onTap: advice != null ? _openFull : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  advice != null
                      ? Icons.auto_awesome
                      : Icons.psychology_rounded,
                  color: AppColors.primaryLight,
                  size: 22,
                ),
                AppSizes.w8,
                Expanded(
                  child: Text(
                    enabled ? 'Your money coach · FinFlow AI' : 'Tip',
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
                if (state.loading && enabled)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            AppSizes.h8,
            if (advice != null) ...[
              if (advice.headline.isNotEmpty) ...[
                Text(
                  advice.headline,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
                AppSizes.h8,
              ],
              for (final tip in advice.tips.take(3)) CoachTipRow(tip: tip),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Updated ${DateFormat('d MMM, h:mm a').format(advice.generatedAt)}',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _openFull,
                    child: Text('See full analysis (${advice.tips.length})'),
                  ),
                ],
              ),
            ] else ...[
              Text(
                state.loading && enabled
                    ? 'Analysing your spending, loans, investments and '
                          'goals…'
                    : widget.templateTip,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              if (enabled && state.tooLittleData && !state.loading) ...[
                AppSizes.h4,
                const Text(
                  'Add your salary, a few expenses, loans or goals and the '
                  'coach will analyse them for you.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
              if (!enabled)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => askToEnableAiCoach(context, ref),
                    icon: const Icon(Icons.auto_awesome, size: 16),
                    label: const Text('Get personal advice from the AI coach'),
                  ),
                ),
            ],
            if (state.message != null && enabled) ...[
              AppSizes.h4,
              Text(
                state.message!,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

IconData coachAreaIcon(CoachArea area) => switch (area) {
  CoachArea.spending => Icons.shopping_bag_outlined,
  CoachArea.loans => Icons.account_balance_outlined,
  CoachArea.investing => Icons.trending_up_rounded,
  CoachArea.goals => Icons.flag_outlined,
  CoachArea.stability => Icons.shield_outlined,
};

/// One tip: the area's icon, a bold title and the detail.
class CoachTipRow extends StatelessWidget {
  const CoachTipRow({super.key, required this.tip, this.maxLines = 3});

  final CoachTip tip;

  /// Lines of detail shown (null: all).
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              coachAreaIcon(tip.area),
              size: 16,
              color: AppColors.primaryLight,
            ),
          ),
          AppSizes.w8,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tip.title,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  tip.detail,
                  maxLines: maxLines,
                  overflow: maxLines == null ? null : TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
