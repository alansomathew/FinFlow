import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../database/app_database.dart';
import '../../../database/database_provider.dart';
import '../../../services/pro_tier_service.dart';
import '../../auth/data/auth_repository.dart';
import '../../transactions/data/transaction_repository.dart';
import '../domain/account_balance.dart';

const int kFreeAccountLimit = 3;

class AccountModel {
  final String id;
  final String name;
  final String type; // 'bank', 'credit_card', 'wallet', 'cash'

  /// Current balance. Read from [AccountsRepository.getAccounts] it is
  /// always [openingBalance] plus the account's transactions; when saving,
  /// it is the balance the user entered.
  final double balance;

  /// Balance before any transaction recorded in FinFlow.
  final double openingBalance;
  final double creditLimit;
  final String cardDueDate;
  final String colorHex;

  /// Last 4 digits of the card/account number, as they'd appear in a bank
  /// SMS alert -- lets SmsDuplicateDetector.resolveAccount match a parsed
  /// SMS to the exact account rather than guessing.
  final String cardLast4;

  AccountModel({
    required this.id,
    required this.name,
    required this.type,
    required this.balance,
    double? openingBalance,
    this.creditLimit = 0.0,
    this.cardDueDate = '',
    required this.colorHex,
    this.cardLast4 = '',
  }) : openingBalance = openingBalance ?? balance;

  AccountModel _copyWith({double? balance, double? openingBalance}) {
    return AccountModel(
      id: id,
      name: name,
      type: type,
      balance: balance ?? this.balance,
      openingBalance: openingBalance ?? this.openingBalance,
      creditLimit: creditLimit,
      cardDueDate: cardDueDate,
      colorHex: colorHex,
      cardLast4: cardLast4,
    );
  }

  AccountModel withBalance(double balance) => _copyWith(balance: balance);

  AccountModel withOpeningBalance(double openingBalance) =>
      _copyWith(openingBalance: openingBalance);

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'type': type,
      'balance': balance,
      'opening_balance': openingBalance,
      'credit_limit': creditLimit,
      'card_due_date': cardDueDate,
      'color_hex': colorHex,
      'card_last4': cardLast4,
    };
  }

  factory AccountModel.fromMap(Map<String, dynamic> map) {
    final balance = (map['balance'] as num?)?.toDouble() ?? 0.0;
    return AccountModel(
      id: map['id'] ?? '',
      name: map['name'] ?? '',
      type: map['type'] ?? 'bank',
      balance: balance,
      // Older cloud documents have no opening balance. Their 'balance' was
      // never changed by transactions (only the local copy was), so it is
      // the balance entered before them -- i.e. the opening balance.
      openingBalance: (map['opening_balance'] as num?)?.toDouble() ?? balance,
      creditLimit: (map['credit_limit'] as num?)?.toDouble() ?? 0.0,
      cardDueDate: map['card_due_date'] ?? '',
      colorHex: map['color_hex'] ?? '#1E1E1E',
      cardLast4: map['card_last4'] ?? '',
    );
  }

  factory AccountModel.fromRow(Account row) {
    return AccountModel(
      id: row.id,
      name: row.name,
      type: row.type,
      balance: row.balance,
      openingBalance: row.openingBalance,
      creditLimit: row.creditLimit,
      cardDueDate: row.cardDueDate ?? '',
      colorHex: row.colorHex,
      cardLast4: row.cardLast4 ?? '',
    );
  }

  AccountsCompanion toCompanion() {
    return AccountsCompanion(
      id: Value(id),
      name: Value(name),
      type: Value(type),
      balance: Value(balance),
      openingBalance: Value(openingBalance),
      creditLimit: Value(creditLimit),
      cardDueDate: Value(cardDueDate.isEmpty ? null : cardDueDate),
      colorHex: Value(colorHex),
      cardLast4: Value(cardLast4.isEmpty ? null : cardLast4),
      updatedAt: Value(DateTime.now()),
    );
  }

  // Value equality by id, not the default identity equality: every list
  // refresh (accountListProvider.refresh()) builds brand-new AccountModel
  // instances for the same underlying accounts, and several screens hold
  // a DropdownButtonFormField<AccountModel> whose selected value must
  // stay "==" to something in the (possibly rebuilt) items list or Flutter
  // throws "There should be exactly one item with [DropdownButton]'s
  // value" -- identity equality broke that the moment the provider
  // refreshed out from under an open dropdown.
  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is AccountModel && other.id == id);

  @override
  int get hashCode => id.hashCode;
}

class AccountsRepository {
  final Ref _ref;
  AccountsRepository(this._ref);

  AppDatabase get _db => _ref.read(appDatabaseProvider);

  /// Active accounts with their current balance: opening balance plus the
  /// net of every transaction on the account.
  Future<List<AccountModel>> getAccounts() async {
    final accounts = await _loadAccounts();
    final net = await _netChangeByAccount();
    return [
      for (final a in accounts)
        a.withBalance(a.openingBalance + (net[a.id] ?? 0)),
    ];
  }

  Future<Map<String, double>> _netChangeByAccount() async {
    final transactions = await _ref
        .read(transactionRepositoryProvider)
        .getTransactions();
    return netChangeByAccount(transactions);
  }

  Future<List<AccountModel>> _loadAccounts() async {
    final user = _ref.read(authProvider);
    if (user == null || user.isGuest) {
      return _getLocalAccounts();
    } else {
      try {
        final querySnapshot = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .collection('accounts')
            .get();
        // One account per id. Older documents may lack an 'id' field (or
        // repeat one); without this they all read as id '' and every
        // account dropdown asserts on duplicate values. The document id is
        // the account id everywhere FinFlow writes accounts.
        final byId = <String, AccountModel>{};
        for (final doc in querySnapshot.docs) {
          final data = doc.data();
          if (data['closed'] == true) continue;
          final storedId = data['id'];
          final id = storedId is String && storedId.isNotEmpty
              ? storedId
              : doc.id;
          if (byId.containsKey(id)) {
            debugPrint('Duplicate cloud account id $id; keeping one copy.');
          }
          byId[id] = AccountModel.fromMap({...data, 'id': id});
        }
        return byId.values.toList();
      } catch (e) {
        return _getLocalAccounts();
      }
    }
  }

  Future<List<AccountModel>> _getLocalAccounts() async {
    final rows = await (_db.select(
      _db.accounts,
    )..where((t) => t.deletedAt.isNull())).get();
    return rows.map(AccountModel.fromRow).toList();
  }

  Future<int> countAccounts() async => (await getAccounts()).length;

  /// Free tier is capped at [kFreeAccountLimit] accounts; Pro is unlimited.
  Future<bool> canAddAccount() async {
    final isPro = _ref.read(isProProvider).valueOrNull ?? false;
    if (isPro) return true;
    return (await countAccounts()) < kFreeAccountLimit;
  }

  /// Saves a new or edited account. [AccountModel.balance] is the current
  /// balance the user entered; it is stored as an opening balance so that
  /// opening + existing transactions shows exactly that figure.
  Future<void> addAccount(AccountModel entered) async {
    final net = (await _netChangeByAccount())[entered.id] ?? 0;
    final account = entered.withOpeningBalance(entered.balance - net);
    final user = _ref.read(authProvider);
    if (user == null || user.isGuest) {
      await _upsertLocal(account);
    } else {
      try {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .collection('accounts')
            .doc(account.id)
            .set(account.toMap());
        await _upsertLocal(account);
      } catch (e) {
        await _upsertLocal(account);
      }
    }
  }

  Future<void> _upsertLocal(AccountModel account) async {
    await _db.into(_db.accounts).insertOnConflictUpdate(account.toCompanion());
  }

  /// Soft-deletes ("closes") an account rather than physically removing the
  /// row -- the FK from transactions/loans to accounts is ON DELETE RESTRICT,
  /// so a hard delete would be rejected the moment any history references
  /// this account (which it almost always does). Closing instead just hides
  /// the account from active lists/pickers while its historical
  /// transactions keep resolving normally.
  Future<void> closeAccount(String id) async {
    final user = _ref.read(authProvider);
    if (user == null || user.isGuest) {
      await _closeLocal(id);
    } else {
      try {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .collection('accounts')
            .doc(id)
            .set({'closed': true}, SetOptions(merge: true));
        await _closeLocal(id);
      } catch (e) {
        await _closeLocal(id);
      }
    }
  }

  Future<void> _closeLocal(String id) async {
    await (_db.update(_db.accounts)..where((t) => t.id.equals(id))).write(
      AccountsCompanion(deletedAt: Value(DateTime.now())),
    );
  }
}

final accountsRepositoryProvider = Provider<AccountsRepository>((ref) {
  return AccountsRepository(ref);
});

class AccountListNotifier
    extends StateNotifier<AsyncValue<List<AccountModel>>> {
  final AccountsRepository _repo;
  AccountListNotifier(this._repo) : super(const AsyncValue.loading()) {
    refresh();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    try {
      final list = await _repo.getAccounts();
      state = AsyncValue.data(list);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
    }
  }

  Future<void> add(AccountModel account) async {
    await _repo.addAccount(account);
    await refresh();
  }

  Future<void> close(String id) async {
    await _repo.closeAccount(id);
    await refresh();
  }
}

final accountListProvider =
    StateNotifierProvider<AccountListNotifier, AsyncValue<List<AccountModel>>>((
      ref,
    ) {
      final repo = ref.watch(accountsRepositoryProvider);
      return AccountListNotifier(repo);
    });
