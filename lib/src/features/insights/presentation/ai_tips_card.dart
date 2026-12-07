import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_colors.dart';
import '../../../constants/app_sizes.dart';
import '../application/ai_tips_controller.dart';

/// Home's tips: the built-in tip from the phone's own data, and on request
/// three tips from Gemini based on this month's rounded totals and the
/// profile. Falls back to the built-in tip when offline, over quota or
/// switched off in Settings.
class AiTipsCard extends ConsumerWidget {
  const AiTipsCard({super.key, required this.templateTip});

  final String templateTip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(aiTipsEnabledProvider);
    final state = ref.watch(aiTipsProvider);
    final showAi = enabled && state.tips.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(AppSizes.md),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                showAi ? Icons.auto_awesome : Icons.psychology_rounded,
                color: AppColors.primaryLight,
                size: 22,
              ),
              AppSizes.w8,
              Expanded(
                child: Text(
                  showAi ? 'Tips for you · FinFlow AI' : 'Tip',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          AppSizes.h8,
          if (showAi)
            for (final tip in state.tips)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '•  ',
                      style: TextStyle(color: AppColors.primaryLight),
                    ),
                    Expanded(
                      child: Text(
                        tip,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              )
          else
            Text(
              templateTip,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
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
          if (enabled) ...[
            AppSizes.h8,
            Row(
              children: [
                Expanded(
                  child: Text(
                    state.remaining == null
                        ? ''
                        : '${state.remaining} AI requests left '
                              '${state.limitLabel}',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                    ),
                  ),
                ),
                state.loading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : TextButton.icon(
                        onPressed: (state.remaining ?? 1) > 0
                            ? () => ref.read(aiTipsProvider.notifier).ask()
                            : null,
                        icon: const Icon(Icons.auto_awesome, size: 16),
                        label: Text(
                          state.tips.isEmpty ? 'Get AI tips' : 'New tips',
                        ),
                      ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
