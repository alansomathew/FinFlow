import 'package:drift/drift.dart';

import '../paise_converter.dart';

/// A category's budget *limit* for one calendar month. Deliberately has no
/// stored "spent" column -- how much has been spent is always derived live
/// from the transactions table (see BudgetRepository), never cached here,
/// so it can never drift out of sync with the ledger the way a manually
/// maintained running total could.
///
/// Primary key is (category, monthYear) rather than just category, so each
/// month gets its own row: this is what makes "previous months archived,
/// never deleted" (SRS §6) possible at all -- the old schema had category
/// alone as the key, so every month's save overwrote the last one and no
/// history could ever exist.
class Budgets extends Table {
  TextColumn get category => text()();
  TextColumn get monthYear => text()(); // 'YYYY-MM'
  IntColumn get limitAmount => integer().map(const PaiseConverter())();
  TextColumn get currency => text().withDefault(const Constant('INR'))();

  /// Pro-tier: unspent budget from this category carries over into next
  /// month's limit instead of resetting.
  BoolColumn get rolloverEnabled =>
      boolean().withDefault(const Constant(false))();

  /// The part of [limitAmount] carried in from last month's unspent money
  /// (rollover). The user's own limit is limitAmount minus this. v18.
  IntColumn get carriedIn =>
      integer().withDefault(const Constant(0)).map(const PaiseConverter())();

  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {category, monthYear};
}
