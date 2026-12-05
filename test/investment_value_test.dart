import 'package:drift/drift.dart' show Value;
import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/database/database_provider.dart';
import 'package:finflow/src/features/auth/data/auth_repository.dart';
import 'package:finflow/src/features/insights/data/daily_budget_repository.dart';
import 'package:finflow/src/features/investments/data/investments_repository.dart';
import 'package:finflow/src/features/investments/domain/investment_kinds.dart';
import 'package:finflow/src/features/investments/domain/investment_value.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repository_test_helpers.dart';

InvestmentTerms _terms(
  String kind, {
  double principal = 0,
  double monthly = 0,
  double? rate,
  int? tenure,
  DateTime? start,
}) {
  final k = InvestmentKind.byId(kind);
  return InvestmentTerms(
    kind: k,
    principal: principal,
    monthlyAmount: monthly,
    ratePercent: rate ?? k.defaultRate ?? 0,
    tenureMonths: tenure ?? k.defaultTenureMonths ?? 0,
    start: start ?? DateTime(2026, 1, 10),
  );
}

void main() {
  final start = DateTime(2026, 1, 10);
  final atMaturity = DateTime(2031, 1, 10);

  group('Post Office schemes match the official calculators', () {
    test('RD ₹1,000 a month, 5 years at 6.7% → about ₹71,366', () {
      final v = valueInvestment(_terms('po_rd', monthly: 1000), atMaturity);
      expect(v.invested, 60000);
      expect(v.maturityValue, closeTo(71366, 1));
      expect(v.maturityDate, DateTime(2031, 1, 10));
    });

    test('NSC ₹10,000 at 7.7% → about ₹14,490', () {
      final v = valueInvestment(_terms('nsc', principal: 10000), start);
      expect(v.maturityValue, closeTo(14490, 1));
      expect(v.current, 10000); // nothing earned on day one
    });

    test('TD 5 years ₹10,000 at 7.5% → about ₹14,499', () {
      final v = valueInvestment(_terms('po_td5', principal: 10000), start);
      expect(v.maturityValue, closeTo(14499, 1));
    });

    test('KVP doubles in 115 months', () {
      final v = valueInvestment(_terms('kvp', principal: 50000), start);
      expect(v.maturityValue, 100000);
      expect(v.maturityDate, DateTime(2035, 8, 10));
    });

    test('MIS pays its interest monthly; the deposit stays', () {
      final v = valueInvestment(_terms('po_mis', principal: 100000), start);
      expect(v.payoutPerPeriod, closeTo(616.67, 0.01));
      expect(v.current, 100000);
    });
  });

  test('value today grows with the months passed', () {
    final terms = _terms('bank_fd', principal: 100000, rate: 7, tenure: 24);
    final early = valueInvestment(terms, DateTime(2026, 2, 9));
    final later = valueInvestment(terms, DateTime(2026, 7, 10));
    expect(early.current, 100000); // first month not complete
    expect(later.monthsDone, 6);
    expect(later.current, greaterThan(103000));
    expect(later.monthsLeft, 18);
  });

  test('SSY deposits stop after 15 years but grow until 21', () {
    final v = valueInvestment(
      _terms('ssy', monthly: 1000),
      DateTime(2047, 1, 10),
    );
    expect(v.invested, 180000);
    expect(v.maturityValue, greaterThan(v.invested * 2));
  });

  group('chit fund', () {
    final chit = InvestmentTerms(
      kind: InvestmentKind.byId('chit'),
      monthlyAmount: 5000,
      tenureMonths: 20,
      chitValue: 100000,
      start: start,
      dividends: 4200,
      prizedMonth: 6,
      prizeAmount: 82000,
    );

    test('paid so far, still owed and the net cost after the prize', () {
      final v = valueInvestment(chit, DateTime(2026, 7, 15));
      expect(v.monthsDone, 7); // Jan..Jul instalments
      expect(v.invested, 35000 - 4200);
      expect(v.chitStillOwed, 65000);
      // 82,000 received vs 1,00,000 − 4,200 paid in all.
      expect(v.chitNet, -13800);
      expect(v.current, 82000);
    });

    test('not prized: the full value at the end is the gain', () {
      final notTaken = InvestmentTerms(
        kind: InvestmentKind.byId('chit'),
        monthlyAmount: 5000,
        tenureMonths: 20,
        chitValue: 100000,
        start: start,
        dividends: 6000,
      );
      final v = valueInvestment(notTaken, DateTime(2026, 7, 15));
      expect(v.chitNet, 6000);
    });
  });

  test('older records keep their kind', () {
    expect(InvestmentKind.byId('Stock').id, 'stock');
    expect(InvestmentKind.byId('Mutual Fund').id, 'mf');
    expect(InvestmentKind.byId('SIP').id, 'sip');
    expect(InvestmentKind.byId('nonsense').id, 'stock');
  });

  group('postDueInstalments', () {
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

    Future<void> addRd({String? account = 'bank'}) {
      return db
          .into(db.investments)
          .insert(
            InvestmentsCompanion.insert(
              id: 'rd',
              type: 'Post Office RD',
              name: 'PO RD',
              unitsQuantity: 1,
              purchasePrice: 0,
              currentPrice: 0,
              datePurchased: '2026-11-01',
              kind: const Value('po_rd'),
              monthlyAmount: const Value(2000),
              ratePercent: const Value(6.7),
              startDate: const Value('2026-11-01'),
              tenureMonths: const Value(60),
              debitAccountId: Value(account),
              createdAt: Value(DateTime(2026, 11, 1)),
            ),
          );
    }

    test('posts each due instalment once, as Savings', () async {
      await addRd();
      final repo = container.read(investmentsRepositoryProvider);
      expect(await repo.postDueInstalments(), 2); // 1 Nov, 1 Dec
      expect(await repo.postDueInstalments(), 0);
      final rows = await db.select(db.transactions).get();
      expect(rows.map((r) => r.id).toSet(), {
        'inv_rd_2026-11-01',
        'inv_rd_2026-12-01',
      });
      expect(rows.first.bucket, 'savings');
      expect(rows.first.amount, 2000);
      expect(rows.first.category, 'FD / RD');
    });

    test('the instalment of the month it was added is posted', () async {
      // Started on the 1st, added to FinFlow on the 4th of the same month.
      await db
          .into(db.investments)
          .insert(
            InvestmentsCompanion.insert(
              id: 'rd2',
              type: 'Post Office RD',
              name: 'New RD',
              unitsQuantity: 1,
              purchasePrice: 0,
              currentPrice: 0,
              datePurchased: '2026-12-01',
              kind: const Value('po_rd'),
              monthlyAmount: const Value(1000),
              startDate: const Value('2026-12-01'),
              tenureMonths: const Value(60),
              debitAccountId: const Value('bank'),
              createdAt: Value(DateTime(2026, 12, 4)),
            ),
          );
      final repo = container.read(investmentsRepositoryProvider);
      expect(await repo.postDueInstalments(), 1);
      final rows = await db.select(db.transactions).get();
      expect(rows.single.id, 'inv_rd2_2026-12-01');
    });

    test('no paying account: nothing is posted', () async {
      await addRd(account: null);
      expect(
        await container
            .read(investmentsRepositoryProvider)
            .postDueInstalments(),
        0,
      );
    });
  });
}
