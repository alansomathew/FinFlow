import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/soft_delete.dart';
import '../features/auth/data/auth_repository.dart';

/// Sends a signed-in user's changes to Firestore without the app waiting.
///
/// The phone database is the source of truth: repositories save there
/// first, then hand the same change to this writer. Firestore's SDK keeps
/// every pending write on disk and retries it until the server accepts it,
/// including after the app restarts, so a save never blocks on the
/// network. Writes the server rejects (for example by security rules) are
/// logged; the local copy is kept.
class CloudWriter {
  CloudWriter(this.uid, {this.firestore});

  final String uid;

  /// Firestore to use; defaults to the app's instance (tests pass a fake).
  final FirebaseFirestore? firestore;

  FirebaseFirestore get _fs => firestore ?? FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _doc(String collection, String id) {
    return _fs.collection('users').doc(uid).collection(collection).doc(id);
  }

  /// Creates or replaces `users/{uid}/{collection}/{id}`. With [merge],
  /// only the given fields change.
  void set(
    String collection,
    String id,
    Map<String, dynamic> data, {
    bool merge = false,
  }) {
    final write = _doc(collection, id).set(data, SetOptions(merge: merge));
    unawaited(
      write.catchError((Object error) {
        debugPrint('Cloud write to $collection/$id failed: $error');
      }),
    );
  }

  /// Marks a document deleted (soft delete) so other devices hide it too.
  void markDeleted(String collection, String id) {
    set(collection, id, softDeleteFields(), merge: true);
  }
}

/// The writer for the signed-in user, or null for a guest, whose data
/// stays on the phone only.
final cloudWriterProvider = Provider<CloudWriter?>((ref) {
  final user = ref.watch(authProvider);
  if (user == null || user.isGuest) return null;
  return CloudWriter(user.uid);
});

/// Whether this phone has saves the server hasn't confirmed yet, waiting
/// up to [wait] for them to go through first. Used before sign-out, which
/// would otherwise drop them: once signed out, the queued writes are no
/// longer allowed and Firestore discards them.
Future<bool> hasUnsyncedCloudWrites({
  Duration wait = const Duration(seconds: 5),
  FirebaseFirestore? firestore,
}) async {
  try {
    await (firestore ?? FirebaseFirestore.instance)
        .waitForPendingWrites()
        .timeout(wait);
    return false;
  } on TimeoutException {
    return true;
  }
}
