import 'package:drift/drift.dart';

/// One row per background task run, newest kept (see BackgroundRunner).
/// Phone-only: it's a diagnostic log, not user data.
class BackgroundRuns extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// The task's name, e.g. 'daily-log'.
  TextColumn get task => text()();

  /// What started the run: 'periodic', 'app-open' or 'test'.
  TextColumn get trigger => text()();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get finishedAt => dateTime()();
  BoolColumn get ok => boolean()();
  TextColumn get error => text().nullable()();
}
