import 'package:drift/drift.dart';

/// Latest mutual fund NAVs from AMFI's daily file (NAVAll.txt), one row per
/// scheme. Downloaded on the phone (no server); also the list the fund
/// search in the investment form looks in. Not synced: every phone fetches
/// its own copy.
@DataClassName('FundNavRow')
class FundNavs extends Table {
  /// AMFI scheme code, e.g. '120503'.
  TextColumn get schemeCode => text()();
  TextColumn get name => text()();

  /// 'Direct Plan' / 'Regular Plan' (blank in older rows).
  TextColumn get plan => text().withDefault(const Constant(''))();

  /// 'Growth Option', 'IDCW Option'... (blank in older rows).
  TextColumn get option => text().withDefault(const Constant(''))();

  /// Net asset value per unit, in rupees (4 decimals, so not paise).
  RealColumn get nav => real()();

  /// NAV date, 'YYYY-MM-DD'.
  TextColumn get navDate => text()();

  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {schemeCode};
}
