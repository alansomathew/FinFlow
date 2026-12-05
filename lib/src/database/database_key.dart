import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The database encryption key, kept in the Android Keystore through
/// flutter_secure_storage. Made once, on first start, from 32 random
/// bytes. Never leaves the phone and isn't backed up (allowBackup is off),
/// so a restored copy of the database can't be read elsewhere.
class DatabaseKey {
  DatabaseKey._();

  static const _storage = FlutterSecureStorage();
  static const _name = 'finflow_db_key_v1';

  /// The key, and whether it was just created (no key existed before).
  static Future<({String key, bool isNew})> load() async {
    final existing = await _storage.read(key: _name);
    if (existing != null && existing.isNotEmpty) {
      return (key: existing, isNew: false);
    }
    final random = Random.secure();
    final key = [
      for (var i = 0; i < 32; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    await _storage.write(key: _name, value: key);
    return (key: key, isNew: true);
  }
}
