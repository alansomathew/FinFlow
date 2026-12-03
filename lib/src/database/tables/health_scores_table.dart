import 'package:drift/drift.dart';

/// One Financial Health Score per month, kept for the 12-month trend. Each
/// part is 0–100, or null when there wasn't data to score it.
@DataClassName('HealthScoreRow')
class HealthScores extends Table {
  /// 'YYYY-MM'.
  TextColumn get period => text()();

  /// Overall 0–100.
  IntColumn get score => integer()();

  RealColumn get savingsRate => real().nullable()();
  RealColumn get budgetAdherence => real().nullable()();
  RealColumn get emergencyFund => real().nullable()();
  RealColumn get debtLoad => real().nullable()();
  RealColumn get investmentConsistency => real().nullable()();

  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {period};
}
