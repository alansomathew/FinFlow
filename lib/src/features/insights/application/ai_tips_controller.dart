import 'dart:convert';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/pro_tier_service.dart';
import '../../../utils/month_key.dart';
import '../../budget/data/budget_repository.dart';
import '../../budget/presentation/salary_split_card.dart';
import '../../debt/data/debt_repository.dart';
import '../../investments/data/investments_repository.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/domain/personal_profile.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../data/daily_budget_repository.dart';
import '../domain/insight_prompt.dart';
import '../domain/insight_quota.dart';
import '../presentation/health_score_card.dart';
import 'daily_budget_controller.dart';

/// Gemini model for tips: fast and cheap, no billing needed on the Gemini
/// Developer API. Change here when Google retires it.
const insightModel = 'gemini-3.5-flash-lite';

/// Asks Gemini (through Firebase AI Logic, checked by App Check) for tips
/// on a prompt. Returns the raw reply.
class GeminiTipsSource {
  Future<String?> generate(String prompt) async {
    final model = FirebaseAI.googleAI(appCheck: FirebaseAppCheck.instance)
        .generativeModel(
          model: insightModel,
          systemInstruction: Content.system(insightSystemInstruction),
          generationConfig: GenerationConfig(
            maxOutputTokens: 400,
            temperature: 0.6,
          ),
        );
    final response = await model
        .generateContent([Content.text(prompt)])
        .timeout(const Duration(seconds: 25));
    return response.text;
  }
}

final geminiTipsSourceProvider = Provider<GeminiTipsSource>(
  (ref) => GeminiTipsSource(),
);

/// The AI tips setting (on by default); off sends nothing to Gemini.
class AiTipsEnabledNotifier extends StateNotifier<bool> {
  AiTipsEnabledNotifier() : super(true) {
    SharedPreferences.getInstance().then((p) {
      if (mounted) state = p.getBool(key) ?? true;
    });
  }

  static const key = 'ai_tips_enabled';

  Future<void> set(bool on) async {
    state = on;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, on);
  }
}

final aiTipsEnabledProvider =
    StateNotifierProvider<AiTipsEnabledNotifier, bool>(
      (ref) => AiTipsEnabledNotifier(),
    );

class AiTipsState {
  const AiTipsState({
    this.tips = const [],
    this.loading = false,
    this.message,
    this.remaining,
    this.limitLabel = '',
  });

  /// Today's AI tips (empty: show the built-in tip).
  final List<String> tips;
  final bool loading;

  /// Why there are no AI tips (offline, quota used up...).
  final String? message;
  final int? remaining;

  /// 'this week' (Free) or 'today' (Pro).
  final String limitLabel;

  AiTipsState copyWith({
    List<String>? tips,
    bool? loading,
    String? message,
    bool clearMessage = false,
    int? remaining,
    String? limitLabel,
  }) => AiTipsState(
    tips: tips ?? this.tips,
    loading: loading ?? this.loading,
    message: clearMessage ? null : (message ?? this.message),
    remaining: remaining ?? this.remaining,
    limitLabel: limitLabel ?? this.limitLabel,
  );
}

/// Gets AI tips on request (each request counts against the quota) and
/// keeps today's for the rest of the day.
class AiTipsController extends StateNotifier<AiTipsState> {
  AiTipsController(this._ref) : super(const AiTipsState()) {
    _restore();
  }

  final Ref _ref;
  static const _cacheKey = 'ai_tips_cache';

  bool get _pro => _ref.read(isProProvider).valueOrNull ?? false;
  DateTime _now() => _ref.read(clockProvider)();

  Future<InsightQuota> _quota() async =>
      InsightQuota(await SharedPreferences.getInstance(), _now);

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final quota = InsightQuota(prefs, _now);
    var tips = const <String>[];
    final raw = prefs.getString(_cacheKey);
    if (raw != null) {
      final cached = jsonDecode(raw) as Map<String, dynamic>;
      if (cached['day'] == dayKeyOf(_now())) {
        tips = (cached['tips'] as List).cast<String>();
      }
    }
    if (!mounted) return;
    state = state.copyWith(
      tips: tips,
      remaining: quota.remaining(_pro),
      limitLabel: _pro ? 'today' : 'this week',
    );
  }

  Future<void> ask() async {
    if (state.loading || !_ref.read(aiTipsEnabledProvider)) return;
    final pro = _pro;
    final quota = await _quota();
    if (!await quota.take(pro)) {
      state = state.copyWith(
        remaining: 0,
        message: pro
            ? 'You\'ve used today\'s ${InsightQuota.proPerDay} AI tips. '
                  'More tomorrow.'
            : 'You\'ve used this week\'s ${InsightQuota.freePerWeek} AI '
                  'tips. More on Monday.',
      );
      return;
    }
    state = state.copyWith(
      loading: true,
      clearMessage: true,
      remaining: quota.remaining(pro),
    );
    try {
      final prompt = buildInsightPrompt(await _summary());
      final tips = parseTips(
        await _ref.read(geminiTipsSourceProvider).generate(prompt),
      );
      if (tips.isEmpty) throw const FormatException('No tips in the reply');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cacheKey,
        jsonEncode({'day': dayKeyOf(_now()), 'tips': tips}),
      );
      state = state.copyWith(tips: tips, loading: false);
    } catch (e) {
      debugPrint('AI tips failed: $e');
      await quota.giveBack(pro);
      state = state.copyWith(
        loading: false,
        remaining: quota.remaining(pro),
        message:
            'AI tips aren\'t available right now. Check your internet '
            'connection and try again.',
      );
    }
  }

  /// This month in rounded totals, from the phone's own data.
  Future<MonthlySummary> _summary() async {
    final now = _now();
    final month = monthKeyOf(now);
    final split = await _ref.read(salarySplitProvider.future);
    final profile = _ref.read(personalProfileProvider).valueOrNull;
    final daily = await _ref.read(dailyBudgetStatusProvider.future);
    int? score;
    try {
      score = (await _ref.read(healthScoreStatusProvider.future)).current.score;
    } catch (_) {}
    final txs = _ref.read(transactionListProvider).valueOrNull ?? [];
    final budgets = _ref.read(budgetListProvider).valueOrNull ?? [];
    final loans = _ref.read(loanListProvider).valueOrNull ?? [];
    final investments = _ref.read(investmentListProvider).valueOrNull ?? [];

    // Only built-in category names go out; the user's own are "Other".
    final presets = {for (final c in TransactionCategory.presets) c.name};
    final byCategory = <String, double>{};
    var needs = 0.0, wants = 0.0, savings = 0.0;
    for (final t in txs) {
      if (monthKeyOf(t.date) != month || !t.isSpending) continue;
      final name = presets.contains(t.category) ? t.category : 'Other';
      byCategory[name] = (byCategory[name] ?? 0) + t.amount;
      switch (t.bucket) {
        case BudgetBucket.needs:
          needs += t.amount;
        case BudgetBucket.wants:
          wants += t.amount;
        case BudgetBucket.savings:
          savings += t.amount;
        default:
          break;
      }
    }
    final top = byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return MonthlySummary(
      monthName: DateFormat('MMMM').format(now),
      dayOfMonth: now.day,
      daysInMonth: DateTime(now.year, now.month + 1, 0).day,
      income: split?.plan.income,
      needs: split?.needs ?? needs,
      wants: split?.wants ?? wants,
      savings: split?.savings ?? savings,
      plannedNeeds: split?.plan.needs,
      plannedWants: split?.plan.wants,
      plannedSavings: split?.plan.savings,
      fixedBills: split?.plan.fixed ?? 0,
      todayLimit: daily?.budget.todayLimit,
      healthScore: score,
      topCategories: [
        for (final e in top.take(5)) (category: e.key, amount: e.value),
      ],
      overBudgetCategories: [
        for (final b in budgets)
          if (b.spentAmount > b.limitAmount && presets.contains(b.category))
            b.category,
      ],
      age: profile?.age(now),
      occupation: PersonalProfile.occupations[profile?.occupation],
      dependents: profile?.dependents ?? 0,
      goal: PersonalProfile.goals[profile?.goal],
      risk: profile?.risk,
      emiTotal: loans.fold(0.0, (s, l) => s + l.emiAmount),
      investmentValue: investments.fold(
        0.0,
        (s, i) => s + i.valueOn(now).current,
      ),
    );
  }
}

final aiTipsProvider = StateNotifierProvider<AiTipsController, AiTipsState>(
  (ref) => AiTipsController(ref),
);
