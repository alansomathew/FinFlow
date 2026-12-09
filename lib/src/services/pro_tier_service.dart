import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../database/app_database.dart';
import '../database/database_provider.dart';

/// Whether this phone has FinFlow Pro. Written by the BillingController
/// from Google Play's subscription state (step 8.1); every free/Pro gate
/// reads it.
final isProProvider = StreamProvider<bool>((ref) {
  return ref
      .watch(appDatabaseProvider)
      .watchLocalSettings()
      .map((row) => row.isPro);
});

/// The manual Pro switch is a developer tool for debug builds only, where
/// billing never turns Pro off. Release builds never show it, so users
/// cannot unlock Pro for free.
const bool showProToggle = kDebugMode;

Future<void> setProTierForTesting(bool isPro) {
  return AppDatabase.instance.setPro(isPro);
}
