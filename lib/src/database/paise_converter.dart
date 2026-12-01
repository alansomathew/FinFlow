import 'package:drift/drift.dart';

/// Stores money as whole paise (an INTEGER column) while the rest of the
/// app keeps working in rupees as `double`.
///
/// Every write is rounded to the nearest paisa, so no value on disk can
/// carry floating-point noise such as 0.30000000000000004, and sums done in
/// SQL (see AppDatabase.backfillOpeningBalances) are exact. Moving domain
/// arithmetic itself to integers comes with the StabilityEngine (plan P2/P3).
class PaiseConverter extends TypeConverter<double, int> {
  const PaiseConverter();

  @override
  double fromSql(int fromDb) => fromDb / 100;

  @override
  int toSql(double value) => (value * 100).round();
}
