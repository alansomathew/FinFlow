import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/month_key.dart';

const _key = 'budget_start_day';

/// Reads the saved budget start day into [budgetStartDay]. Call once per
/// isolate before anything works out a budget month (main and the
/// background job).
Future<void> loadBudgetStartDay() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    budgetStartDay = (prefs.getInt(_key) ?? 1).clamp(1, 28);
  } catch (_) {
    budgetStartDay = 1;
  }
}

/// The day budgets start on (Settings → Money). Changing it moves every
/// budget, plan, daily limit and score to the new periods.
class BudgetStartDayNotifier extends StateNotifier<int> {
  BudgetStartDayNotifier() : super(budgetStartDay);

  Future<void> set(int day) async {
    final value = day.clamp(1, 28);
    budgetStartDay = value;
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_key, value);
  }
}

final budgetStartDayProvider =
    StateNotifierProvider<BudgetStartDayNotifier, int>(
      (ref) => BudgetStartDayNotifier(),
    );
