import 'dart:ui';

import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';

import '../../firebase_options.dart';
import '../database/app_database.dart';
import '../features/auth/data/auth_repository.dart';
import 'background_runner.dart';
import '../services/budget_period_service.dart';
import '../services/firebase_services.dart';

const _periodicName = 'finflow-periodic';
const _openName = 'finflow-app-open';
const _taskName = 'finflow-run';

/// Entry point WorkManager calls in a background isolate (the app may be
/// closed). Opens the database there and runs the registered tasks.
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    DartPluginRegistrant.ensureInitialized();
    try {
      // Needed for the signed-in user's cloud writes; local work goes on
      // without it.
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      // App Check so enforced Firestore accepts the job's writes;
      // Crashlytics for its failures.
      await startFirebaseServices(background: true);
    } catch (e) {
      debugPrint('Background: Firebase not initialised: $e');
    }
    // The budget month the user chose (Settings → Money).
    await loadBudgetStartDay();
    try {
      final trigger = inputData?['trigger'] as String? ?? 'periodic';
      final user = await _currentUser();
      await BackgroundRunner(defaultBackgroundTasks).runOnce(
        db: AppDatabase.instance,
        clock: DateTime.now,
        trigger: trigger,
        // Fixed for the run, so posted transactions reach the signed-in
        // user's cloud copy (guests stay on the phone).
        overrides: [
          authProvider.overrideWith((ref) => AuthNotifier.fixed(user)),
        ],
      );
      return true;
    } catch (e) {
      debugPrint('Background run failed: $e');
      // false asks WorkManager to retry later.
      return false;
    }
  });
}

/// Who is signed in: the Firebase user (waiting briefly for it to be
/// restored), else the saved guest, else nobody.
Future<UserProfile?> _currentUser() async {
  try {
    final user = await fb_auth.FirebaseAuth.instance
        .authStateChanges()
        .first
        .timeout(const Duration(seconds: 5));
    if (user != null) return UserProfile.fromFirebaseUser(user);
  } catch (e) {
    debugPrint('Background: no Firebase user: $e');
  }
  return AuthNotifier.savedGuest();
}

/// Registers the background job: about every 6 hours (Android may delay
/// it to save battery; WorkManager keeps it across restarts), plus one run
/// shortly after each app open. Call once from main().
Future<void> registerBackgroundWork() async {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await Workmanager().initialize(callbackDispatcher);
    await Workmanager().registerPeriodicTask(
      _periodicName,
      _taskName,
      frequency: const Duration(hours: 6),
      // An existing schedule is kept, so opening the app doesn't push the
      // next periodic run further away.
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      inputData: {'trigger': 'periodic'},
    );
    await Workmanager().registerOneOffTask(
      _openName,
      _taskName,
      existingWorkPolicy: ExistingWorkPolicy.replace,
      inputData: {'trigger': 'app-open'},
    );
  } catch (e) {
    debugPrint('Background work not registered: $e');
  }
}
