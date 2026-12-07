import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../constants/app_colors.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../application/ai_tips_controller.dart';
import '../domain/insight_prompt.dart';
import 'ai_tips_card.dart';

/// The money coach's full analysis, grouped by area: spending, loans,
/// investing, goals and stability.
class MoneyCoachScreen extends ConsumerWidget {
  const MoneyCoachScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final state = ref.watch(aiTipsProvider);
    final advice = state.advice;
    final remaining = state.remaining;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const Text('Money coach'),
        actions: [
          if (state.loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              tooltip: remaining == null
                  ? 'Refresh'
                  : 'Refresh ($remaining left ${state.limitLabel})',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: (remaining ?? 1) > 0
                  ? () => ref.read(aiTipsProvider.notifier).refresh()
                  : null,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSizes.md),
        children: [
          if (advice == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSizes.lg),
              child: Text(
                state.loading
                    ? 'Analysing your money…'
                    : 'No analysis yet. Add your salary, expenses, loans, '
                          'investments or goals and the coach will look at '
                          'them.',
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.textSecondary),
              ),
            )
          else ...[
            if (advice.headline.isNotEmpty)
              Card(
                color: AppColors.primary.withValues(alpha: 0.10),
                child: Padding(
                  padding: const EdgeInsets.all(AppSizes.md),
                  child: Text(
                    advice.headline,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
            for (final area in CoachArea.values)
              if (advice.tips.any((t) => t.area == area)) ...[
                AppSizes.h16,
                Row(
                  children: [
                    Icon(
                      coachAreaIcon(area),
                      size: 18,
                      color: AppColors.primaryLight,
                    ),
                    AppSizes.w8,
                    Text(
                      area.label,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
                AppSizes.h8,
                Card(
                  color: colors.cardBg,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSizes.md,
                      AppSizes.md,
                      AppSizes.md,
                      2,
                    ),
                    child: Column(
                      children: [
                        for (final tip in advice.tips.where(
                          (t) => t.area == area,
                        ))
                          CoachTipRow(tip: tip, maxLines: null),
                      ],
                    ),
                  ),
                ),
              ],
            AppSizes.h16,
            Text(
              'Updated ${DateFormat('d MMM yyyy, h:mm a').format(advice.generatedAt)}. '
              'The coach updates by itself when your data changes.',
              style: TextStyle(color: colors.textMuted, fontSize: 12),
            ),
          ],
          if (state.message != null) ...[
            AppSizes.h8,
            Text(
              state.message!,
              style: TextStyle(color: colors.warning, fontSize: 12),
            ),
          ],
          AppSizes.h16,
          Text(
            'Suggestions from Google Gemini based on your FinFlow data. '
            'They are general guidance, not investment, tax or legal '
            'advice; check with a SEBI-registered adviser before big '
            'decisions. Shared: rounded amounts, categories, merchant '
            'names, loans, investments, goals, age band, work, family size '
            'and city. Never your name, account numbers, notes or SMS. '
            'Turn it off in Settings → AI tips.',
            style: TextStyle(color: colors.textMuted, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
