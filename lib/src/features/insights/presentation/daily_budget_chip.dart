import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../l10n/generated/app_localizations.dart';
import '../../../constants/app_colors.dart';
import '../../../constants/app_sizes.dart';
import '../application/daily_budget_controller.dart';

/// Dashboard chip: today's spending limit, what's left (or how far over),
/// and the within-limit streak. Amber from 80% of the limit, red once
/// over. Prompts for a budget when there is none.
class DailyBudgetChip extends ConsumerWidget {
  const DailyBudgetChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final status = ref.watch(dailyBudgetStatusProvider);

    return status.when(
      loading: () => _frame(
        accent: AppColors.primary,
        label: l10n.dashboardSafeDailySpend,
        value: '…',
      ),
      error: (_, _) => _frame(
        accent: AppColors.primary,
        label: l10n.dashboardSafeDailySpend,
        value: '—',
      ),
      data: (s) {
        if (s == null) {
          return _frame(
            accent: AppColors.primary,
            label: l10n.dashboardSafeDailySpend,
            value: '—',
            detail: 'Set a budget to get a daily limit',
          );
        }
        final b = s.budget;
        final accent = b.isOverToday
            ? AppColors.error
            : b.usedFractionToday >= 0.8
            ? AppColors.warning
            : AppColors.primary;
        final value = b.isOverToday
            ? '${formatInr(b.overToday)} over'
            : '${formatInr(b.leftToday)} left';
        final next = b.nextDaysLimit;
        final detail = b.isOverToday && next != null
            ? 'Next days: ${formatInr(next)}/day'
            : 'of ${formatInr(b.todayLimit)} today';
        return _frame(
          accent: accent,
          label: l10n.dashboardSafeDailySpend,
          value: value,
          detail: detail,
          streak: s.streak,
        );
      },
    );
  }

  Widget _frame({
    required Color accent,
    required String label,
    required String value,
    String? detail,
    int streak = 0,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSizes.md,
        vertical: 12,
      ),
      decoration: BoxDecoration(
        color: AppColors.cardBg,
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        border: Border.all(color: accent.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: accent == AppColors.primary
                        ? AppColors.primaryLight
                        : accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (streak > 0)
                Tooltip(
                  message: '$streak days in a row within your limit',
                  child: Text(
                    '🔥 $streak',
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          AppSizes.h4,
          Text(
            value,
            style: TextStyle(
              color: accent == AppColors.primary ? Colors.white : accent,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (detail != null) ...[
            const SizedBox(height: 2),
            Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 10,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
