import 'dart:io';

import 'package:finflow/src/database/encryption.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

/// Whether this SQLite build can encrypt (SQLite3MultipleCiphers through
/// the sqlite3 build hook). Off while step 5.3 waits for a Flutter fix.
bool _cipherAvailable() {
  final db = sqlite3.openInMemory();
  try {
    return hasCipher(db);
  } finally {
    db.close();
  }
}

void main() {
  final skip = _cipherAvailable()
      ? null
      : 'SQLite3MultipleCiphers not enabled (pubspec hook off, step 5.3)';
  late Directory dir;
  late String plain;
  late String enc;
  const key = 'a1b2c3d4';

  setUp(() {
    dir = Directory.systemTemp.createTempSync('finflow_enc_');
    plain = '${dir.path}/finflow.db';
    enc = '${dir.path}/finflow_enc.db';
  });

  tearDown(() => dir.deleteSync(recursive: true));

  void makePlainDb() {
    sqlite3.open(plain)
      ..execute('CREATE TABLE t (id TEXT PRIMARY KEY, amount INTEGER);')
      ..execute("INSERT INTO t VALUES ('a', 12500), ('b', 300);")
      ..close();
  }

  test('this SQLite build supports encryption', skip: skip, () {
    final db = sqlite3.openInMemory();
    expect(hasCipher(db), isTrue);
    db.close();
  });

  test('a plain database is encrypted once, with its data', skip: skip, () {
    makePlainDb();

    final result = prepareEncryptedDatabase(
      plaintextPath: plain,
      encryptedPath: enc,
      key: key,
      keyIsNew: false,
    );

    expect(result, EncryptionPrep.migrated);
    expect(File(plain).existsSync(), isFalse);
    expect(File(enc).existsSync(), isTrue);

    final db = sqlite3.open(enc);
    applyKey(db, key);
    expect(db.select('SELECT sum(amount) AS s FROM t').single['s'], 12800);
    db.close();

    // Second start: nothing to do.
    expect(
      prepareEncryptedDatabase(
        plaintextPath: plain,
        encryptedPath: enc,
        key: key,
        keyIsNew: false,
      ),
      EncryptionPrep.ready,
    );
  });

  test('the encrypted file is unreadable without the key', skip: skip, () {
    makePlainDb();
    prepareEncryptedDatabase(
      plaintextPath: plain,
      encryptedPath: enc,
      key: key,
      keyIsNew: false,
    );

    final noKey = sqlite3.open(enc);
    expect(
      () => noKey.select('SELECT * FROM t'),
      throwsA(isA<SqliteException>()),
    );
    noKey.close();

    final wrongKey = sqlite3.open(enc);
    expect(() => applyKey(wrongKey, 'wrong'), throwsA(isA<SqliteException>()));
    wrongKey.close();

    // The plain text of the data isn't in the file.
    final bytes = File(enc).readAsBytesSync();
    expect(String.fromCharCodes(bytes).contains('CREATE TABLE'), isFalse);
  });

  test('an encrypted file from a lost key is discarded', skip: skip, () {
    makePlainDb();
    prepareEncryptedDatabase(
      plaintextPath: plain,
      encryptedPath: enc,
      key: key,
      keyIsNew: false,
    );

    final result = prepareEncryptedDatabase(
      plaintextPath: plain,
      encryptedPath: enc,
      key: 'new-key',
      keyIsNew: true,
    );
    expect(result, EncryptionPrep.discardedUnreadable);
    expect(File(enc).existsSync(), isFalse);
  });

  test('a failed migration keeps the plain database', skip: skip, () {
    // Not a database at all: VACUUM INTO fails.
    File(plain).writeAsStringSync('not a database');

    final result = prepareEncryptedDatabase(
      plaintextPath: plain,
      encryptedPath: enc,
      key: key,
      keyIsNew: false,
    );
    expect(result, EncryptionPrep.plaintextFallback);
    expect(File(plain).readAsStringSync(), 'not a database');
    expect(File(enc).existsSync(), isFalse);
    expect(File('$enc.tmp').existsSync(), isFalse);
  });
}
