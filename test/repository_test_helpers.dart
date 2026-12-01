import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/database/database_provider.dart';
import 'package:finflow/src/features/accounts/data/accounts_repository.dart';
import 'package:finflow/src/features/auth/data/auth_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A guest user, so repositories take their local-only (Drift) path.
final testGuest = UserProfile(
  uid: 'guest',
  email: '',
  displayName: 'Guest',
  photoUrl: '',
  isGuest: true,
);

/// A ProviderContainer wired to an in-memory database and a fixed user,
/// with no Firebase or platform channels involved.
ProviderContainer makeTestContainer(AppDatabase db, {UserProfile? user}) {
  return ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      authProvider.overrideWith((ref) => AuthNotifier.test(user ?? testGuest)),
    ],
  );
}

AppDatabase makeTestDatabase() =>
    AppDatabase.forTesting(NativeDatabase.memory());

/// Inserts an account with no transactions, so its opening balance and
/// current balance are both [balance].
Future<void> insertTestAccount(
  AppDatabase db, {
  required String id,
  required double balance,
}) {
  return db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          id: id,
          name: 'Account $id',
          type: 'bank',
          balance: balance,
          openingBalance: Value(balance),
          colorHex: '#000000',
        ),
      );
}

/// The balance the app shows: opening balance plus transactions.
Future<double> balanceOf(ProviderContainer container, String id) async {
  final accounts = await container
      .read(accountsRepositoryProvider)
      .getAccounts();
  return accounts.singleWhere((a) => a.id == id).balance;
}
