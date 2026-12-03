import 'package:drift/drift.dart';

import '../paise_converter.dart';

/// One month's plan (see `planMonth`): income split into Needs, Wants and
/// Savings after fixed commitments. Kept on the phone; it can always be
/// rebuilt from income, loans, recurring rules and budgets.
@DataClassName('MonthlyPlanRow')
class MonthlyPlans extends Table {
  /// 'YYYY-MM'.
  TextColumn get period => text()();
  IntColumn get income => integer().map(const PaiseConverter())();

  /// 'planner' or 'median'.
  TextColumn get incomeSource => text()();
  IntColumn get fixed => integer().map(const PaiseConverter())();
  IntColumn get needs => integer().map(const PaiseConverter())();
  IntColumn get wants => integer().map(const PaiseConverter())();
  IntColumn get savingsTarget => integer().map(const PaiseConverter())();
  IntColumn get shortfall => integer().map(const PaiseConverter())();

  /// Day of the month the budget period starts. Always 1 for now.
  IntColumn get resetDay => integer().withDefault(const Constant(1))();

  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {period};
}
