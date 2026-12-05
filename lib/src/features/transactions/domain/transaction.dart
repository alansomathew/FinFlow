import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import '../../../database/app_database.dart';

enum BudgetBucket {
  needs,
  wants,
  savings,
  income,

  /// Money moved between two of the user's own accounts (a card bill
  /// payment, a wallet top-up, a cash withdrawal). Neither income nor
  /// spending: every income, spending and budget total skips it.
  transfer;

  String get displayName {
    switch (this) {
      case BudgetBucket.needs:
        return 'Needs';
      case BudgetBucket.wants:
        return 'Wants';
      case BudgetBucket.savings:
        return 'Savings';
      case BudgetBucket.income:
        return 'Income';
      case BudgetBucket.transfer:
        return 'Transfer';
    }
  }

  Color get color {
    switch (this) {
      case BudgetBucket.needs:
        return const Color(0xFF1A56DB); // Blue
      case BudgetBucket.wants:
        return const Color(0xFFD97706); // Amber
      case BudgetBucket.savings:
        return const Color(0xFF059669); // Green
      case BudgetBucket.income:
        return const Color(0xFF9333EA); // Purple for Income
      case BudgetBucket.transfer:
        return const Color(0xFF6B7280); // Grey: not income or spending
    }
  }
}

class TransactionCategory {
  final String name;
  final String icon;
  final BudgetBucket bucket;

  /// Set only for user-created custom categories (see
  /// `CustomCategoryModel.toTransactionCategory()`); null for every preset,
  /// which fall back to [bucket]'s fixed color via [displayColor].
  final String? colorHex;

  /// A fixed commitment (rent, EMI, bills, fees, subscriptions): already
  /// scheduled and not cut day to day, so it is left out of the daily
  /// spending limit.
  final bool isFixed;

  const TransactionCategory({
    required this.name,
    required this.icon,
    required this.bucket,
    this.colorHex,
    this.isFixed = false,
  });

  /// Counts towards the daily spending limit: Wants, plus Needs that
  /// aren't fixed commitments (groceries, transport, healthcare).
  bool get isFlexibleSpending =>
      !isFixed &&
      (bucket == BudgetBucket.wants || bucket == BudgetBucket.needs);

  /// The color to render this category with: its own custom color if it
  /// has one, otherwise its bucket's fixed color.
  Color get displayColor {
    final hex = colorHex;
    if (hex == null) return bucket.color;
    return Color(int.parse(hex.substring(1), radix: 16) + 0xFF000000);
  }

  static const List<TransactionCategory> presets = [
    // Needs
    TransactionCategory(
      name: 'Rent',
      icon: '🏠',
      bucket: BudgetBucket.needs,
      isFixed: true,
    ),
    TransactionCategory(
      name: 'Groceries',
      icon: '🛒',
      bucket: BudgetBucket.needs,
    ),
    TransactionCategory(
      name: 'Utilities',
      icon: '⚡',
      bucket: BudgetBucket.needs,
      isFixed: true,
    ),
    TransactionCategory(
      name: 'EMI',
      icon: '💳',
      bucket: BudgetBucket.needs,
      isFixed: true,
    ),
    TransactionCategory(
      name: 'Insurance',
      icon: '🛡️',
      bucket: BudgetBucket.needs,
      isFixed: true,
    ),
    TransactionCategory(
      name: 'Transport',
      icon: '🚗',
      bucket: BudgetBucket.needs,
    ),
    TransactionCategory(
      name: 'Education',
      icon: '🎓',
      bucket: BudgetBucket.needs,
      isFixed: true,
    ),
    TransactionCategory(
      name: 'Healthcare',
      icon: '🏥',
      bucket: BudgetBucket.needs,
    ),

    // Wants
    TransactionCategory(
      name: 'Dining Out',
      icon: '🍔',
      bucket: BudgetBucket.wants,
    ),
    TransactionCategory(
      name: 'Shopping',
      icon: '🛍️',
      bucket: BudgetBucket.wants,
    ),
    TransactionCategory(
      name: 'Entertainment',
      icon: '🎬',
      bucket: BudgetBucket.wants,
    ),
    TransactionCategory(
      name: 'Subscriptions',
      icon: '📺',
      bucket: BudgetBucket.wants,
      isFixed: true,
    ),
    TransactionCategory(name: 'Travel', icon: '✈️', bucket: BudgetBucket.wants),
    TransactionCategory(
      name: 'Personal Care',
      icon: '🧴',
      bucket: BudgetBucket.wants,
    ),
    TransactionCategory(
      name: 'Hobbies',
      icon: '🎨',
      bucket: BudgetBucket.wants,
    ),

    // Savings
    TransactionCategory(name: 'SIP', icon: '📈', bucket: BudgetBucket.savings),
    TransactionCategory(
      name: 'Stocks',
      icon: '📊',
      bucket: BudgetBucket.savings,
    ),
    TransactionCategory(
      name: 'Savings Goals',
      icon: '🎯',
      bucket: BudgetBucket.savings,
    ),
    TransactionCategory(name: 'Gold', icon: '🪙', bucket: BudgetBucket.savings),
    TransactionCategory(
      name: 'Emergency Fund',
      icon: '🚨',
      bucket: BudgetBucket.savings,
    ),
    TransactionCategory(
      name: 'FD / RD',
      icon: '🔒',
      bucket: BudgetBucket.savings,
    ),
    TransactionCategory(
      name: 'Chit Fund',
      icon: '🤝',
      bucket: BudgetBucket.savings,
    ),

    // Income
    TransactionCategory(
      name: 'Salary',
      icon: '💰',
      bucket: BudgetBucket.income,
    ),
    TransactionCategory(
      name: 'Freelance',
      icon: '💻',
      bucket: BudgetBucket.income,
    ),
    TransactionCategory(
      name: 'Investments Return',
      icon: '💵',
      bucket: BudgetBucket.income,
    ),
    TransactionCategory(
      name: 'Other Income',
      icon: '🏷️',
      bucket: BudgetBucket.income,
    ),
  ];

  // User-created custom categories, kept in sync by CustomCategoryListNotifier
  // whenever its data loads or changes. getByName is called by name alone
  // from screens all over the app (budget cards, transaction rows, SMS
  // pickers) with no Riverpod access at the call site, so rather than
  // rewiring every one of those to read a provider, this small mutable
  // cache lets all of them resolve a custom category correctly for free
  // the moment one exists.
  static Map<String, TransactionCategory> _customByName = {};

  static void updateCustomRegistry(List<TransactionCategory> custom) {
    _customByName = {for (final c in custom) c.name.toLowerCase(): c};
  }

  /// The user's own categories (as last loaded), for pickers.
  static List<TransactionCategory> get custom => _customByName.values.toList();

  /// Every category a transaction or budget can use: presets, then the
  /// user's own.
  static List<TransactionCategory> get all => [...presets, ...custom];

  /// Category of a general transfer between two accounts. Deliberately
  /// not in [presets], so it never appears in budget or category pickers.
  static const transfer = TransactionCategory(
    name: 'Transfer',
    icon: '🔁',
    bucket: BudgetBucket.transfer,
  );

  /// Category of a transfer that pays a credit card bill.
  static const cardPayment = TransactionCategory(
    name: 'Card Payment',
    icon: '💳',
    bucket: BudgetBucket.transfer,
  );

  static TransactionCategory getByName(String name) {
    for (final cat in presets) {
      if (cat.name.toLowerCase() == name.toLowerCase()) return cat;
    }
    for (final cat in const [transfer, cardPayment]) {
      if (cat.name.toLowerCase() == name.toLowerCase()) return cat;
    }
    final custom = _customByName[name.toLowerCase()];
    if (custom != null) return custom;
    return TransactionCategory(
      name: name,
      icon: '📝',
      bucket: BudgetBucket.wants,
    );
  }

  // Value equality by name, not the default identity equality -- a
  // dropdown holding a TransactionCategory as its selected value must find
  // an "==" match in its items list, and getByName()'s fallback path
  // creates a brand-new instance every call for an unrecognized name, so
  // relying on identity would only work by the accident of the presets
  // list happening to be a stable singleton (which it is, but only for
  // known names).
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TransactionCategory && other.name == name);

  @override
  int get hashCode => name.hashCode;
}

class TransactionModel {
  final String id;
  final double amount;
  final String category;
  final BudgetBucket bucket;
  final String accountId;
  final DateTime date;
  final String note;
  final String payee;
  final bool isRecurring;
  final String refId;

  /// For transfers only: the account the money moved to. [accountId] is
  /// the account it moved from.
  final String? toAccountId;

  TransactionModel({
    required this.id,
    required this.amount,
    required this.category,
    required this.bucket,
    required this.accountId,
    required this.date,
    this.note = '',
    required this.payee,
    this.isRecurring = false,
    this.refId = '',
    this.toAccountId,
  });

  bool get isTransfer => bucket == BudgetBucket.transfer;

  /// Counts towards spending: needs, wants or savings. Income and
  /// transfers do not.
  bool get isSpending =>
      bucket == BudgetBucket.needs ||
      bucket == BudgetBucket.wants ||
      bucket == BudgetBucket.savings;

  /// Sign shown in lists that are not about one account: '+' for income,
  /// '' for transfers, '-' for spending.
  String get amountSign {
    if (isTransfer) return '';
    return bucket == BudgetBucket.income ? '+' : '-';
  }

  /// This transaction's effect on the balance of account [id]: positive
  /// when it adds money to that account, negative when it takes money out,
  /// 0 when it does not touch the account.
  double effectOn(String id) {
    if (isTransfer) {
      var effect = 0.0;
      if (accountId == id) effect -= amount;
      if (toAccountId == id) effect += amount;
      return effect;
    }
    if (accountId != id) return 0;
    return bucket == BudgetBucket.income ? amount : -amount;
  }

  /// True when this transaction moves money in or out of account [id].
  bool touches(String id) => accountId == id || toAccountId == id;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'amount': amount,
      'category': category,
      'bucket': bucket.name,
      'account_id': accountId,
      'date': date.toIso8601String(),
      'note': note,
      'payee': payee,
      'is_recurring': isRecurring ? 1 : 0,
      'ref_id': refId,
      'to_account_id': toAccountId,
    };
  }

  factory TransactionModel.fromMap(Map<String, dynamic> map) {
    return TransactionModel(
      id: map['id'] ?? '',
      amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
      category: map['category'] ?? 'Other',
      bucket: BudgetBucket.values.firstWhere(
        (b) => b.name == map['bucket'],
        orElse: () => BudgetBucket.wants,
      ),
      accountId: map['account_id'] ?? '',
      date: DateTime.parse(map['date'] ?? DateTime.now().toIso8601String()),
      note: map['note'] ?? '',
      payee: map['payee'] ?? '',
      isRecurring: map['is_recurring'] == 1,
      refId: map['ref_id'] ?? '',
      toAccountId: map['to_account_id'] as String?,
    );
  }

  factory TransactionModel.fromRow(Transaction row) {
    return TransactionModel(
      id: row.id,
      amount: row.amount,
      category: row.category,
      bucket: BudgetBucket.values.firstWhere(
        (b) => b.name == row.bucket,
        orElse: () => BudgetBucket.wants,
      ),
      accountId: row.accountId,
      date: row.date,
      note: row.note ?? '',
      payee: row.payee,
      isRecurring: row.isRecurring,
      refId: row.refId ?? '',
      toAccountId: row.toAccountId,
    );
  }

  TransactionsCompanion toCompanion() {
    return TransactionsCompanion(
      id: Value(id),
      amount: Value(amount),
      category: Value(category),
      bucket: Value(bucket.name),
      accountId: Value(accountId),
      date: Value(date),
      note: Value(note.isEmpty ? null : note),
      payee: Value(payee),
      isRecurring: Value(isRecurring),
      refId: Value(refId.isEmpty ? null : refId),
      toAccountId: Value(toAccountId),
      // Saving an item always makes it live again.
      deletedAt: const Value(null),
      updatedAt: Value(DateTime.now()),
    );
  }
}
