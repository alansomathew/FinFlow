import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart' show kProfileMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../l10n/generated/app_localizations.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../../database/clear_data_service.dart';
import '../../../database/database_provider.dart';
import '../../../services/app_lock_service.dart';
import '../../../services/app_settings_service.dart';
import '../../../services/budget_period_service.dart';
import '../../../services/export_service.dart';
import '../../../services/notification_settings.dart';
import '../../../services/pro_tier_service.dart';
import '../../../sync/cloud_writer.dart';
import '../../../utils/month_key.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../budget/data/budget_repository.dart';
import '../../budget/data/custom_categories_repository.dart';
import '../../budget/presentation/categories_screen.dart';
import '../../debt/data/debt_repository.dart';
import '../../goals/data/goals_repository.dart';
import '../../insights/application/ai_tips_controller.dart';
import '../../insights/application/daily_reminders.dart';
import '../../insights/presentation/ai_coach_consent_sheet.dart';
import '../../investments/data/investments_repository.dart';
import '../../legal/domain/legal_document.dart';
import '../../legal/presentation/legal_screen.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../transactions/presentation/recurring_payments_screen.dart';
import '../../onboarding/presentation/onboarding_screen.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/presentation/profile_setup_screen.dart';
import '../data/account_deletion.dart';
import '../../pro/presentation/pro_screen.dart';

/// All app settings in one place: appearance, notifications, money,
/// data and account. Opened from the profile menu.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.colors;
    final user = ref.watch(authProvider);
    final isGuest = user?.isGuest ?? true;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        foregroundColor: colors.textPrimary,
        title: const Text('Settings'),
      ),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.only(bottom: AppSizes.xl),
          children: [
            _section('Appearance'),
            _themePicker(l10n, colors),
            _languagePicker(l10n, colors),

            _section('Security'),
            ..._securityTiles(colors),

            _section('Notifications'),
            ..._notificationTiles(colors),

            _section('AI tips'),
            _switch(
              icon: Icons.auto_awesome,
              title: 'Money coach (FinFlow AI, Gemini)',
              subtitle:
                  'Analyses rounded amounts, categories, merchants, loans, '
                  'investments, goals and your age band. Never your name, '
                  'account numbers, notes or SMS.',
              value: ref.watch(aiTipsEnabledProvider),
              onChanged: (on) => on
                  ? askToEnableAiCoach(context, ref)
                  : ref.read(aiTipsEnabledProvider.notifier).set(false),
            ),

            _section('Money'),
            _tile(
              icon: Icons.event_repeat_rounded,
              title: 'Budget month starts on',
              subtitle: ref.watch(budgetStartDayProvider) == 1
                  ? 'The 1st (calendar months). Paid on another day? '
                        'Start your budget month on payday.'
                  : 'The ${_ordinal(ref.watch(budgetStartDayProvider))} of '
                        'each month · now '
                        '${budgetMonthSpan(budgetMonthOf(DateTime.now()))}',
              onTap: _pickBudgetStartDay,
            ),
            _tile(
              icon: Icons.repeat_rounded,
              title: 'Recurring payments',
              subtitle:
                  'See, change or stop rent, subscriptions and other '
                  'repeats',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const RecurringPaymentsScreen(),
                ),
              ),
            ),
            _tile(
              icon: Icons.category_outlined,
              title: 'Categories',
              subtitle: 'Budgets and spending; rename or delete your own',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const CategoriesScreen()),
              ),
            ),
            _tile(
              icon: Icons.currency_rupee_rounded,
              title: 'Currency',
              subtitle:
                  'Indian Rupee (₹). Other currencies are not '
                  'supported yet.',
              enabled: false,
            ),

            _section('Data'),
            _tile(
              icon: Icons.download_rounded,
              title: 'Export transactions',
              subtitle: 'All transactions as a CSV file to share or keep',
              onTap: _export,
            ),
            _tile(
              icon: Icons.delete_forever_rounded,
              title: l10n.menuClearDataTitle,
              subtitle: l10n.menuClearDataSubtitle,
              danger: true,
              onTap: user == null ? null : () => _confirmClearAllData(user),
            ),
            if (showProToggle) _proToggle(l10n, colors),

            _section('FinFlow Pro'),
            _tile(
              icon: Icons.workspace_premium_rounded,
              title: (ref.watch(isProProvider).valueOrNull ?? false)
                  ? 'FinFlow Pro is active'
                  : 'Get FinFlow Pro',
              subtitle: (ref.watch(isProProvider).valueOrNull ?? false)
                  ? 'Manage or cancel in the Play Store'
                  : 'Unlimited accounts, investments, analytics and more',
              onTap: () => openPro(context),
            ),

            _section('Legal and privacy'),
            for (final doc in [LegalDoc.privacy, LegalDoc.terms, LegalDoc.data])
              _tile(
                icon: switch (doc) {
                  LegalDoc.privacy => Icons.privacy_tip_outlined,
                  LegalDoc.terms => Icons.gavel_rounded,
                  _ => Icons.storage_rounded,
                },
                title: doc.title,
                onTap: () => openLegal(context, doc),
              ),

            _section('Account'),
            _tile(
              icon: Icons.badge_outlined,
              title: 'Your profile',
              subtitle: 'Name, age, family and goals, for better tips',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const ProfileSetupScreen(editing: true),
                ),
              ),
            ),
            _tile(
              icon: Icons.flag_outlined,
              title: 'Set-up guide',
              subtitle: 'Accounts, income, a starter budget and permissions',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (page) =>
                      OnboardingScreen(onDone: () => Navigator.of(page).pop()),
                ),
              ),
            ),
            // Profile builds only: checks Crashlytics end to end.
            if (kProfileMode)
              _tile(
                icon: Icons.bug_report_outlined,
                title: 'Send test crash',
                subtitle: 'Closes the app; the report shows in Crashlytics',
                onTap: () => FirebaseCrashlytics.instance.crash(),
              ),
            if (user != null)
              _tile(
                icon: isGuest ? Icons.person_outline : Icons.cloud_done_rounded,
                title: ref.watch(displayNameProvider),
                subtitle: isGuest
                    ? 'Guest Mode · data stays on this phone only'
                    : '${user.email} · backed up to the cloud',
                enabled: false,
              ),
            _tile(
              icon: Icons.logout_rounded,
              title: l10n.menuSignOut,
              danger: true,
              onTap: _signOut,
            ),
            if (!isGuest)
              _tile(
                icon: Icons.no_accounts_rounded,
                title: 'Delete account',
                subtitle: 'Deletes your data and your FinFlow sign-in',
                danger: true,
                onTap: _confirmDeleteAccount,
              ),
          ],
        ),
      ),
    );
  }

  // ---------- building blocks ----------

  static String _ordinal(int n) {
    if (n >= 11 && n <= 13) return '${n}th';
    return switch (n % 10) {
      1 => '${n}st',
      2 => '${n}nd',
      3 => '${n}rd',
      _ => '${n}th',
    };
  }

  /// Budget month start day: budgets, the salary plan, the daily limit and
  /// the health score all follow it.
  Future<void> _pickBudgetStartDay() async {
    final current = ref.read(budgetStartDayProvider);
    final picked = await showDialog<int>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('Budget month starts on'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              'Pick the day your salary usually arrives. With the 25th, '
              '25 Nov to 24 Dec is your December budget.',
              style: TextStyle(color: context.colors.textSecondary),
            ),
          ),
          SizedBox(
            height: 320,
            width: 280,
            child: ListView(
              children: [
                for (var d = 1; d <= 28; d++)
                  ListTile(
                    title: Text(d == 1 ? '1st (calendar months)' : _ordinal(d)),
                    trailing: d == current
                        ? Icon(
                            Icons.check_rounded,
                            color: context.colors.primary,
                          )
                        : null,
                    onTap: () => Navigator.of(dialog).pop(d),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    if (picked == null || picked == current) return;
    await ref.read(budgetStartDayProvider.notifier).set(picked);
    // Every list reloads, so budgets, plans and limits use the new months.
    await Future.wait([
      ref.read(transactionListProvider.notifier).refresh(),
      ref.read(budgetListProvider.notifier).refresh(),
      ref.read(accountListProvider.notifier).refresh(),
    ]);
  }

  Widget _section(String title) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSizes.md,
        AppSizes.lg,
        AppSizes.md,
        AppSizes.sm,
      ),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          color: colors.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  Widget _tile({
    required IconData icon,
    required String title,
    String? subtitle,
    VoidCallback? onTap,
    bool danger = false,
    bool enabled = true,
  }) {
    final colors = context.colors;
    final color = danger ? colors.error : colors.textPrimary;
    return ListTile(
      enabled: enabled,
      leading: Icon(icon, color: danger ? colors.error : colors.primary),
      title: Text(
        title,
        style: TextStyle(
          color: color,
          fontWeight: danger ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
      onTap: onTap,
    );
  }

  Widget _switch({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    final colors = context.colors;
    return SwitchListTile(
      secondary: Icon(icon, color: colors.primary),
      title: Text(title, style: TextStyle(color: colors.textPrimary)),
      subtitle: Text(
        subtitle,
        style: TextStyle(color: colors.textSecondary, fontSize: 12),
      ),
      value: value,
      activeThumbColor: colors.primary,
      onChanged: onChanged,
    );
  }

  // ---------- appearance ----------

  Widget _themePicker(AppLocalizations l10n, AppColorExtension colors) {
    final mode = ref.watch(themeModeProvider).valueOrNull ?? ThemeMode.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSizes.md,
        vertical: AppSizes.sm,
      ),
      child: SegmentedButton<ThemeMode>(
        segments: [
          ButtonSegment(
            value: ThemeMode.light,
            icon: const Icon(Icons.light_mode_rounded, size: 16),
            label: Text(l10n.menuThemeLight),
          ),
          ButtonSegment(
            value: ThemeMode.dark,
            icon: const Icon(Icons.dark_mode_rounded, size: 16),
            label: Text(l10n.menuThemeDark),
          ),
          ButtonSegment(
            value: ThemeMode.system,
            icon: const Icon(Icons.brightness_auto_rounded, size: 16),
            label: Text(l10n.menuThemeSystem),
          ),
        ],
        selected: {mode},
        onSelectionChanged: (s) => setThemeMode(s.first),
      ),
    );
  }

  Widget _languagePicker(AppLocalizations l10n, AppColorExtension colors) {
    final locale = ref.watch(localeProvider).valueOrNull;
    return ListTile(
      leading: Icon(Icons.translate_rounded, color: colors.primary),
      title: Text(
        l10n.menuLanguage,
        style: TextStyle(color: colors.textPrimary),
      ),
      trailing: DropdownButton<String?>(
        value: locale?.languageCode,
        underline: const SizedBox.shrink(),
        dropdownColor: colors.surface,
        style: TextStyle(color: colors.textPrimary),
        items: [
          DropdownMenuItem(value: null, child: Text(l10n.menuLanguageSystem)),
          const DropdownMenuItem(value: 'en', child: Text('English')),
          const DropdownMenuItem(value: 'hi', child: Text('हिन्दी')),
          const DropdownMenuItem(value: 'ta', child: Text('தமிழ்')),
          const DropdownMenuItem(value: 'kn', child: Text('ಕನ್ನಡ')),
          const DropdownMenuItem(value: 'mr', child: Text('मराठी')),
          const DropdownMenuItem(value: 'ml', child: Text('മലയാളം')),
        ],
        onChanged: (code) => setLanguageCode(code),
      ),
    );
  }

  // ---------- security ----------

  List<Widget> _securityTiles(AppColorExtension colors) {
    final lock = ref.watch(appLockProvider);
    final settings = lock.settings;
    return [
      _switch(
        icon: Icons.fingerprint_rounded,
        title: 'App lock',
        subtitle:
            'Fingerprint, face or screen lock to open FinFlow. Also '
            'hides balances from screenshots and recent apps.',
        value: settings.enabled,
        onChanged: lock.ready ? _toggleAppLock : null,
      ),
      if (settings.enabled)
        ListTile(
          leading: Icon(Icons.timer_outlined, color: colors.primary),
          title: Text(
            'Lock again',
            style: TextStyle(color: colors.textPrimary),
          ),
          trailing: DropdownButton<AutoLock>(
            value: settings.autoLock,
            underline: const SizedBox.shrink(),
            dropdownColor: colors.surface,
            style: TextStyle(color: colors.textPrimary),
            items: [
              for (final a in AutoLock.values)
                DropdownMenuItem(value: a, child: Text(a.label)),
            ],
            onChanged: (a) {
              if (a != null) ref.read(appLockProvider.notifier).setAutoLock(a);
            },
          ),
        ),
    ];
  }

  Future<void> _toggleAppLock(bool on) async {
    final lock = ref.read(appLockProvider.notifier);
    if (on && !await lock.isSupported()) {
      _snack(
        'Set up a fingerprint, face or screen lock in your phone\'s '
        'settings first.',
        error: true,
      );
      return;
    }
    final changed = await lock.setEnabled(on);
    if (!changed && on) {
      _snack('App lock was not turned on.', error: true);
    }
  }

  // ---------- notifications ----------

  List<Widget> _notificationTiles(AppColorExtension colors) {
    final alerts = ref.watch(notificationSettingsProvider).valueOrNull;
    final reminders = ref.watch(reminderSettingsProvider).valueOrNull;
    final quiet = alerts?.quietHours ?? QuietHours.standard;

    return [
      _switch(
        icon: Icons.notifications_active_rounded,
        title: 'Budget alerts',
        subtitle: 'Going over today\'s limit, budgets at 80% and 100%',
        value: alerts?.alertsOn ?? true,
        onChanged: alerts == null
            ? null
            : (on) async {
                await NotificationSettings.setAlertsOn(on);
                ref.invalidate(notificationSettingsProvider);
              },
      ),
      _tile(
        icon: Icons.bedtime_rounded,
        title: 'Quiet hours',
        subtitle:
            '${quiet.start.format(context)} – ${quiet.end.format(context)}. '
            'No budget alerts in this time.',
        onTap: () => _pickQuietHours(quiet),
      ),
      _switch(
        icon: Icons.wb_sunny_rounded,
        title: 'Morning budget (8 AM)',
        subtitle: 'Today\'s spending limit',
        value: reminders?.morning ?? true,
        onChanged: reminders == null
            ? null
            : (on) => setReminderEnabled(ref, morning: on),
      ),
      _switch(
        icon: Icons.nightlight_round,
        title: 'Evening summary (9 PM)',
        subtitle: 'How today went, tomorrow\'s budget',
        value: reminders?.evening ?? true,
        onChanged: reminders == null
            ? null
            : (on) => setReminderEnabled(ref, evening: on),
      ),
    ];
  }

  Future<void> _pickQuietHours(QuietHours current) async {
    final start = await showTimePicker(
      context: context,
      initialTime: current.start,
      helpText: 'Quiet hours start',
    );
    if (start == null || !mounted) return;
    final end = await showTimePicker(
      context: context,
      initialTime: current.end,
      helpText: 'Quiet hours end',
    );
    if (end == null) return;
    await NotificationSettings.setQuietHours(
      QuietHours(start.hour * 60 + start.minute, end.hour * 60 + end.minute),
    );
    ref.invalidate(notificationSettingsProvider);
  }

  // ---------- data ----------

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      final txs = await ref
          .read(transactionRepositoryProvider)
          .getTransactions();
      await ExportService.exportCsv(txs);
    } catch (e) {
      _snack('Export failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _proToggle(AppLocalizations l10n, AppColorExtension colors) {
    final isPro = ref.watch(isProProvider).valueOrNull ?? false;
    return SwitchListTile(
      secondary: Icon(Icons.workspace_premium_rounded, color: colors.warning),
      title: Text(
        l10n.menuProToggleTitle,
        style: TextStyle(color: colors.textPrimary),
      ),
      subtitle: Text(
        l10n.menuProToggleSubtitle,
        style: TextStyle(color: colors.textSecondary, fontSize: 12),
      ),
      value: isPro,
      activeThumbColor: colors.warning,
      onChanged: (value) => setProTierForTesting(value),
    );
  }

  void _reloadLists() {
    ref.invalidate(accountListProvider);
    ref.invalidate(transactionListProvider);
    ref.invalidate(budgetListProvider);
    ref.invalidate(investmentListProvider);
    ref.invalidate(goalListProvider);
    ref.invalidate(loanListProvider);
    ref.invalidate(customCategoryListProvider);
  }

  void _snack(String message, {bool error = false}) {
    if (!mounted) return;
    final colors = context.colors;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? colors.error : colors.success,
      ),
    );
  }

  /// A yes/no confirmation; true only when the user confirms.
  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final colors = context.colors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        ),
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: colors.error),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          message,
          style: TextStyle(color: colors.textSecondary, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              'Cancel',
              style: TextStyle(color: colors.textSecondary),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: colors.error),
            child: Text(
              confirmLabel,
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _confirmClearAllData(UserProfile user) async {
    final ok = await _confirm(
      title: 'Clear All Data?',
      message: user.isGuest
          ? 'This permanently deletes every account, transaction, budget, '
                'loan, investment and goal stored on this phone. This '
                'cannot be undone.'
          : 'This permanently deletes every account, transaction, budget, '
                'loan, investment and goal for your account, on this phone '
                'and in the cloud. This cannot be undone.',
      confirmLabel: 'Delete Everything',
    );
    if (!ok) return;

    setState(() => _busy = true);
    final result = await ClearDataService.clearAll(
      uid: user.isGuest ? null : user.uid,
      db: ref.read(appDatabaseProvider),
    );
    _reloadLists();
    if (mounted) setState(() => _busy = false);
    _snack(
      result == ClearDataResult.success
          ? 'All data cleared.'
          : "Couldn't clear your cloud data, so nothing was deleted. "
                'Check your connection and try again.',
      error: result != ClearDataResult.success,
    );
  }

  // ---------- account ----------

  /// Signs out, which wipes this phone's copy of the data. Asks first when
  /// that would lose something: a guest's data exists only here, and a
  /// signed-in user may have saves the cloud hasn't received yet.
  Future<void> _signOut() async {
    final user = ref.read(authProvider);
    if (user == null) return;

    String? warning;
    if (user.isGuest) {
      if (await ref.read(appDatabaseProvider).hasUserData()) {
        warning =
            'Guest Mode keeps your data only on this phone. Signing out '
            'deletes it. To keep it, sign in with an account instead and '
            'choose to upload your guest data.';
      }
    } else if (await hasUnsyncedCloudWrites()) {
      warning =
          "Some recent changes haven't reached the cloud yet, usually "
          "because you're offline. Signing out now deletes them from this "
          'phone. Connect to the internet and wait a moment to keep them.';
    }

    final message = warning;
    if (message != null) {
      if (!mounted) return;
      final ok = await _confirm(
        title: 'Sign out and delete data?',
        message: message,
        confirmLabel: 'Sign out anyway',
      );
      if (!ok) return;
    }

    await ref.read(authProvider.notifier).signOut();
    if (mounted) context.go('/login');
  }

  Future<void> _confirmDeleteAccount() async {
    final ok = await _confirm(
      title: 'Delete your account?',
      message:
          'This permanently deletes all your FinFlow data, on this phone and '
          'in the cloud, and your FinFlow sign-in. This cannot be undone. '
          'Export your transactions first if you want a copy.',
      confirmLabel: 'Delete account',
    );
    if (!ok) return;

    setState(() => _busy = true);
    final result = await deleteAccount(ref);
    if (mounted) setState(() => _busy = false);

    switch (result) {
      case AccountDeletionResult.cloudFailed:
        _snack(
          "Couldn't reach the cloud, so nothing was deleted. Check your "
          'connection and try again.',
          error: true,
        );
        return;
      case AccountDeletionResult.notSignedIn:
        return;
      case AccountDeletionResult.deleted:
        _snack('Your account and data were deleted.');
      case AccountDeletionResult.needsRecentSignIn:
        _snack(
          'Your data was deleted. To finish deleting your sign-in, sign in '
          'again and choose Delete account once more.',
          error: true,
        );
      case AccountDeletionResult.accountFailed:
        _snack(
          'Your data was deleted, but your sign-in could not be. Try '
          'Delete account again later.',
          error: true,
        );
    }
    if (mounted) context.go('/login');
  }
}
