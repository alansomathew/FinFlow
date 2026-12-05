import 'package:finflow/l10n/generated/app_localizations.dart';
import 'package:finflow/src/constants/app_theme.dart';
import 'package:finflow/src/features/auth/data/auth_repository.dart';
import 'package:finflow/src/features/settings/presentation/settings_screen.dart';
import 'package:finflow/src/services/app_settings_service.dart';
import 'package:finflow/src/services/notification_settings.dart';
import 'package:finflow/src/services/pro_tier_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'repository_test_helpers.dart';

final _signedIn = UserProfile(
  uid: 'u1',
  email: 'asha@example.com',
  displayName: 'Asha',
  photoUrl: '',
  isGuest: false,
);

Widget _app(UserProfile user) {
  return ProviderScope(
    overrides: [
      authProvider.overrideWith((ref) => AuthNotifier.test(user)),
      themeModeProvider.overrideWith((ref) => Stream.value(ThemeMode.dark)),
      localeProvider.overrideWith((ref) => Stream.value(null)),
      isProProvider.overrideWith((ref) => Stream.value(false)),
    ],
    child: MaterialApp(
      theme: AppTheme.dark(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const SettingsScreen(),
    ),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('QuietHours', () {
    test('wraps past midnight', () {
      const q = QuietHours.standard; // 22:00–07:00
      expect(q.contains(DateTime(2026, 1, 1, 21, 59)), isFalse);
      expect(q.contains(DateTime(2026, 1, 1, 22)), isTrue);
      expect(q.contains(DateTime(2026, 1, 1, 3)), isTrue);
      expect(q.contains(DateTime(2026, 1, 1, 7)), isFalse);
    });

    test('a daytime window and an empty one', () {
      const day = QuietHours(13 * 60, 14 * 60);
      expect(day.contains(DateTime(2026, 1, 1, 13, 30)), isTrue);
      expect(day.contains(DateTime(2026, 1, 1, 15)), isFalse);
      const none = QuietHours(600, 600);
      expect(none.contains(DateTime(2026, 1, 1, 10)), isFalse);
    });

    test('saved settings are read back', () async {
      await NotificationSettings.setAlertsOn(false);
      await NotificationSettings.setQuietHours(
        const QuietHours(23 * 60, 6 * 60),
      );
      final s = await NotificationSettings.load();
      expect(s.alertsOn, isFalse);
      expect(s.quietHours.startMinute, 23 * 60);
      expect(s.quietHours.endMinute, 6 * 60);
    });
  });

  testWidgets('shows every section; guests get no Delete account', (
    tester,
  ) async {
    await tester.pumpWidget(_app(testGuest));
    await tester.pumpAndSettle();

    expect(find.text('APPEARANCE'), findsOneWidget);
    expect(find.text('SECURITY'), findsOneWidget);
    expect(find.text('App lock'), findsOneWidget);

    // Lower sections are built as the list scrolls.
    for (final text in [
      'NOTIFICATIONS',
      'Budget alerts',
      'Quiet hours',
      'MONEY',
      'DATA',
      'Export transactions',
    ]) {
      await tester.scrollUntilVisible(find.text(text), 200);
      expect(find.text(text), findsOneWidget);
    }

    await tester.scrollUntilVisible(find.text('ACCOUNT'), 200);
    // The account row sits below Your profile and Set-up guide.
    await tester.scrollUntilVisible(
      find.text('Guest Mode · data stays on this phone only'),
      200,
    );
    // A guest with no profile name yet.
    expect(find.text('Guest'), findsOneWidget);
    expect(
      find.text('Guest Mode · data stays on this phone only'),
      findsOneWidget,
    );
    expect(find.text('Delete account'), findsNothing);
  });

  testWidgets('signed-in users can delete their account', (tester) async {
    await tester.pumpWidget(_app(_signedIn));
    await tester.pumpAndSettle();
    const accountSubtitle = 'asha@example.com · backed up to the cloud';
    await tester.scrollUntilVisible(find.text(accountSubtitle), 200);
    expect(find.text(accountSubtitle), findsOneWidget);
    // Name on top, the sign-in email underneath.
    expect(find.text('Asha'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Delete account'), 200);
    expect(find.text('Delete account'), findsOneWidget);
  });

  testWidgets('turning budget alerts off is saved', (tester) async {
    await tester.pumpWidget(_app(testGuest));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Budget alerts'), 200);
    await tester.tap(find.text('Budget alerts'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(NotificationSettings.alertsKey), isFalse);
  });
}
