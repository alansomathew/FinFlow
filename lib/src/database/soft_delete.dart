// Soft deletes: a deleted item stays stored with a deleted marker instead
// of being erased, so the sync layer (plan step 1.4) can tell other
// devices about the delete. Locally that marker is the `deletedAt` column;
// in Firestore it is the fields below.

/// Fields merged into a Firestore document to mark it deleted.
Map<String, Object> softDeleteFields() {
  final now = DateTime.now().toIso8601String();
  return {'deleted': true, 'deleted_at': now, 'updated_at': now};
}

/// False for a Firestore document that has been soft-deleted.
bool isLiveDocument(Map<String, dynamic> data) => data['deleted'] != true;
