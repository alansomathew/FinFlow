import 'package:finflow/src/background/background_runner.dart';
import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/database/database_provider.dart';
import 'package:finflow/src/features/auth/data/auth_repository.dart';
import 'package:finflow/src/features/insights/data/daily_budget_repository.dart';
import 'package:finflow/src/services/notification_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_notification_service.dart';

import 'repository_test_helpers.dart';

void main() {
  late AppDatabase db;
  final now = DateTime(2026, 11, 5, 3);
  final guest = authProvider.overrideWith(
    (ref) => AuthNotifier.test(testGuest),
  );

  setUp(() {
    // Month close and the reminder tasks read settings and notify.
    SharedPreferences.setMockInitialValues({});
    db = makeTestDatabase();
  });
  tearDown(() => db.close());

  test('runs every task and logs each run', () async {
    final seen = <String>[];
    final runner = BackgroundRunner([
      BackgroundTask('one', (c) async => seen.add('one')),
      BackgroundTask('two', (c) async {
        // Tasks see this run's database and clock.
        expect(c.read(appDatabaseProvider), same(db));
        expect(c.read(clockProvider)(), now);
        seen.add('two');
      }),
    ]);

    final summary = await runner.runOnce(
      db: db,
      clock: () => now,
      trigger: 'test',
    );

    expect(seen, ['one', 'two']);
    expect(summary.allOk, isTrue);
    final rows = await db.select(db.backgroundRuns).get();
    expect(rows.map((r) => (r.task, r.trigger, r.ok)), [
      ('one', 'test', true),
      ('two', 'test', true),
    ]);
  });

  test('a failing task is logged and the next still runs', () async {
    final runner = BackgroundRunner([
      BackgroundTask('broken', (c) async => throw StateError('boom')),
      BackgroundTask('fine', (c) async {}),
    ]);

    final summary = await runner.runOnce(db: db, clock: () => now);

    expect(summary.allOk, isFalse);
    expect(summary.results['broken'], contains('boom'));
    expect(summary.results['fine'], isNull);
    final rows = await db.select(db.backgroundRuns).get();
    expect(rows.first.ok, isFalse);
    expect(rows.first.error, contains('boom'));
    expect(rows.last.ok, isTrue);
  });

  test('keeps only the newest runs', () async {
    final runner = BackgroundRunner([BackgroundTask('t', (c) async {})]);
    for (var i = 0; i < BackgroundRunner.keepRuns + 5; i++) {
      await runner.runOnce(db: db, clock: () => now);
    }
    final rows = await db.select(db.backgroundRuns).get();
    expect(rows, hasLength(BackgroundRunner.keepRuns));
  });

  test('the default tasks run cleanly on an empty database', () async {
    final summary = await const BackgroundRunner(
      [],
    ).runOnce(db: db, clock: () => now);
    expect(summary.allOk, isTrue);

    final defaults = await BackgroundRunner(defaultBackgroundTasks).runOnce(
      db: db,
      clock: () => now,
      overrides: [
        guest,
        notificationServiceProvider.overrideWithValue(
          FakeNotificationService(),
        ),
      ],
    );
    expect(defaults.results.keys, contains('daily-log'));
    expect(defaults.allOk, isTrue, reason: '${defaults.results}');
  });
}
