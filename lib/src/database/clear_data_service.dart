import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../sync/cloud_sync.dart';
import 'app_database.dart';

/// Result of a "Clear All Data" attempt.
enum ClearDataResult { success, failed }

/// Every per-user Firestore collection to wipe: all synced collections plus
/// `profile` (written directly, not synced) and `sms_inbox`, which older
/// app versions uploaded and nothing writes now.
const _collectionsToWipe = [...syncedCollections, 'profile', 'sms_inbox'];

class ClearDataService {
  /// Deletes every collection under `users/{uid}` (skipped for guests, who
  /// have no cloud copy), then wipes the phone database.
  ///
  /// The cloud goes first, and a cloud failure stops everything: if the
  /// phone were wiped while cloud data stayed, CloudSync would copy it all
  /// straight back and "Clear All Data" would look like it did nothing.
  /// Cloud documents are listed from the server, not the offline cache, so
  /// offline this fails cleanly instead of deleting only what's cached.
  static Future<ClearDataResult> clearAll({
    required String? uid,
    required AppDatabase db,
    FirebaseFirestore? firestore,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (uid != null) {
      try {
        final fs = firestore ?? FirebaseFirestore.instance;
        for (final collection in _collectionsToWipe) {
          final snapshot = await fs
              .collection('users')
              .doc(uid)
              .collection(collection)
              .get(const GetOptions(source: Source.server))
              .timeout(timeout);
          if (snapshot.docs.isEmpty) continue;
          // Firestore batches cap at 500 writes.
          for (var i = 0; i < snapshot.docs.length; i += 400) {
            final batch = fs.batch();
            for (final doc in snapshot.docs.skip(i).take(400)) {
              batch.delete(doc.reference);
            }
            await batch.commit().timeout(timeout);
          }
        }
      } catch (e) {
        debugPrint('Clear All Data: cloud wipe failed, local left intact: $e');
        return ClearDataResult.failed;
      }
    }

    await db.clearAllData();
    return ClearDataResult.success;
  }
}
