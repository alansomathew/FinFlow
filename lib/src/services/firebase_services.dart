import 'dart:async';
import 'dart:ui';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/foundation.dart';

/// A failure the app logged and handled (a `catch` that printed it),
/// reported to Crashlytics as a non-fatal issue.
class LoggedFailure implements Exception {
  LoggedFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// App Check, Crashlytics and Performance Monitoring (step 5.4). Call once
/// per isolate, after Firebase.initializeApp: in main() and in the
/// background job.
///
/// - App Check: Play Integrity in release builds, the debug provider in
///   debug builds (its token is printed in the log; register it in the
///   Firebase console). Firestore checks it once enforcement is on.
/// - Crashlytics: uncaught Flutter and Dart errors are reported as
///   crashes. Every handled failure the app prints with debugPrint (all
///   the `catch` blocks do) is reported once per run as a non-fatal issue,
///   and every printed line is kept as a breadcrumb for context.
/// - Performance: app start and screen rendering, automatically.
///
/// Crash and performance collection is off in debug builds. Never throws:
/// the app runs without these services.
Future<void> startFirebaseServices({bool background = false}) async {
  try {
    await FirebaseAppCheck.instance.activate(
      androidProvider: kDebugMode
          ? AndroidProvider.debug
          : AndroidProvider.playIntegrity,
    );
  } catch (e) {
    debugPrint('App Check not started: $e');
  }

  try {
    await FirebasePerformance.instance.setPerformanceCollectionEnabled(
      !kDebugMode,
    );
  } catch (e) {
    debugPrint('Performance Monitoring not started: $e');
  }

  try {
    final crashlytics = FirebaseCrashlytics.instance;
    await crashlytics.setCrashlyticsCollectionEnabled(!kDebugMode);
    if (kDebugMode) return;
    if (!background) {
      FlutterError.onError = crashlytics.recordFlutterFatalError;
    }
    PlatformDispatcher.instance.onError = (error, stack) {
      crashlytics.recordError(error, stack, fatal: true);
      return true;
    };
    _forwardPrints(crashlytics);
  } catch (e) {
    debugPrint('Crashlytics not started: $e');
  }
}

final _failure = RegExp(
  r'\b(fail(s|ed|ure)?|error|exception|skipped|not started|not scheduled)\b',
  caseSensitive: false,
);

/// Messages already reported this run, so a repeating failure is one issue.
final _reported = <String>{};

var _forwarding = false;

void _forwardPrints(FirebaseCrashlytics crashlytics) {
  // The background isolate can start the services more than once.
  if (_forwarding) return;
  _forwarding = true;
  final original = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    original(message, wrapWidth: wrapWidth);
    if (message == null || message.isEmpty) return;
    unawaited(crashlytics.log(message));
    if (_failure.hasMatch(message) &&
        _reported.length < 100 &&
        _reported.add(message)) {
      unawaited(
        crashlytics.recordError(
          LoggedFailure(message),
          StackTrace.current,
          fatal: false,
        ),
      );
    }
  };
}

/// Reports a handled error with its real stack trace. Use in new `catch`
/// blocks where the stack matters; printing with debugPrint also reports.
void reportError(Object error, StackTrace stack, {String? reason}) {
  debugPrint('${reason ?? 'Error'}: $error');
  if (kDebugMode) return;
  try {
    unawaited(
      FirebaseCrashlytics.instance.recordError(error, stack, reason: reason),
    );
  } catch (_) {
    // Firebase not initialised: nothing more to do.
  }
}
