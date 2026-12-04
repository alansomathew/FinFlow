import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/clear_data_service.dart';
import '../../../database/database_provider.dart';
import '../../auth/data/auth_repository.dart';

/// How deleting an account went.
enum AccountDeletionResult {
  /// Data and sign-in account are gone; the user is signed out.
  deleted,

  /// Cloud data couldn't be deleted (usually offline); nothing changed.
  cloudFailed,

  /// Data is deleted, but Firebase needs a fresh sign-in before it will
  /// delete the sign-in account itself. The user is signed out.
  needsRecentSignIn,

  /// Data is deleted, but the sign-in account couldn't be (another
  /// Firebase error). The user is signed out.
  accountFailed,

  /// Not signed in with an account (guests use Clear All Data).
  notSignedIn,
}

/// Deletes the signed-in user's data (cloud, then phone) and their
/// Firebase account, then signs out. Data goes first because once the
/// sign-in account is deleted, the security rules no longer let the app
/// delete that user's documents.
Future<AccountDeletionResult> deleteAccount(WidgetRef ref) async {
  final user = ref.read(authProvider);
  final fbUser = fb_auth.FirebaseAuth.instance.currentUser;
  if (user == null || user.isGuest || fbUser == null) {
    return AccountDeletionResult.notSignedIn;
  }

  final cleared = await ClearDataService.clearAll(
    uid: user.uid,
    db: ref.read(appDatabaseProvider),
  );
  if (cleared == ClearDataResult.failed) {
    return AccountDeletionResult.cloudFailed;
  }

  var result = AccountDeletionResult.deleted;
  try {
    await fbUser.delete();
  } on fb_auth.FirebaseAuthException catch (e) {
    debugPrint('Account delete: ${e.code}');
    result = e.code == 'requires-recent-login'
        ? AccountDeletionResult.needsRecentSignIn
        : AccountDeletionResult.accountFailed;
  }
  await ref.read(authProvider.notifier).signOut();
  return result;
}
