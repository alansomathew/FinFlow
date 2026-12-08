import 'package:drift/drift.dart' show Value;
import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/database/database_provider.dart';
import 'package:finflow/src/features/auth/data/auth_repository.dart';
import 'package:finflow/src/features/insights/data/daily_budget_repository.dart';
import 'package:finflow/src/features/investments/data/investments_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repository_test_helpers.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    db = makeTestDatabase();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        authProvider.overrideWith((ref) => AuthNotifier.test(testGuest)),
        clockProvider.overrideWithValue(() => DateTime(2026, 12, 5, 9)),
      ],
    );
    await insertTestAccount(db, id: 'bank', balance: 100000);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  /// A ₹1,000 SIP started 1 Dec 2025 with a 10% yearly step-up, added to
  /// FinFlow in Nov 2026 holding 10 units bought at ₹40.
  Future<void> addSip({String? schemeCode}) {
    return db
        .into(db.investments)
        .insert(
          InvestmentsCompanion.insert(
            id: 'sip',
            type: 'SIP',
            name: 'Index fund',
            unitsQuantity: 10,
            purchasePrice: 40,
            currentPrice: 40,
            datePurchased: '2025-12-01',
            kind: const Value('sip'),
            monthlyAmount: const Value(1000),
            stepUpPercent: const Value(10),
            startDate: const Value('2025-12-01'),
            debitAccountId: const Value('bank'),
            schemeCode: Value(schemeCode),
            createdAt: Value(DateTime(2026, 11, 1)),
          ),
        );
  }

  test('the 13th instalment is stepped up by 10%', () async {
    await addSip();
    final repo = container.read(investmentsRepositoryProvider);
    expect(await repo.postDueInstalments(), 2); // Nov and Dec 2026
    final rows = await db.select(db.transactions).get();
    final byId = {for (final r in rows) r.id: r.amount};
    expect(byId['inv_sip_2026-11-01'], 1000); // instalment 12
    expect(byId['inv_sip_2026-12-01'], 1100); // instalment 13
  });

  test('a fund linked to AMFI buys units at the latest NAV', () async {
    await db
        .into(db.fundNavs)
        .insert(
          FundNavsCompanion.insert(
            schemeCode: '120503',
            name: 'Index fund - Direct Plan - Growth',
            nav: 50,
            navDate: '2026-12-04',
          ),
        );
    await addSip(schemeCode: '120503');
    final repo = container.read(investmentsRepositoryProvider);
    await repo.postDueInstalments();

    final row = await (db.select(
      db.investments,
    )..where((t) => t.id.equals('sip'))).getSingle();
    // 10 + 1000/50 + 1100/50 = 52 units, bought for 400 + 2100.
    expect(row.unitsQuantity, closeTo(52, 0.001));
    expect(row.purchasePrice, closeTo(2500 / 52, 0.01));
    expect(row.currentPrice, 50);
  });

  test('a fund without a NAV keeps its units', () async {
    await addSip();
    await container.read(investmentsRepositoryProvider).postDueInstalments();
    final row = await (db.select(
      db.investments,
    )..where((t) => t.id.equals('sip'))).getSingle();
    expect(row.unitsQuantity, 10);
  });
}
