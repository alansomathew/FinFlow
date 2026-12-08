import 'package:finflow/src/features/insights/domain/insight_quota.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;
  late DateTime now;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    now = DateTime(2026, 12, 9, 10); // a Wednesday
  });

  InsightQuota quota() => InsightQuota(prefs, () => now);

  test('free: 3 a week, back on Monday', () async {
    for (var i = 0; i < 3; i++) {
      expect(await quota().take(false), isTrue);
    }
    expect(await quota().take(false), isFalse);
    expect(quota().remaining(false), 0);

    now = DateTime(2026, 12, 13, 23); // Sunday, same week
    expect(quota().remaining(false), 0);

    now = DateTime(2026, 12, 14, 8); // Monday
    expect(quota().remaining(false), 3);
  });

  test('pro: 20 a day', () async {
    for (var i = 0; i < 20; i++) {
      expect(await quota().take(true), isTrue);
    }
    expect(await quota().take(true), isFalse);
    now = DateTime(2026, 12, 10, 0, 5);
    expect(quota().remaining(true), 20);
  });

  test('a failed request is given back', () async {
    await quota().take(false);
    await quota().giveBack(false);
    expect(quota().remaining(false), 3);
  });
}
