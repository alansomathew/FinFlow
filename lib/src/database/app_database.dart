import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

import 'database_key.dart';
import 'encryption.dart';

import '../utils/month_key.dart';
import 'paise_converter.dart';
import 'tables/accounts_table.dart';
import 'tables/background_runs_table.dart';
import 'tables/budgets_table.dart';
import 'tables/custom_categories_table.dart';
import 'tables/daily_budget_log_table.dart';
import 'tables/goals_table.dart';
import 'tables/health_scores_table.dart';
import 'tables/fund_navs_table.dart';
import 'tables/investments_table.dart';
import 'tables/loans_table.dart';
import 'tables/local_settings_table.dart';
import 'tables/monthly_income_table.dart';
import 'tables/monthly_plans_table.dart';
import 'tables/net_worth_snapshots_table.dart';
import 'tables/recurring_rules_table.dart';
import 'tables/sms_inbox_table.dart';
import 'tables/transactions_table.dart';

part 'app_database.g.dart';

const _singletonSettingsId = 0;

@DriftDatabase(
  tables: [
    Accounts,
    Transactions,
    Budgets,
    Loans,
    Investments,
    SmsInbox,
    LocalSettings,
    RecurringRules,
    Goals,
    NetWorthSnapshots,
    MonthlyIncome,
    CustomCategories,
    DailyBudgetLog,
    MonthlyPlans,
    HealthScores,
    BackgroundRuns,
    FundNavs,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  /// Test-only constructor for pointing at an in-memory/custom executor.
  AppDatabase.forTesting(super.executor);

  static AppDatabase? _instance;
  static AppDatabase get instance => _instance ??= AppDatabase();

  @override
  int get schemaVersion => 24;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _createTransactionIndexes();
      await _seedLocalSettings();
    },
    onUpgrade: (m, from, to) async {
      // Rebuilding a parent table (v15 rebuilds accounts) must not trip
      // the ON DELETE RESTRICT foreign keys. A fresh connection starts with
      // foreign keys off and beforeOpen turns them back on; this makes
      // that explicit.
      await customStatement('PRAGMA foreign_keys = OFF;');
      if (from < 2) {
        await m.createTable(localSettings);
        await _seedLocalSettings();
      }
      if (from < 3) {
        await m.createTable(recurringRules);
      }
      if (from < 4) {
        await m.addColumn(localSettings, localSettings.smsParseCount);
        await m.addColumn(localSettings, localSettings.smsParseMonth);
      }
      if (from < 5) {
        // Budgets moves from category-only primary key (one row per
        // category, ever -- every month's save overwrote the last, so no
        // history could exist) to (category, monthYear), and drops the
        // stored spentAmount column entirely in favor of always deriving it
        // live from transactions. Pre-launch, no installed base to migrate
        // data for, so this is a clean drop-and-recreate rather than a
        // column-preserving migration.
        await m.deleteTable('budgets');
        await m.createTable(budgets);
      }
      if (from < 6) {
        await m.addColumn(accounts, accounts.ownerUids);
      }
      if (from < 7) {
        await m.createTable(goals);
      }
      if (from < 8) {
        await m.createTable(netWorthSnapshots);
      }
      if (from < 9) {
        await m.addColumn(localSettings, localSettings.themeMode);
        await m.addColumn(localSettings, localSettings.languageCode);
      }
      if (from < 10) {
        await m.createTable(monthlyIncome);
      }
      if (from < 11) {
        await m.createTable(customCategories);
      }
      if (from < 12) {
        await m.addColumn(loans, loans.isCardEmi);
      }
      if (from < 13) {
        await m.addColumn(accounts, accounts.cardLast4);
      }
      if (from < 14) {
        // Balances become derived (opening + transactions) instead of
        // being mutated on every save. The stored balance already
        // includes every transaction, so the opening balance is that
        // minus the net of the account's transactions.
        await m.addColumn(accounts, accounts.openingBalance);
        // Transfers (and their to_account_id column) only exist from v16.
        await backfillOpeningBalances(includeTransfers: false);
      }
      if (from < 15) {
        // The v15 rebuild creates transactions with the current schema, so
        // it already includes v16's to_account_id (see newColumns there).
        await _migrateMoneyToPaise(m);
      } else if (from < 16) {
        await m.addColumn(transactions, transactions.toAccountId);
      }
      if (from < 17) {
        await m.createTable(dailyBudgetLog);
      }
      // From below 15 the v15 rebuild already created this column.
      if (from >= 15 && from < 18) {
        await m.addColumn(budgets, budgets.carriedIn);
      }
      if (from < 19) {
        await m.createTable(monthlyPlans);
      }
      if (from < 20) {
        await m.createTable(healthScores);
      }
      if (from < 21) {
        await m.createTable(backgroundRuns);
      }
      // From below 15 the v15 rebuild already created these columns.
      if (from >= 15 && from < 22) {
        for (final column in <GeneratedColumn<Object>>[
          investments.kind,
          investments.principal,
          investments.monthlyAmount,
          investments.ratePercent,
          investments.startDate,
          investments.tenureMonths,
          investments.debitAccountId,
          investments.chitValue,
          investments.prizedMonth,
          investments.prizeAmount,
          investments.dividends,
        ]) {
          await m.addColumn(investments, column);
        }
      }
      if (from < 23) {
        await m.createTable(fundNavs);
      }
      // From below 15 the v15 rebuild already created this column.
      if (from >= 15 && from < 23) {
        await m.addColumn(investments, investments.schemeCode);
      }
      // From below 15 the v15 rebuild already created this column.
      if (from >= 15 && from < 24) {
        await m.addColumn(investments, investments.stepUpPercent);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON;');
      // IF NOT EXISTS: adds indexes introduced after a phone's last
      // schema upgrade (no schema bump needed); a no-op otherwise.
      await _createTransactionIndexes();
    },
  );

  /// Sets each account's opening balance to its stored balance minus the
  /// net of its transactions (income adds, everything else subtracts, and
  /// a transfer adds to its to-account).
  /// Used by the v14 migration and after seeding demo data, where the
  /// stored balance is the intended *current* balance.
  Future<void> backfillOpeningBalances({bool includeTransfers = true}) {
    // Money a transfer moved *into* each account. Left out while upgrading
    // from before v16, when the to_account_id column does not exist yet.
    final transfersIn = includeTransfers
        ? ''' - COALESCE((
        SELECT SUM(t.amount)
        FROM transactions t
        WHERE t.to_account_id = accounts.id AND t.deleted_at IS NULL
      ), 0)'''
        : '';
    return customStatement('''
      UPDATE accounts SET opening_balance = balance - COALESCE((
        SELECT SUM(CASE WHEN t.bucket = 'income' THEN t.amount ELSE -t.amount END)
        FROM transactions t
        WHERE t.account_id = accounts.id AND t.deleted_at IS NULL
      ), 0)$transfersIn
    ''');
  }

  /// Indexes for the query patterns the app actually runs: filtering a
  /// single account's history and date-range/category reporting. Created
  /// by SQL rather than declared on the table, so a table rebuild (v15)
  /// drops them and they are created again here.
  Future<void> _createTransactionIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_transactions_account_date '
      'ON transactions (account_id, date);',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_transactions_category '
      'ON transactions (category);',
    );
    // Month totals (budgets, daily budget) filter on date alone.
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_transactions_date '
      'ON transactions (date);',
    );
  }

  /// v15: every money column moves from REAL rupees to INTEGER paise (see
  /// PaiseConverter). Each table is rebuilt with its new column types and
  /// every amount is multiplied by 100 and rounded on the way across.
  Future<void> _migrateMoneyToPaise(Migrator m) async {
    Expression<int> paise(String column) =>
        CustomExpression<int>('CAST(ROUND($column * 100) AS INTEGER)');

    await m.alterTable(
      TableMigration(
        accounts,
        columnTransformer: {
          accounts.balance: paise('balance'),
          accounts.creditLimit: paise('credit_limit'),
          accounts.openingBalance: paise('opening_balance'),
        },
      ),
    );
    await m.alterTable(
      TableMigration(
        transactions,
        columnTransformer: {transactions.amount: paise('amount')},
        // Columns added after v15 do not exist in the old table yet.
        newColumns: [transactions.toAccountId],
      ),
    );
    await m.alterTable(
      TableMigration(
        budgets,
        columnTransformer: {budgets.limitAmount: paise('limit_amount')},
        newColumns: [budgets.carriedIn],
      ),
    );
    await m.alterTable(
      TableMigration(
        goals,
        columnTransformer: {
          goals.targetAmount: paise('target_amount'),
          goals.currentAmount: paise('current_amount'),
        },
      ),
    );
    await m.alterTable(
      TableMigration(
        investments,
        columnTransformer: {
          investments.purchasePrice: paise('purchase_price'),
          investments.currentPrice: paise('current_price'),
        },
        // Columns added after v15 do not exist in the old table yet.
        newColumns: [
          investments.kind,
          investments.principal,
          investments.monthlyAmount,
          investments.ratePercent,
          investments.startDate,
          investments.tenureMonths,
          investments.debitAccountId,
          investments.chitValue,
          investments.prizedMonth,
          investments.prizeAmount,
          investments.dividends,
          investments.schemeCode,
          investments.stepUpPercent,
        ],
      ),
    );
    await m.alterTable(
      TableMigration(
        loans,
        columnTransformer: {
          loans.loanAmount: paise('loan_amount'),
          loans.emiAmount: paise('emi_amount'),
        },
      ),
    );
    await m.alterTable(
      TableMigration(
        recurringRules,
        columnTransformer: {recurringRules.amount: paise('amount')},
      ),
    );
    await m.alterTable(
      TableMigration(
        monthlyIncome,
        columnTransformer: {monthlyIncome.salaryAmount: paise('salary_amount')},
      ),
    );
    await m.alterTable(
      TableMigration(
        netWorthSnapshots,
        columnTransformer: {
          netWorthSnapshots.assets: paise('assets'),
          netWorthSnapshots.liabilities: paise('liabilities'),
        },
      ),
    );
    await _createTransactionIndexes();
  }

  Future<void> _seedLocalSettings() async {
    await into(
      localSettings,
    ).insert(const LocalSettingsCompanion(id: Value(_singletonSettingsId)));
  }

  /// The one-row local settings record, created on first launch by
  /// [migration]'s onCreate/onUpgrade.
  Stream<LocalSettingsRow> watchLocalSettings() {
    return (select(
      localSettings,
    )..where((t) => t.id.equals(_singletonSettingsId))).watchSingle();
  }

  Future<LocalSettingsRow> _getSettings() {
    return (select(
      localSettings,
    )..where((t) => t.id.equals(_singletonSettingsId))).getSingle();
  }

  Future<void> setPro(bool isPro) async {
    await (update(localSettings)
          ..where((t) => t.id.equals(_singletonSettingsId)))
        .write(LocalSettingsCompanion(isPro: Value(isPro)));
  }

  Future<void> setThemeMode(String mode) async {
    await (update(localSettings)
          ..where((t) => t.id.equals(_singletonSettingsId)))
        .write(LocalSettingsCompanion(themeMode: Value(mode)));
  }

  /// Pass null to follow the device's system locale.
  Future<void> setLanguageCode(String? code) async {
    await (update(localSettings)
          ..where((t) => t.id.equals(_singletonSettingsId)))
        .write(LocalSettingsCompanion(languageCode: Value(code)));
  }

  /// How many SMS have been parsed-to-ledger this calendar month. Resets
  /// implicitly: a stored month that doesn't match the current one reads as
  /// zero without needing an explicit reset write.
  Future<int> smsParsesThisMonth() async {
    final settings = await _getSettings();
    if (settings.smsParseMonth != monthKeyOf(DateTime.now())) return 0;
    return settings.smsParseCount;
  }

  Future<void> recordSmsParsed() async {
    final settings = await _getSettings();
    final currentMonth = monthKeyOf(DateTime.now());
    final newCount = settings.smsParseMonth == currentMonth
        ? settings.smsParseCount + 1
        : 1;
    await (update(
      localSettings,
    )..where((t) => t.id.equals(_singletonSettingsId))).write(
      LocalSettingsCompanion(
        smsParseCount: Value(newCount),
        smsParseMonth: Value(currentMonth),
      ),
    );
  }

  /// Whether this phone holds anything the user entered: any account,
  /// transaction, budget, loan, goal, investment, custom category or
  /// monthly income row, deleted rows excluded. Decides whether to offer
  /// the guest-to-account upload after sign-in.
  Future<bool> hasUserData() async {
    Future<bool> any(
      TableInfo table, [
      String where = 'deleted_at IS NULL',
    ]) async {
      final rows = await customSelect(
        'SELECT 1 FROM ${table.actualTableName} WHERE $where LIMIT 1',
        readsFrom: {table},
      ).get();
      return rows.isNotEmpty;
    }

    return await any(accounts) ||
        await any(transactions) ||
        await any(budgets) ||
        await any(loans) ||
        await any(goals) ||
        await any(investments) ||
        await any(customCategories) ||
        await any(monthlyIncome, '1 = 1');
  }

  /// Data minimisation: the text of SMS already added or skipped is
  /// cleared 30 days after the message arrived. The row stays, so the
  /// message is never staged again. Returns how many were cleared.
  Future<int> forgetOldSmsText(DateTime now) {
    final cutoff = now.subtract(const Duration(days: 30));
    return (update(smsInbox)..where(
          (s) =>
              (s.isParsed.equals(true) | s.isSkipped.equals(true)) &
              s.date.isSmallerThanValue(cutoff) &
              s.messageBody.equals('').not(),
        ))
        .write(const SmsInboxCompanion(messageBody: Value('')));
  }

  /// Wipes every table, e.g. after a verified guest->cloud migration or a
  /// guest "start fresh" choice. Deletes children before parents so the
  /// accounts foreign key (ON DELETE RESTRICT) doesn't reject the parent
  /// deletes.
  Future<void> clearAllData() async {
    await transaction(() async {
      await delete(recurringRules).go();
      await delete(transactions).go();
      await delete(loans).go();
      await delete(investments).go();
      await delete(budgets).go();
      await delete(goals).go();
      await delete(netWorthSnapshots).go();
      await delete(monthlyIncome).go();
      await delete(customCategories).go();
      await delete(smsInbox).go();
      await delete(dailyBudgetLog).go();
      await delete(monthlyPlans).go();
      await delete(healthScores).go();
      await delete(accounts).go();
    });
  }
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final plaintextPath = p.join(dbFolder.path, 'finflow.db');
    final encryptedPath = p.join(dbFolder.path, 'finflow_enc.db');

    // Only SQLite3MultipleCiphers can encrypt. While Flutter 3.44 fails to
    // package it into the APK (see the note in pubspec.yaml), the app uses
    // plain SQLite from sqlite3_flutter_libs and keeps the plain database.
    final canEncrypt = await Isolate.run(() {
      final probe = sqlite3.openInMemory();
      try {
        return hasCipher(probe);
      } finally {
        probe.close();
      }
    });
    if (!canEncrypt) {
      return NativeDatabase.createInBackground(
        File(plaintextPath),
        setup: (raw) => raw.execute('PRAGMA busy_timeout = 5000;'),
      );
    }

    // Encrypt at rest (step 5.3). The key lives in the Android Keystore;
    // the old plain database is encrypted once, off the UI thread.
    final secret = await DatabaseKey.load();
    final key = secret.key;
    final prep = await Isolate.run(
      () => prepareEncryptedDatabase(
        plaintextPath: plaintextPath,
        encryptedPath: encryptedPath,
        key: key,
        keyIsNew: secret.isNew,
      ),
    );

    // The background job (WorkManager) opens the same file from another
    // isolate; wait briefly for a lock instead of failing.
    if (prep == EncryptionPrep.plaintextFallback) {
      // Encrypting failed this time; nothing is lost, retried next start.
      return NativeDatabase.createInBackground(
        File(plaintextPath),
        setup: (raw) => raw.execute('PRAGMA busy_timeout = 5000;'),
      );
    }
    return NativeDatabase.createInBackground(
      File(encryptedPath),
      setup: (raw) {
        assert(hasCipher(raw), 'sqlite3 hook source must be sqlite3mc');
        applyKey(raw, key);
        raw.execute('PRAGMA busy_timeout = 5000;');
      },
    );
  });
}
