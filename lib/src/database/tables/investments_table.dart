import 'package:drift/drift.dart';

import '../paise_converter.dart';

class Investments extends Table {
  TextColumn get id => text()();
  TextColumn get type => text()(); // 'SIP', 'Mutual Fund', 'Stock'
  TextColumn get name => text()();
  RealColumn get unitsQuantity => real()();
  IntColumn get purchasePrice => integer().map(const PaiseConverter())();
  IntColumn get currentPrice => integer().map(const PaiseConverter())();
  TextColumn get datePurchased => text()();
  TextColumn get currency => text().withDefault(const Constant('INR'))();

  // v22: deposits, schemes and chit funds (see InvestmentKind). All
  // nullable so market holdings and older rows need none of them.

  /// InvestmentKind.id ('po_rd', 'bank_fd', 'chit', ...).
  TextColumn get kind => text().nullable()();
  IntColumn get principal => integer().nullable().map(const PaiseConverter())();
  IntColumn get monthlyAmount =>
      integer().nullable().map(const PaiseConverter())();
  RealColumn get ratePercent => real().nullable()();

  /// 'YYYY-MM-DD'.
  TextColumn get startDate => text().nullable()();
  IntColumn get tenureMonths => integer().nullable()();

  /// Account the monthly payment comes from (auto-posted); none = not
  /// posted.
  TextColumn get debitAccountId => text().nullable()();
  IntColumn get chitValue => integer().nullable().map(const PaiseConverter())();
  IntColumn get prizedMonth => integer().nullable()();
  IntColumn get prizeAmount =>
      integer().nullable().map(const PaiseConverter())();
  IntColumn get dividends => integer().nullable().map(const PaiseConverter())();

  /// v23: AMFI scheme code of a mutual fund; when set, the current price
  /// follows the daily NAV. Cleared to price it by hand.
  TextColumn get schemeCode => text().nullable()();

  /// v24: SIP step-up, % added to the instalment every 12 instalments.
  RealColumn get stepUpPercent => real().nullable()();

  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
