import 'package:drift/drift.dart' show Value;
import 'package:finflow/src/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repository_test_helpers.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = makeTestDatabase());
  tearDown(() => db.close());

  Future<void> add(String id, DateTime date, {bool parsed = false}) => db
      .into(db.smsInbox)
      .insert(
        SmsInboxCompanion.insert(
          id: id,
          messageBody: 'Rs 500 debited',
          sender: 'VM-HDFCBK',
          date: date,
          isParsed: Value(parsed),
        ),
      );

  test('reviewed SMS text is cleared after 30 days; the row stays', () async {
    final now = DateTime(2026, 12, 7);
    await add('old_done', DateTime(2026, 10, 1), parsed: true);
    await add('old_waiting', DateTime(2026, 10, 1));
    await add('new_done', DateTime(2026, 12, 1), parsed: true);

    expect(await db.forgetOldSmsText(now), 1);
    expect(await db.forgetOldSmsText(now), 0);

    final rows = {
      for (final r in await db.select(db.smsInbox).get()) r.id: r.messageBody,
    };
    expect(rows, {
      'old_done': '',
      'old_waiting': 'Rs 500 debited',
      'new_done': 'Rs 500 debited',
    });
  });
}
