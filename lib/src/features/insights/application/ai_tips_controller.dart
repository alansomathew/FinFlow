import 'dart:async';
import 'dart:convert';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/pro_tier_service.dart';
import '../../../services/remote_settings.dart';
import '../../../utils/month_key.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../budget/data/budget_repository.dart';
import '../../budget/presentation/salary_split_card.dart';
import '../../debt/data/debt_repository.dart';
import '../../debt/domain/loan_progress.dart';
import '../../goals/data/goals_repository.dart';
import '../../investments/data/investments_repository.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/domain/personal_profile.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../data/daily_budget_repository.dart';
import '../domain/insight_prompt.dart';
import '../domain/insight_quota.dart';
import '../presentation/health_score_card.dart';

/// Gemini models for the money coach, newest first. All work on the
/// Gemini Developer API without billing. When one isn't available (retired,
/// not enabled for the project, over its quota) the next is tried. The
/// Remote Config parameter `ai_models` overrides this list without an app
/// update (see RemoteSettings); this is the fallback.
const insightModels = [
  'gemini-4-hydrogen',
  'gemini-3.8-flash',
  'gemini-3.5-flash-lite',
];

/// Asks Gemini (through Firebase AI Logic, checked by App Check) for the
/// analysis of a prompt. Returns the raw reply (JSON).
class GeminiTipsSource {
  GeminiTipsSource({this.modelOverride});

  /// Models to use instead of the configured ones (tests).
  final List<String>? modelOverride;

  /// Newest first: from Remote Config (`ai_models`) when set there,
  /// otherwise [insightModels].
  List<String> get models =>
      modelOverride ?? RemoteSettings.aiModels ?? insightModels;

  /// The model that answered last (shown nowhere; useful in logs).
  String? lastModel;

  Future<String?> generate(String prompt) async {
    Object? lastError;
    for (final name in models) {
      try {
        final reply = await _ask(name, prompt);
        lastModel = name;
        return reply;
      } on TimeoutException {
        rethrow; // a slow network: another model won't help
      } catch (e) {
        lastError = e;
        debugPrint('AI coach: $name unavailable ($e); trying the next model');
      }
    }
    throw lastError ?? StateError('No Gemini model configured');
  }

  Future<String?> _ask(String model, String prompt) async {
    final gemini = FirebaseAI.googleAI(appCheck: FirebaseAppCheck.instance)
        .generativeModel(
          model: model,
          systemInstruction: Content.system(insightSystemInstruction),
          generationConfig: GenerationConfig(
            // Newer models think before answering; thinking counts here.
            maxOutputTokens: 8192,
            temperature: 0.5,
            responseMimeType: 'application/json',
          ),
        );
    final response = await gemini
        .generateContent([Content.text(prompt)])
        .timeout(const Duration(seconds: 60));
    return response.text;
  }
}

final geminiTipsSourceProvider = Provider<GeminiTipsSource>(
  (ref) => GeminiTipsSource(),
);

/// The AI coach setting. Off until the person agrees to it (DPDP: consent
/// must be a clear affirmative action), and never for anyone under 18
/// (Gemini API terms). Turning it on records when consent was given.
class AiTipsEnabledNotifier extends StateNotifier<bool> {
  AiTipsEnabledNotifier() : super(false) {
    SharedPreferences.getInstance().then((p) {
      if (mounted) state = p.getBool(key) ?? false;
    });
  }

  static const key = 'ai_tips_enabled';
  static const consentKey = 'ai_coach_consent_at';

  Future<void> set(bool on) async {
    state = on;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, on);
    if (on) {
      await prefs.setString(consentKey, DateTime.now().toIso8601String());
    }
  }
}

/// The AI coach is for adults only.
bool isAdultForAi(int? age) => age == null || age >= 18;

final aiTipsEnabledProvider =
    StateNotifierProvider<AiTipsEnabledNotifier, bool>(
      (ref) => AiTipsEnabledNotifier(),
    );

class AiTipsState {
  const AiTipsState({
    this.advice,
    this.loading = false,
    this.message,
    this.remaining,
    this.limitLabel = '',
    this.tooLittleData = false,
  });

  /// The latest analysis (null: show the built-in tip).
  final MoneyAdvice? advice;
  final bool loading;

  /// Why there is no new analysis (offline, refreshes used up...).
  final String? message;

  /// Manual refreshes left.
  final int? remaining;

  /// 'this week' (Free) or 'today' (Pro).
  final String limitLabel;

  /// Nothing recorded yet to analyse.
  final bool tooLittleData;

  AiTipsState copyWith({
    MoneyAdvice? advice,
    bool? loading,
    String? message,
    bool clearMessage = false,
    int? remaining,
    String? limitLabel,
    bool? tooLittleData,
  }) => AiTipsState(
    advice: advice ?? this.advice,
    loading: loading ?? this.loading,
    message: clearMessage ? null : (message ?? this.message),
    remaining: remaining ?? this.remaining,
    limitLabel: limitLabel ?? this.limitLabel,
    tooLittleData: tooLittleData ?? this.tooLittleData,
  );
}

/// The money coach. Analyses the person's money by itself: once when there
/// is no analysis yet, and again (at most once a day) after the data has
/// changed. "Refresh" asks again on request, counted against
/// [InsightQuota].
class AiTipsController extends StateNotifier<AiTipsState> {
  AiTipsController(this._ref) : super(const AiTipsState()) {
    _restored = _restore();
  }

  final Ref _ref;
  late final Future<void> _restored;
  static const _cacheKey = 'ai_coach_cache';
  static const _adultsOnly =
      'The AI money coach is only for people aged 18 and over.';

  /// Fingerprints already tried automatically this run (so a failure isn't
  /// retried on every rebuild).
  final _autoTried = <String>{};

  bool get _pro => _ref.read(isProProvider).valueOrNull ?? false;
  DateTime _now() => _ref.read(clockProvider)();

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final quota = InsightQuota(prefs, _now);
    MoneyAdvice? advice;
    final raw = prefs.getString(_cacheKey);
    if (raw != null) {
      try {
        advice = MoneyAdvice.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {}
    }
    if (!mounted) return;
    state = state.copyWith(
      advice: advice,
      remaining: quota.remaining(_pro),
      limitLabel: _pro ? 'today' : 'this week',
    );
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Analyses by itself when there's nothing yet, or when the data has
  /// changed and the last analysis is from an earlier day. Called by the
  /// Home card whenever the data it shows changes; cheap when nothing is
  /// due.
  Future<void> autoRefresh() async {
    await _restored;
    if (!mounted || state.loading || !_ref.read(aiTipsEnabledProvider)) {
      return;
    }
    final snapshot = await _snapshot();
    if (!mounted) return;
    if (snapshot.isEmpty) {
      state = state.copyWith(tooLittleData: true);
      return;
    }
    if (!isAdultForAi(snapshot.age)) {
      state = state.copyWith(message: _adultsOnly);
      return;
    }
    if (state.tooLittleData) state = state.copyWith(tooLittleData: false);
    final prompt = buildInsightPrompt(snapshot);
    final fp = promptFingerprint(prompt);
    final last = state.advice;
    final due =
        last == null ||
        (last.fingerprint != fp && !_sameDay(last.generatedAt, _now()));
    if (!due || !_autoTried.add(fp)) return;
    await _generate(prompt, fp);
  }

  /// "Refresh": a new analysis now, counted against the quota.
  Future<void> refresh() async {
    await _restored;
    if (state.loading || !_ref.read(aiTipsEnabledProvider)) return;
    final pro = _pro;
    final quota = InsightQuota(await SharedPreferences.getInstance(), _now);
    if (!await quota.take(pro)) {
      state = state.copyWith(
        remaining: 0,
        message: pro
            ? 'You\'ve used today\'s ${InsightQuota.proPerDay} refreshes. '
                  'The coach updates by itself when your data changes.'
            : 'You\'ve used this week\'s ${InsightQuota.freePerWeek} '
                  'refreshes. The coach still updates by itself when your '
                  'data changes.',
      );
      return;
    }
    state = state.copyWith(remaining: quota.remaining(pro));
    final snapshot = await _snapshot();
    if (snapshot.isEmpty) {
      await quota.giveBack(pro);
      state = state.copyWith(
        tooLittleData: true,
        remaining: quota.remaining(pro),
      );
      return;
    }
    if (!isAdultForAi(snapshot.age)) {
      await quota.giveBack(pro);
      state = state.copyWith(
        message: _adultsOnly,
        remaining: quota.remaining(pro),
      );
      return;
    }
    final prompt = buildInsightPrompt(snapshot);
    final ok = await _generate(prompt, promptFingerprint(prompt));
    if (!ok) {
      await quota.giveBack(pro);
      if (mounted) state = state.copyWith(remaining: quota.remaining(pro));
    }
  }

  Future<bool> _generate(String prompt, String fingerprint) async {
    state = state.copyWith(loading: true, clearMessage: true);
    try {
      final reply = await _ref.read(geminiTipsSourceProvider).generate(prompt);
      final parsed = parseAdvice(reply, _now());
      if (parsed == null) throw const FormatException('Unusable reply');
      final advice = MoneyAdvice(
        headline: parsed.headline,
        tips: parsed.tips,
        generatedAt: parsed.generatedAt,
        fingerprint: fingerprint,
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey, jsonEncode(advice.toJson()));
      if (mounted) state = state.copyWith(advice: advice, loading: false);
      return true;
    } catch (e) {
      debugPrint('AI coach failed: $e');
      if (mounted) {
        state = state.copyWith(
          loading: false,
          message:
              'Couldn\'t update the analysis right now. Check your internet '
              'connection; FinFlow will try again later.',
        );
      }
      return false;
    }
  }

  /// The person's money as the coach sees it, from the phone's own data.
  Future<MoneySnapshot> _snapshot() async {
    final now = _now();
    final month = budgetMonthOf(now);
    SalarySplit? split;
    try {
      split = await _ref.read(salarySplitProvider.future);
    } catch (_) {}
    final profile = _ref.read(personalProfileProvider).valueOrNull;
    int? score;
    try {
      score = (await _ref.read(healthScoreStatusProvider.future)).current.score;
    } catch (_) {}
    final txs = _ref.read(transactionListProvider).valueOrNull ?? const [];
    final budgets = _ref.read(budgetListProvider).valueOrNull ?? const [];
    final loans = _ref.read(loanListProvider).valueOrNull ?? const [];
    final investments =
        _ref.read(investmentListProvider).valueOrNull ?? const [];
    final goals = _ref.read(goalListProvider).valueOrNull ?? const [];
    final accounts = _ref.read(accountListProvider).valueOrNull ?? const [];

    // This month and the three before it, by bucket and category.
    final earlier = [for (var i = 1; i <= 3; i++) shiftMonthKey(month, -i)];
    final earlierKeys = earlier.toSet();
    final totals = <String, List<double>>{}; // income, needs, wants, savings
    final thisMonthByCat = <String, double>{};
    final earlierByCat = <String, double>{};
    var needs = 0.0, wants = 0.0, savings = 0.0;
    for (final t in txs) {
      if (t.isTransfer) continue;
      final key = budgetMonthOf(t.date);
      final row = totals.putIfAbsent(key, () => [0, 0, 0, 0]);
      switch (t.bucket) {
        case BudgetBucket.income:
          row[0] += t.amount;
        case BudgetBucket.needs:
          row[1] += t.amount;
        case BudgetBucket.wants:
          row[2] += t.amount;
        case BudgetBucket.savings:
          row[3] += t.amount;
        default:
          break;
      }
      final spending =
          t.bucket == BudgetBucket.needs || t.bucket == BudgetBucket.wants;
      if (!spending) continue;
      if (key == month) {
        thisMonthByCat[t.category] =
            (thisMonthByCat[t.category] ?? 0) + t.amount;
      } else if (earlierKeys.contains(key)) {
        earlierByCat[t.category] = (earlierByCat[t.category] ?? 0) + t.amount;
      }
    }
    final current = totals[month];
    if (current != null) {
      needs = current[1];
      wants = current[2];
      savings = current[3];
    }
    final history = <MonthTotals>[
      for (final m in earlier)
        if (totals[m] case final row?)
          MonthTotals(
            label: DateFormat(
              'MMM yyyy',
            ).format(budgetMonthRange(m).end.subtract(const Duration(days: 1))),
            income: row[0],
            needs: row[1],
            wants: row[2],
            savings: row[3],
          ),
    ];
    final monthsOfHistory = history.isEmpty ? 1 : history.length;

    final budgetFor = {
      for (final b in budgets)
        if (b.monthYear == month) b.category: b.limitAmount,
    };
    final categoryNames = {...thisMonthByCat.keys, ...earlierByCat.keys};
    final categories =
        [
          for (final name in categoryNames)
            CategoryLine(
              name: name,
              thisMonth: thisMonthByCat[name] ?? 0,
              monthlyAverage: (earlierByCat[name] ?? 0) / monthsOfHistory,
              budget: budgetFor[name],
            ),
        ]..sort(
          (a, b) => (b.thisMonth + b.monthlyAverage).compareTo(
            a.thisMonth + a.monthlyAverage,
          ),
        );

    // Merchants and payees of the last 90 days.
    final since = now.subtract(const Duration(days: 90));
    final byMerchant =
        <
          String,
          ({String name, Map<String, int> cats, int count, double total})
        >{};
    for (final t in txs) {
      if (t.date.isBefore(since) ||
          !(t.bucket == BudgetBucket.needs || t.bucket == BudgetBucket.wants)) {
        continue;
      }
      final name = cleanMerchant(t.payee);
      if (name.isEmpty) continue;
      final key = name.toLowerCase();
      final m = byMerchant[key];
      final cats = m?.cats ?? <String, int>{};
      cats[t.category] = (cats[t.category] ?? 0) + 1;
      byMerchant[key] = (
        name: m?.name ?? name,
        cats: cats,
        count: (m?.count ?? 0) + 1,
        total: (m?.total ?? 0) + t.amount,
      );
    }
    final merchants = [
      for (final m in byMerchant.values)
        MerchantLine(
          name: m.name,
          category:
              (m.cats.entries.toList()
                    ..sort((a, b) => b.value.compareTo(a.value)))
                  .first
                  .key,
          count: m.count,
          total: m.total,
        ),
    ]..sort((a, b) => b.total.compareTo(a.total));

    final loanLines = <LoanLine>[];
    for (final l in loans) {
      final start = DateTime.tryParse(l.startDate);
      if (start == null) continue;
      final progress = loanProgress(
        principal: l.loanAmount,
        annualRate: l.interestRate,
        tenureMonths: l.tenureMonths,
        emiAmount: l.emiAmount,
        start: start,
        asOf: now,
      );
      if (progress.isClosed) continue;
      loanLines.add(
        LoanLine(
          name: l.lenderName,
          outstanding: progress.outstanding,
          ratePercent: l.interestRate,
          emi: l.emiAmount,
          monthsLeft: progress.remaining,
          isCardEmi: l.isCardEmi,
        ),
      );
    }

    return MoneySnapshot(
      asOf: now,
      age: profile?.age(now),
      occupation: PersonalProfile.occupations[profile?.occupation],
      dependents: profile?.dependents ?? 0,
      goal: PersonalProfile.goals[profile?.goal],
      risk: profile?.risk,
      city: profile?.city,
      income: split?.plan.income,
      needs: split?.needs ?? needs,
      wants: split?.wants ?? wants,
      savings: split?.savings ?? savings,
      plannedNeeds: split?.plan.needs,
      plannedWants: split?.plan.wants,
      plannedSavings: split?.plan.savings,
      healthScore: score,
      moneyInHand: accounts
          .where((a) => a.type != 'credit_card')
          .fold(0.0, (s, a) => s + a.balance),
      cardDues: accounts
          .where((a) => a.type == 'credit_card')
          .fold(0.0, (s, a) => s + a.balance.abs()),
      history: history,
      categories: categories.take(10).toList(),
      overBudget: [
        for (final b in budgets)
          if (b.monthYear == month && b.spentAmount > b.limitAmount) b.category,
      ],
      merchants: merchants.take(10).toList(),
      loans: loanLines,
      investments: [
        for (final i in investments)
          () {
            final v = i.valueOn(now);
            return InvestmentLine(
              kind: i.kind.label,
              name: i.name,
              invested: v.invested,
              value: v.current,
              monthly: i.monthlyAmount ?? 0,
            );
          }(),
      ],
      goals: [
        for (final g in goals)
          GoalLine(
            name: g.name,
            target: g.targetAmount,
            saved: g.currentAmount,
            targetDate: g.targetDate,
          ),
      ],
    );
  }
}

final aiTipsProvider = StateNotifierProvider<AiTipsController, AiTipsState>(
  (ref) => AiTipsController(ref),
);
