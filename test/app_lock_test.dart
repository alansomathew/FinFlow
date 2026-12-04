import 'package:finflow/src/services/app_lock_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('shouldLockOnResume', () {
    bool lock(AutoLock a, Duration away, {bool enabled = true}) =>
        shouldLockOnResume(enabled: enabled, autoLock: a, away: away);

    test('never locks when App lock is off', () {
      expect(
        lock(AutoLock.immediately, const Duration(hours: 1), enabled: false),
        isFalse,
      );
    });

    test('immediately locks on any return', () {
      expect(lock(AutoLock.immediately, Duration.zero), isTrue);
    });

    test('locks once the chosen time has passed', () {
      expect(lock(AutoLock.twoMinutes, const Duration(seconds: 119)), isFalse);
      expect(lock(AutoLock.twoMinutes, const Duration(minutes: 2)), isTrue);
      expect(lock(AutoLock.tenMinutes, const Duration(minutes: 9)), isFalse);
    });

    test('"only when the app starts" never locks on return', () {
      expect(lock(AutoLock.never, const Duration(days: 1)), isFalse);
    });
  });

  test('saved minutes map back to the option, defaulting to 1 minute', () {
    expect(AutoLock.fromMinutes(5), AutoLock.fiveMinutes);
    expect(AutoLock.fromMinutes(-1), AutoLock.never);
    expect(AutoLock.fromMinutes(null), AutoLock.oneMinute);
    expect(AutoLock.fromMinutes(7), AutoLock.oneMinute);
  });
}
