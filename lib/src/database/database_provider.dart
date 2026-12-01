import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';

/// The app's single [AppDatabase], exposed through Riverpod so repositories
/// read it from here instead of reaching for [AppDatabase.instance]
/// directly. Tests override it with an in-memory database:
///
/// ```dart
/// ProviderContainer(overrides: [
///   appDatabaseProvider.overrideWithValue(
///     AppDatabase.forTesting(NativeDatabase.memory()),
///   ),
/// ]);
/// ```
final appDatabaseProvider = Provider<AppDatabase>(
  (ref) => AppDatabase.instance,
);
