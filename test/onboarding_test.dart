import 'package:finflow/src/constants/app_theme.dart';
import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/database/database_provider.dart';
import 'package:finflow/src/features/auth/data/auth_repository.dart';
import 'package:finflow/src/features/onboarding/presentation/onboarding_screen.dart';
import 'package:finflow/src/services/notification_service.dart';
import 'package:finflow/src/utils/month_key.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_notification_service.dart';
import 'repository_test_helpers.dart';

void main() {
  late AppDatabase db;
  late int finished;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = makeTestDatabase();
    finished = 0;
  });

  tearDown(() => db.close());

  Widget app() => ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      authProvider.overrideWith((ref) => AuthNotifier.test(testGuest)),
      notificationServiceProvider.overrideWithValue(FakeNotificationService()),
    ],
    child: MaterialApp(
      theme: AppTheme.dark(),
      home: OnboardingScreen(onDone: () => finished++),
    ),
  );

  testWidgets('every step can be skipped', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Your money, in ₹'), findsOneWidget);

    for (final title in [
      'Where your money is',
      'Your monthly income',
      'A budget to start with',
      'Stay on track',
    ]) {
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
    }
    await tester.tap(find.text('Start using FinFlow'));
    await tester.pumpAndSettle();
    expect(finished, 1);
  });

  testWidgets('the income step saves this month\'s income', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip')); // currency
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip')); // account
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '60000');
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    expect(find.text('A budget to start with'), findsOneWidget);
    final row =
        await (db.select(db.monthlyIncome)
              ..where((t) => t.monthYear.equals(monthKeyOf(DateTime.now()))))
            .getSingleOrNull();
    expect(row?.salaryAmount, 60000);
  });

  testWidgets('Skip all finishes at once', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip all'));
    await tester.pumpAndSettle();
    expect(finished, 1);
  });
}
