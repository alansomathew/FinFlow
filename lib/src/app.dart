import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'routing/app_router.dart';
import 'constants/app_theme.dart';
import '../l10n/generated/app_localizations.dart';
import 'services/app_settings_service.dart';
import 'sync/cloud_sync.dart';
import 'widgets/app_lock_gate.dart';

class FinFlowApp extends ConsumerWidget {
  const FinFlowApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keeps the phone database in step with the cloud while signed in.
    ref.watch(cloudSyncProvider);
    final router = ref.watch(routerProvider);
    final themeMode =
        ref.watch(themeModeProvider).valueOrNull ?? ThemeMode.dark;
    final locale = ref.watch(localeProvider).valueOrNull;

    return MaterialApp.router(
      title: 'FinFlow',
      debugShowCheckedModeBanner: false,
      routerConfig: router,

      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,

      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      // App lock covers every screen, dialogs included.
      builder: (context, child) =>
          AppLockGate(child: child ?? const SizedBox.shrink()),
    );
  }
}
