import 'package:drift/drift.dart';

import '../paise_converter.dart';

/// One row per day of the daily spending limit: what the limit was, what
/// was spent, and how the day ended. Kept on the phone only; it can always
/// be rebuilt from transactions and budgets.
@DataClassName('DailyBudgetDay')
class DailyBudgetLog extends Table {
  @override
  String get tableName => 'daily_budget_log';

  /// Local calendar day, 'YYYY-MM-DD'.
  TextColumn get date => text()();

  /// The limit at the start of the day.
  IntColumn get limitAmount => integer().map(const PaiseConverter())();

  /// Flexible spending on the day.
  IntColumn get spentAmount => integer().map(const PaiseConverter())();

  /// 'open' (today), 'within' or 'over' once the day has closed.
  TextColumn get status => text()();

  /// When today's overspend alert was sent; at most one per day.
  DateTimeColumn get alertedAt => dateTime().nullable()();

  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {date};
}
