import 'dart:ui';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';

import '../../firebase_options.dart';
import '../database/app_database.dart';
import 'background_runner.dart';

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
    } catch (e) {
      debugPrint('Background: Firebase not initialised: $e');
    }
    try {
      final trigger = inputData?['trigger'] as String? ?? 'periodic';
      await BackgroundRunner(defaultBackgroundTasks).runOnce(
        db: AppDatabase.instance,
        clock: DateTime.now,
        trigger: trigger,
      );
      return true;
    } catch (e) {
      debugPrint('Background run failed: $e');
      // false asks WorkManager to retry later.
      return false;
    }
  });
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
