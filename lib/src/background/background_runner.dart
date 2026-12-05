import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../database/database_provider.dart';
import '../features/insights/data/daily_budget_repository.dart';
import '../features/insights/application/daily_reminders.dart';
import '../features/insights/application/month_close.dart';
import '../features/investments/data/amfi_nav_source.dart';
import 'tasks/bill_reminders.dart';
import 'tasks/post_scheduled.dart';

/// One job the background runner does. It gets a [ProviderContainer]
/// wired to the database and clock of this run, so it can use the same
/// repositories as the app.
class BackgroundTask {
  const BackgroundTask(this.name, this.run);

  final String name;
  final Future<void> Function(ProviderContainer container) run;
}

/// What one run did.
class RunSummary {
  const RunSummary(this.results);

  /// Task name → error, or null when it succeeded.
  final Map<String, String?> results;

  bool get allOk => results.values.every((e) => e == null);
}

/// Runs the registered tasks one after another, logging each in the
/// `background_runs` table. A failing task is logged and the next one
/// still runs.
class BackgroundRunner {
  const BackgroundRunner(this.tasks);

  final List<BackgroundTask> tasks;

  /// Log rows kept; older ones are deleted after each run.
  static const keepRuns = 200;

  /// Runs every task once against [db], with [clock] as "now".
  /// [overrides] add or replace providers (tests use this for fakes).
  Future<RunSummary> runOnce({
    required AppDatabase db,
    required DateTime Function() clock,
    String trigger = 'periodic',
    List<Override> overrides = const [],
  }) async {
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(clock),
        ...overrides,
      ],
    );
    final results = <String, String?>{};
    try {
      for (final task in tasks) {
        final started = clock();
        String? error;
        try {
          await task.run(container);
        } catch (e) {
          error = '$e';
          debugPrint('Background task ${task.name} failed: $e');
        }
        results[task.name] = error;
        await db
            .into(db.backgroundRuns)
            .insert(
              BackgroundRunsCompanion.insert(
                task: task.name,
                trigger: trigger,
                startedAt: started,
                finishedAt: clock(),
                ok: error == null,
                error: Value(error),
              ),
            );
      }
      await _prune(db);
    } finally {
      container.dispose();
    }
    return RunSummary(results);
  }

  Future<void> _prune(AppDatabase db) async {
    await db.customStatement(
      'DELETE FROM background_runs WHERE id NOT IN '
      '(SELECT id FROM background_runs ORDER BY id DESC LIMIT $keepRuns)',
    );
  }
}

/// The tasks the periodic job runs, in order.
final defaultBackgroundTasks = <BackgroundTask>[
  // Recurring transactions and EMIs that have fallen due.
  BackgroundTask(
    'post-scheduled',
    (c) => c.read(scheduledPostingProvider).postDue(),
  ),
  // Closes finished days as within/over, so the streak is right even if
  // the app isn't opened for a while.
  BackgroundTask(
    'daily-log',
    (c) => c.read(dailyBudgetRepositoryProvider).refreshLog(),
  ),
  // On the first run of a new month: final score, carry-over, new plan.
  BackgroundTask('month-close', (c) => c.read(monthCloseProvider).runIfDue()),
  // 8 AM budget and 9 PM summary with up-to-date figures.
  BackgroundTask(
    'daily-reminders',
    (c) => c.read(dailyReminderSchedulerProvider).reschedule(),
  ),
  // Mutual fund NAVs from AMFI, once a day, only when a holding follows one.
  BackgroundTask(
    'fetch-prices',
    (c) => refreshNavsIfLinked(c.read(fundNavRepositoryProvider)),
  ),
  // Card bill (7/3/1 days), EMI (3 days) and SIP-day reminders.
  BackgroundTask(
    'bill-reminders',
    (c) => c.read(billReminderSchedulerProvider).reschedule(),
  ),
];
