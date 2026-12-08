import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_colors.dart';
import '../../../constants/app_sizes.dart';
import '../../../utils/month_key.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../budget/data/budget_repository.dart';
import '../../transactions/data/transaction_repository.dart';
import '../data/daily_budget_repository.dart';
import '../data/health_score_repository.dart';
import '../domain/health_score.dart';

/// This month's score with the 12-month trend, for the dashboard.
class HealthScoreStatus {
  const HealthScoreStatus(this.current, this.trend);

  final HealthScore current;
  final List<({String period, int score})> trend;

  /// Change since the previous stored month, or null.
  int? get change {
    final score = current.score;
    if (score == null || trend.length < 2) return null;
    return score - trend[trend.length - 2].score;
  }
}

/// Recomputes (and stores) this month's score whenever transactions,
/// budgets or accounts change.
final healthScoreStatusProvider = FutureProvider.autoDispose<HealthScoreStatus>(
  (ref) async {
    ref.watch(transactionListProvider);
    ref.watch(budgetListProvider);
    ref.watch(accountListProvider);
    final repo = ref.read(healthScoreRepositoryProvider);
    final month = budgetMonthOf(ref.read(clockProvider)());
    final current = await repo.saveScore(month);
    return HealthScoreStatus(current, await repo.trend(month));
  },
);

Color _scoreColor(int score) {
  if (score >= 70) return AppColors.success;
  if (score >= 40) return AppColors.warning;
  return AppColors.error;
}

/// Dashboard card: score out of 100, change since last month, the
/// 12-month trend, and the one action that would lift the score most.
class HealthScoreCard extends ConsumerWidget {
  const HealthScoreCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(healthScoreStatusProvider);
    return status.maybeWhen(
      data: (s) => _card(s),
      orElse: () => const SizedBox.shrink(),
    );
  }

  Widget _card(HealthScoreStatus s) {
    final score = s.current.score;
    final change = s.change;
    final action = s.current.action;
    final hint = s.current.hints.isEmpty ? null : s.current.hints.first;

    return Container(
      padding: const EdgeInsets.all(AppSizes.md),
      decoration: BoxDecoration(
        color: AppColors.cardBg,
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Financial Health Score',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          AppSizes.h8,
          if (score == null)
            Text(
              hint ?? 'Add some income and spending to get a score.',
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13,
              ),
            )
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '$score',
                  style: TextStyle(
                    color: _scoreColor(score),
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(bottom: 6, left: 4),
                  child: Text(
                    '/ 100',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
                if (change != null && change != 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6, left: 10),
                    child: Text(
                      '${change > 0 ? '▲' : '▼'} ${change.abs()} since last month',
                      style: TextStyle(
                        color: change > 0 ? AppColors.success : AppColors.error,
                        fontSize: 12,
                      ),
                    ),
                  ),
                const Spacer(),
                if (s.trend.length > 1) _Trend(s.trend),
              ],
            ),
            AppSizes.h8,
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in s.current.components.entries)
                  _Pill(e.key.label, e.value.round()),
              ],
            ),
            if (action != null) ...[
              AppSizes.h12,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.trending_up_rounded,
                    color: AppColors.primaryLight,
                    size: 18,
                  ),
                  AppSizes.w8,
                  Expanded(
                    child: Text(
                      action,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (hint != null) ...[
              AppSizes.h8,
              Text(
                hint,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// One small bar per month, height by score.
class _Trend extends StatelessWidget {
  const _Trend(this.points);

  final List<({String period, int score})> points;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Last ${points.length} months',
      child: SizedBox(
        height: 36,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final p in points)
              Container(
                width: 6,
                height: 4 + 32 * p.score / 100,
                margin: const EdgeInsets.only(left: 3),
                decoration: BoxDecoration(
                  color: _scoreColor(p.score).withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.label, this.score);

  final String label;
  final int score;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: _scoreColor(score).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '$label $score',
        style: TextStyle(color: _scoreColor(score), fontSize: 11),
      ),
    );
  }
}
