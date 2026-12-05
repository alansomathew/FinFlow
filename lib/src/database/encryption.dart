import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// Encryption of the on-device database (SQLite3MultipleCiphers, enabled
/// through the `sqlite3` build hook in pubspec.yaml). Plain Dart, no
/// Flutter: runs in a background isolate and in unit tests.

String _sqlString(String s) => "'${s.replaceAll("'", "''")}'";

/// Whether this SQLite build can encrypt (only SQLite3MultipleCiphers
/// knows `PRAGMA cipher`). False means the build hook isn't applied.
bool hasCipher(Database db) => db.select('PRAGMA cipher;').isNotEmpty;

/// Unlocks [db] with [key]. Throws at once ("file is not a database") on a
/// wrong key, rather than on the first real query.
void applyKey(Database db, String key) {
  db.execute('PRAGMA key = ${_sqlString(key)};');
  db.select('SELECT count(*) FROM sqlite_master;');
}

/// What [prepareEncryptedDatabase] did.
enum EncryptionPrep {
  /// The encrypted file is ready (or will be created empty).
  ready,

  /// An existing plain database was copied into the encrypted file.
  migrated,

  /// An encrypted file the current key can't open was removed (the key
  /// was lost, e.g. a backup restored onto a new phone). Signed-in users
  /// get their data back from the cloud.
  discardedUnreadable,

  /// Encrypting the plain database failed: keep using it unencrypted for
  /// now and try again on the next start. Nothing is lost.
  plaintextFallback,
}

void _deleteDb(String path) {
  for (final suffix in const ['', '-wal', '-shm', '-journal']) {
    final f = File('$path$suffix');
    if (f.existsSync()) f.deleteSync();
  }
}

/// Makes sure [encryptedPath] holds the app's data, encrypted with [key],
/// before drift opens it:
///
/// 1. When [keyIsNew] and an encrypted file exists, that file was
///    encrypted with a key we no longer have: it's removed.
/// 2. When the old plain database at [plaintextPath] exists and the
///    encrypted one doesn't, the plain one is copied (`VACUUM INTO`),
///    the copy encrypted (`PRAGMA rekey`) and moved into place, and the
///    plain file deleted. Runs once.
///
/// Never throws for a failed migration: returns
/// [EncryptionPrep.plaintextFallback] and leaves the plain file as it was.
EncryptionPrep prepareEncryptedDatabase({
  required String plaintextPath,
  required String encryptedPath,
  required String key,
  required bool keyIsNew,
}) {
  var result = EncryptionPrep.ready;
  if (keyIsNew && File(encryptedPath).existsSync()) {
    _deleteDb(encryptedPath);
    result = EncryptionPrep.discardedUnreadable;
  }

  if (!File(plaintextPath).existsSync() || File(encryptedPath).existsSync()) {
    return result;
  }

  final tmp = '$encryptedPath.tmp';
  try {
    _deleteDb(tmp);
    final plain = sqlite3.open(plaintextPath);
    try {
      plain.execute('VACUUM INTO ${_sqlString(tmp)};');
    } finally {
      plain.close();
    }

    final copy = sqlite3.open(tmp);
    try {
      if (!hasCipher(copy)) {
        throw StateError('SQLite build has no encryption support');
      }
      copy.execute('PRAGMA rekey = ${_sqlString(key)};');
    } finally {
      copy.close();
    }

    // Check the copy opens with the key before giving up the original.
    final check = sqlite3.open(tmp);
    try {
      applyKey(check, key);
    } finally {
      check.close();
    }

    File(tmp).renameSync(encryptedPath);
    _deleteDb(plaintextPath);
    return EncryptionPrep.migrated;
  } catch (_) {
    _deleteDb(tmp);
    return EncryptionPrep.plaintextFallback;
  }
}
