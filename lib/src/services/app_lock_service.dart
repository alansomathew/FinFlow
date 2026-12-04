import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// When the app locks again after being left.
enum AutoLock {
  immediately(0, 'Immediately'),
  oneMinute(1, 'After 1 minute'),
  twoMinutes(2, 'After 2 minutes'),
  fiveMinutes(5, 'After 5 minutes'),
  tenMinutes(10, 'After 10 minutes'),

  /// Only when the app starts, not when coming back to it.
  never(-1, 'Only when the app starts');

  const AutoLock(this.minutes, this.label);

  final int minutes;
  final String label;

  static AutoLock fromMinutes(int? m) =>
      values.firstWhere((a) => a.minutes == m, orElse: () => oneMinute);
}

/// Whether the app should lock on returning after [away] in the
/// background.
bool shouldLockOnResume({
  required bool enabled,
  required AutoLock autoLock,
  required Duration away,
}) {
  if (!enabled || autoLock == AutoLock.never) return false;
  return away >= Duration(minutes: autoLock.minutes);
}

/// The lock settings, stored on the phone.
class AppLockSettings {
  const AppLockSettings({
    this.enabled = false,
    this.autoLock = AutoLock.oneMinute,
  });

  final bool enabled;
  final AutoLock autoLock;

  static const enabledKey = 'app_lock_on';
  static const autoLockKey = 'app_lock_after_minutes';

  static Future<AppLockSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return AppLockSettings(
      enabled: prefs.getBool(enabledKey) ?? false,
      autoLock: AutoLock.fromMinutes(prefs.getInt(autoLockKey)),
    );
  }
}

/// Keeps screenshots, screen recording and the recent-apps preview from
/// showing the app's content (Android FLAG_SECURE), via MainActivity.
class SecureWindow {
  static const _channel = MethodChannel('finflow/window');

  static Future<void> set(bool secure) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod('setSecure', secure);
    } catch (e) {
      debugPrint('FLAG_SECURE not set: $e');
    }
  }
}

/// What the lock screen shows.
class AppLockState {
  const AppLockState({
    required this.ready,
    required this.locked,
    required this.settings,
  });

  /// Settings have been read; until then the app shows nothing.
  final bool ready;
  final bool locked;
  final AppLockSettings settings;
}

/// Locks the app on start and after it has been left for the chosen time,
/// and unlocks it with the phone's fingerprint, face or screen lock.
class AppLockController extends StateNotifier<AppLockState> {
  AppLockController({LocalAuthentication? auth, DateTime Function()? clock})
    : _auth = auth ?? LocalAuthentication(),
      _clock = clock ?? DateTime.now,
      super(
        const AppLockState(
          ready: false,
          locked: false,
          settings: AppLockSettings(),
        ),
      ) {
    _load();
  }

  final LocalAuthentication _auth;
  final DateTime Function() _clock;
  DateTime? _leftAt;

  /// The system unlock prompt itself sends the app to the background and
  /// back; those moves mustn't lock it again.
  bool _authenticating = false;

  Future<void> _load() async {
    final settings = await AppLockSettings.load();
    await SecureWindow.set(settings.enabled);
    state = AppLockState(
      ready: true,
      locked: settings.enabled,
      settings: settings,
    );
  }

  void onPaused() {
    if (_authenticating) return;
    _leftAt ??= _clock();
  }

  void onResumed() {
    if (_authenticating) return;
    final leftAt = _leftAt;
    _leftAt = null;
    if (leftAt == null || state.locked) return;
    if (shouldLockOnResume(
      enabled: state.settings.enabled,
      autoLock: state.settings.autoLock,
      away: _clock().difference(leftAt),
    )) {
      state = AppLockState(ready: true, locked: true, settings: state.settings);
    }
  }

  /// Whether this phone can use a fingerprint, face or screen lock.
  Future<bool> isSupported() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// Shows the system prompt; true when the user passed it.
  Future<bool> authenticate(String reason) async {
    _authenticating = true;
    try {
      return await _auth.authenticate(localizedReason: reason);
    } on LocalAuthException catch (e) {
      debugPrint('Unlock failed: ${e.code}');
      return false;
    } catch (e) {
      debugPrint('Unlock failed: $e');
      return false;
    } finally {
      _authenticating = false;
      _leftAt = null;
    }
  }

  Future<bool> unlock() async {
    final ok = await authenticate('Unlock FinFlow');
    if (ok) {
      state = AppLockState(
        ready: true,
        locked: false,
        settings: state.settings,
      );
    }
    return ok;
  }

  /// Turns the lock on (after a successful unlock prompt, so the user
  /// knows it works) or off. Returns whether the change was made.
  Future<bool> setEnabled(bool on) async {
    if (on) {
      if (!await isSupported()) return false;
      if (!await authenticate('Confirm it\'s you to turn on App lock')) {
        return false;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppLockSettings.enabledKey, on);
    await SecureWindow.set(on);
    state = AppLockState(
      ready: true,
      locked: false,
      settings: AppLockSettings(enabled: on, autoLock: state.settings.autoLock),
    );
    return true;
  }

  Future<void> setAutoLock(AutoLock autoLock) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(AppLockSettings.autoLockKey, autoLock.minutes);
    state = AppLockState(
      ready: true,
      locked: state.locked,
      settings: AppLockSettings(
        enabled: state.settings.enabled,
        autoLock: autoLock,
      ),
    );
  }
}

final appLockProvider = StateNotifierProvider<AppLockController, AppLockState>(
  (ref) => AppLockController(),
);
