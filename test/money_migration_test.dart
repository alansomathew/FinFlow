import 'package:drift/native.dart';
import 'package:finflow/src/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

/// The schema as it shipped at v13 (money as REAL rupees, no opening
/// balance), written by hand so the v14 + v15 upgrades run for real.
const _v13Schema = [
  '''CREATE TABLE accounts (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL,
    type TEXT NOT NULL, balance REAL NOT NULL,
    credit_limit REAL NOT NULL DEFAULT 0.0, card_due_date TEXT,
    color_hex TEXT NOT NULL, currency TEXT NOT NULL DEFAULT 'INR',
    card_last4 TEXT, owner_uids TEXT, created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL, deleted_at INTEGER)''',
  '''CREATE TABLE transactions (id TEXT NOT NULL PRIMARY KEY,
    amount REAL NOT NULL, category TEXT NOT NULL, bucket TEXT NOT NULL,
    account_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE RESTRICT,
    date INTEGER NOT NULL, note TEXT, payee TEXT NOT NULL,
    is_recurring INTEGER NOT NULL DEFAULT 0, ref_id TEXT,
    currency TEXT NOT NULL DEFAULT 'INR', created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL, deleted_at INTEGER)''',
  '''CREATE TABLE budgets (category TEXT NOT NULL, month_year TEXT NOT NULL,
    limit_amount REAL NOT NULL, currency TEXT NOT NULL DEFAULT 'INR',
    rollover_enabled INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL, deleted_at INTEGER,
    PRIMARY KEY (category, month_year))''',
  '''CREATE TABLE loans (id TEXT NOT NULL PRIMARY KEY,
    lender_name TEXT NOT NULL, loan_amount REAL NOT NULL,
    interest_rate REAL NOT NULL, tenure_months INTEGER NOT NULL,
    start_date TEXT NOT NULL, emi_amount REAL NOT NULL,
    debit_account_id TEXT NOT NULL REFERENCES accounts (id)
      ON DELETE RESTRICT,
    currency TEXT NOT NULL DEFAULT 'INR',
    is_card_emi INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL, deleted_at INTEGER)''',
  '''CREATE TABLE investments (id TEXT NOT NULL PRIMARY KEY,
    type TEXT NOT NULL, name TEXT NOT NULL, units_quantity REAL NOT NULL,
    purchase_price REAL NOT NULL, current_price REAL NOT NULL,
    date_purchased TEXT NOT NULL, currency TEXT NOT NULL DEFAULT 'INR',
    created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
    deleted_at INTEGER)''',
  '''CREATE TABLE sms_inbox (id TEXT NOT NULL PRIMARY KEY,
    message_body TEXT NOT NULL, sender TEXT NOT NULL, date INTEGER NOT NULL,
    is_parsed INTEGER NOT NULL DEFAULT 0,
    is_skipped INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL, deleted_at INTEGER)''',
  '''CREATE TABLE local_settings (id INTEGER NOT NULL PRIMARY KEY,
    is_pro INTEGER NOT NULL DEFAULT 0,
    sms_parse_count INTEGER NOT NULL DEFAULT 0, sms_parse_month TEXT,
    theme_mode TEXT NOT NULL DEFAULT 'dark', language_code TEXT)''',
  '''CREATE TABLE recurring_rules (id TEXT NOT NULL PRIMARY KEY,
    amount REAL NOT NULL, category TEXT NOT NULL, bucket TEXT NOT NULL,
    account_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE RESTRICT,
    payee TEXT NOT NULL, note TEXT, frequency TEXT NOT NULL,
    next_due_date INTEGER NOT NULL, is_active INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)''',
  '''CREATE TABLE goals (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL,
    target_amount REAL NOT NULL, current_amount REAL NOT NULL DEFAULT 0.0,
    target_date INTEGER, icon TEXT NOT NULL DEFAULT '🎯',
    color_hex TEXT NOT NULL DEFAULT '#6366F1',
    linked_account_id TEXT REFERENCES accounts (id) ON DELETE SET NULL,
    currency TEXT NOT NULL DEFAULT 'INR', created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL, deleted_at INTEGER)''',
  '''CREATE TABLE net_worth_snapshots (date TEXT NOT NULL PRIMARY KEY,
    assets REAL NOT NULL, liabilities REAL NOT NULL,
    created_at INTEGER NOT NULL)''',
  '''CREATE TABLE monthly_income (month_year TEXT NOT NULL PRIMARY KEY,
    salary_amount REAL NOT NULL, created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL)''',
  '''CREATE TABLE custom_categories (id TEXT NOT NULL PRIMARY KEY,
    name TEXT NOT NULL, icon TEXT NOT NULL, color_hex TEXT NOT NULL,
    bucket TEXT NOT NULL, created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL, deleted_at INTEGER)''',
  'CREATE INDEX idx_transactions_account_date '
      'ON transactions (account_id, date)',
  'CREATE INDEX idx_transactions_category ON transactions (category)',
];

/// Builds a v13 database. [execute] runs one SQL statement on the raw
/// connection before Drift opens it.
void _seedV13(void Function(String sql) execute) {
  for (final sql in _v13Schema) {
    execute(sql);
  }
  const now = 1764547200; // 2025-12-01, seconds
  execute('INSERT INTO local_settings (id) VALUES (0)');
  // Stored balance 1234.56 already includes the two transactions below.
  execute(
    "INSERT INTO accounts (id, name, type, balance, credit_limit, color_hex, "
    "created_at, updated_at) VALUES "
    "('acc1', 'HDFC', 'bank', 1234.56, 50000.0, '#000000', $now, $now)",
  );
  execute(
    "INSERT INTO transactions (id, amount, category, bucket, account_id, "
    "date, payee, created_at, updated_at) VALUES "
    "('t1', 200.1, 'Groceries', 'needs', 'acc1', $now, 'Store', $now, $now), "
    "('t2', 0.3, 'Salary', 'income', 'acc1', $now, 'Employer', $now, $now)",
  );
  execute(
    "INSERT INTO budgets (category, month_year, limit_amount, created_at, "
    "updated_at) VALUES ('Groceries', '2025-12', 4999.99, $now, $now)",
  );
  execute(
    "INSERT INTO loans (id, lender_name, loan_amount, interest_rate, "
    "tenure_months, start_date, emi_amount, debit_account_id, created_at, "
    "updated_at) VALUES ('l1', 'SBI', 500000.0, 8.5, 60, '2025-01-01', "
    "10258.27, 'acc1', $now, $now)",
  );
  execute('PRAGMA user_version = 13');
}

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(
      NativeDatabase.memory(setup: (rawDb) => _seedV13(rawDb.execute)),
    );
  });

  tearDown(() => db.close());

  test('v13 -> v15 keeps every amount, now stored as paise', () async {
    final account = await db.select(db.accounts).getSingle();
    expect(account.balance, 1234.56);
    expect(account.creditLimit, 50000.0);
    // 1234.56 - (0.30 - 200.10)
    expect(account.openingBalance, 1434.36);

    final amounts = await db.select(db.transactions).get();
    expect(amounts.map((t) => t.amount), unorderedEquals([200.1, 0.3]));

    final budget = await db.select(db.budgets).getSingle();
    expect(budget.limitAmount, 4999.99);

    final loan = await db.select(db.loans).getSingle();
    expect(loan.loanAmount, 500000.0);
    expect(loan.emiAmount, 10258.27);
    expect(loan.interestRate, 8.5);
  });

  test('money columns hold whole paise on disk', () async {
    final row = await db
        .customSelect(
          'SELECT balance, opening_balance, typeof(balance) AS kind '
          'FROM accounts',
        )
        .getSingle();
    expect(row.read<int>('balance'), 123456);
    expect(row.read<int>('opening_balance'), 143436);
    expect(row.read<String>('kind'), 'integer');
  });

  test('transaction indexes survive the table rebuild', () async {
    final rows = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND tbl_name = 'transactions' AND name LIKE 'idx_%'",
        )
        .get();
    expect(
      rows.map((r) => r.read<String>('name')),
      unorderedEquals([
        'idx_transactions_account_date',
        'idx_transactions_category',
        'idx_transactions_date',
      ]),
    );
  });

  test('v16 transfers column exists after upgrading from v13', () async {
    final columns = await db
        .customSelect('PRAGMA table_info(transactions)')
        .get();
    expect(
      columns.map((c) => c.read<String>('name')),
      contains('to_account_id'),
    );
    final rows = await db.select(db.transactions).get();
    expect(rows.every((t) => t.toAccountId == null), isTrue);
  });

  test('foreign keys still hold after the rebuild', () async {
    final problems = await db.customSelect('PRAGMA foreign_key_check').get();
    expect(problems, isEmpty);
  });

  test('new writes round to the paisa', () async {
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            id: 't3',
            amount: 0.1 + 0.2,
            category: 'Shopping',
            bucket: 'wants',
            accountId: 'acc1',
            date: DateTime(2026, 12, 5),
            payee: 'Shop',
          ),
        );
    final row = await (db.select(
      db.transactions,
    )..where((t) => t.id.equals('t3'))).getSingle();
    expect(row.amount, 0.3);
  });
}
