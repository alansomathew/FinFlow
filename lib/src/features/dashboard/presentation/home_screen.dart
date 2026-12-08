import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../constants/app_colors.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../../database/database_provider.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../accounts/presentation/accounts_list_screen.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../../background/tasks/post_scheduled.dart';
import '../../budget/data/budget_repository.dart';
import '../../goals/presentation/goals_list_screen.dart';
import '../../transactions/presentation/transaction_form_sheet.dart';
import 'dashboard_tab.dart';
import '../../transactions/presentation/transactions_tab.dart';
import '../../budget/presentation/budget_tab.dart';
import '../../investments/data/amfi_nav_source.dart';
import '../../investments/data/investments_repository.dart';
import '../../investments/presentation/investments_screen.dart';
import '../../analytics/presentation/analytics_tab.dart';
import '../../sms/data/sms_device_service.dart';
import '../../sms/data/sms_repository.dart';
import '../../sms/presentation/sms_review_sheet.dart';
import '../../sms/presentation/sms_sandbox_sheet.dart';
import '../../debt/presentation/debt_planner_sheet.dart';
import '../../../services/notification_service.dart';
import '../../insights/application/daily_budget_controller.dart';
import '../../insights/application/daily_reminders.dart';
import '../../insights/application/month_close.dart';
import '../../../background/tasks/bill_reminders.dart';
import '../../insights/presentation/health_score_card.dart';
import '../../profile/data/profile_repository.dart';
import '../../settings/presentation/settings_screen.dart';
import '../../../services/billing_service.dart';

final activeTabProvider = StateProvider<int>((ref) => 0);

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  bool _reviewSheetShowing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // FinFlow Pro from Google Play: restores or ends Pro (step 8.1).
      unawaited(ref.read(billingProvider.notifier).start());
      await _checkSmsReview();
      await _setUpNotifications();
      unawaited(_refreshNavs());
    });
  }

  static const _notificationAskedKey = 'notification_permission_asked';

  /// Starts the notification service, opens the tab of a notification that
  /// launched the app, and asks once for permission (Android 13+), with a
  /// short explanation before the system prompt.
  Future<void> _setUpNotifications() async {
    try {
      final service = ref.read(notificationServiceProvider);
      final launchTarget = await service.init();
      if (launchTarget != null) _openTarget(launchTarget);
      await _closeMonthIfDue();
      await ref.read(dailyReminderSchedulerProvider).reschedule();
      await ref.read(billReminderSchedulerProvider).reschedule();

      if (await service.isPermitted()) return;
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_notificationAskedKey) ?? false) return;
      // Don't stack a dialog on the SMS review sheet; ask next time.
      if (_reviewSheetShowing || !mounted) return;

      final colors = context.colors;
      final turnOn = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSizes.radiusMd),
          ),
          title: Text(
            'Turn on budget alerts?',
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Text(
            'FinFlow can tell you the moment you go over today\'s spending '
            'limit, with a new limit that keeps the month on track. '
            'Alerts are about your budget only.',
            style: TextStyle(color: colors.textSecondary, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                'Not now',
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: ElevatedButton.styleFrom(backgroundColor: colors.primary),
              child: const Text(
                'Turn on',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      );
      await prefs.setBool(_notificationAskedKey, true);
      if (turnOn == true) await service.requestPermission();
    } catch (e) {
      debugPrint('Notification setup failed: $e');
    }
  }

  void _openTarget(NotificationTarget target) {
    ref.read(activeTabProvider.notifier).state = target.tabIndex;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkSmsReview();
      // EMIs and instalments that fell due while the app sat open.
      _postDue();
      _refreshNavs();
      // A new month may have started, and today's figures may have
      // changed (a new day, synced spending).
      _closeMonthIfDue().then(
        (_) => ref.read(dailyReminderSchedulerProvider).reschedule(),
      );
    }
  }

  /// Posts EMIs, investment instalments and recurring items that have
  /// fallen due, and reloads the screens when anything was posted.
  Future<void> _postDue() async {
    try {
      // Reviewed SMS text is kept on the phone for 30 days at most.
      unawaited(
        ref.read(appDatabaseProvider).forgetOldSmsText(DateTime.now()),
      );
      final posted = await ref.read(scheduledPostingProvider).postDue();
      if (posted == 0 || !mounted) return;
      await Future.wait([
        ref.read(transactionListProvider.notifier).refresh(),
        ref.read(accountListProvider.notifier).refresh(),
        ref.read(budgetListProvider.notifier).refresh(),
      ]);
    } catch (_) {
      // Best-effort; the background job and the next open retry.
    }
  }

  /// Mutual fund prices from AMFI, once a day, when a holding follows one.
  Future<void> _refreshNavs() async {
    final changed = await refreshNavsIfLinked(
      ref.read(fundNavRepositoryProvider),
    );
    if (changed > 0 && mounted) {
      await ref.read(investmentListProvider.notifier).refresh();
    }
  }

  /// Closes last month (final score, budgets carried over, new plan) on
  /// the first open of a new month; a no-op otherwise. Screens reload so
  /// the new month's figures show.
  Future<void> _closeMonthIfDue() async {
    final result = await ref.read(monthCloseProvider).runIfDue();
    if (result.closed.isEmpty || !mounted) return;
    ref.invalidate(budgetListProvider);
    ref.invalidate(healthScoreStatusProvider);
    ref.invalidate(dailyBudgetStatusProvider);
  }

  /// Auto-surfaces the SMS review sheet on app open/resume, but only once
  /// SMS detection has already been enabled (has real pending items to
  /// show) -- a permission this sensitive shouldn't be repeatedly prompted
  /// for on every resume. First-time enabling happens via the profile menu.
  Future<void> _checkSmsReview() async {
    if (!mounted || _reviewSheetShowing) return;
    final user = ref.read(authProvider);
    if (user == null) return;

    final device = ref.read(smsDeviceServiceProvider);
    if (!await device.hasPermission()) return;

    await device.scanInbox();
    device.startForegroundListening();

    final pending = await ref.read(smsRepositoryProvider).getPendingInbox();
    if (!mounted || pending.isEmpty || _reviewSheetShowing) return;

    _reviewSheetShowing = true;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const SmsReviewSheet(),
    );
    _reviewSheetShowing = false;
  }

  void _showAddTransaction(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const TransactionFormSheet(),
    );
  }

  void _showProfileMenu(BuildContext context, WidgetRef ref) {
    final user = ref.read(authProvider);
    if (user == null) return;

    showModalBottomSheet(
      context: context,
      // Deliberately transparent, not colors.surface: showModalBottomSheet's
      // backgroundColor is evaluated once at call time, not inside builder,
      // so a context.colors value baked in here would freeze at whatever
      // theme was active when the sheet opened and only pick up a live
      // theme change the *next* time the sheet is opened. The real surface
      // color is painted by the Container below instead, which is inside
      // builder and so re-evaluates colors on every theme change.
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        final colors = context.colors;
        final l10n = AppLocalizations.of(context)!;

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85,
            ),
            child: Material(
              // Material, not a plain Container/DecoratedBox: the ListTiles
              // below paint their background/ink splashes on the nearest
              // Material ancestor, and an opaque DecoratedBox in between
              // would hide those effects (Flutter warns on exactly this).
              color: colors.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppSizes.radiusLg),
              ),
              clipBehavior: Clip.antiAlias,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSizes.md),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // User Info Header
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 25,
                          backgroundColor: colors.primary,
                          backgroundImage: user.photoUrl.isNotEmpty
                              ? NetworkImage(user.photoUrl)
                              : null,
                          child: user.photoUrl.isEmpty
                              ? Text(
                                  initialOf(ref.read(displayNameProvider)),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                  ),
                                )
                              : null,
                        ),
                        AppSizes.w16,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                ref.read(displayNameProvider),
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                user.isGuest
                                    ? 'Guest · data on this phone'
                                    : user.email,
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: user.isGuest
                                ? colors.wants.withValues(alpha: 0.2)
                                : colors.savings.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            user.isGuest
                                ? l10n.profileGuestBadge
                                : l10n.profileCloudSyncBadge,
                            style: TextStyle(
                              color: user.isGuest
                                  ? colors.wants
                                  : colors.savings,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    AppSizes.h24,
                    Divider(color: colors.border, height: 1),
                    AppSizes.h12,

                    // Action Options
                    ListTile(
                      leading: Icon(
                        Icons.account_balance_wallet_rounded,
                        color: colors.primary,
                      ),
                      title: Text(
                        l10n.menuAccountsTitle,
                        style: TextStyle(color: colors.textPrimary),
                      ),
                      subtitle: Text(
                        l10n.menuAccountsSubtitle,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => const AccountsListScreen(),
                          ),
                        );
                      },
                    ),
                    ListTile(
                      leading: Icon(
                        Icons.savings_rounded,
                        color: colors.savings,
                      ),
                      title: Text(
                        l10n.menuGoalsTitle,
                        style: TextStyle(color: colors.textPrimary),
                      ),
                      subtitle: Text(
                        l10n.menuGoalsSubtitle,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => const GoalsListScreen(),
                          ),
                        );
                      },
                    ),
                    ListTile(
                      leading: Icon(
                        Icons.trending_up_rounded,
                        color: colors.primary,
                      ),
                      title: Text(
                        l10n.menuInvestmentsTitle,
                        style: TextStyle(color: colors.textPrimary),
                      ),
                      subtitle: Text(
                        l10n.menuInvestmentsSubtitle,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => const InvestmentsScreen(),
                          ),
                        );
                      },
                    ),
                    if (user.isGuest)
                      ListTile(
                        leading: Icon(
                          Icons.cloud_upload_rounded,
                          color: colors.primary,
                        ),
                        title: Text(
                          l10n.menuUpgradeTitle,
                          style: TextStyle(color: colors.textPrimary),
                        ),
                        subtitle: Text(
                          l10n.menuUpgradeSubtitle,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        onTap: () {
                          Navigator.pop(context);
                          context.go('/login', extra: true);
                        },
                      ),
                    ListTile(
                      leading: Icon(
                        Icons.mark_email_read_rounded,
                        color: colors.primary,
                      ),
                      title: Text(
                        l10n.menuSmsAutoTitle,
                        style: TextStyle(color: colors.textPrimary),
                      ),
                      subtitle: Text(
                        l10n.menuSmsAutoSubtitle,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          useSafeArea: true,
                          backgroundColor: Colors.transparent,
                          builder: (context) => const SmsReviewSheet(),
                        );
                      },
                    ),
                    ListTile(
                      leading: Icon(Icons.sms_rounded, color: colors.secondary),
                      title: Text(
                        l10n.menuSmsSandboxTitle,
                        style: TextStyle(color: colors.textPrimary),
                      ),
                      subtitle: Text(
                        l10n.menuSmsSandboxSubtitle,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          useSafeArea: true,
                          backgroundColor: Colors.transparent,
                          builder: (context) => const SmsSandboxSheet(),
                        );
                      },
                    ),
                    ListTile(
                      leading: Icon(
                        Icons.calculate_rounded,
                        color: colors.primary,
                      ),
                      title: Text(
                        l10n.menuDebtPlannerTitle,
                        style: TextStyle(color: colors.textPrimary),
                      ),
                      subtitle: Text(
                        l10n.menuDebtPlannerSubtitle,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          useSafeArea: true,
                          backgroundColor: Colors.transparent,
                          builder: (context) => const DebtPlannerSheet(),
                        );
                      },
                    ),
                    AppSizes.h12,
                    Divider(color: colors.border, height: 1),
                    ListTile(
                      leading: Icon(
                        Icons.settings_rounded,
                        color: colors.primary,
                      ),
                      title: Text(
                        'Settings',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        'Theme, language, notifications, data, sign out',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.of(this.context).push(
                          MaterialPageRoute(
                            builder: (_) => const SettingsScreen(),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<NotificationTarget?>(notificationTapProvider, (_, target) {
      if (target == null) return;
      _openTarget(target);
      ref.read(notificationTapProvider.notifier).state = null;
    });
    final activeTab = ref.watch(activeTabProvider);
    final user = ref.watch(authProvider);
    final name = ref.watch(displayNameProvider);
    final l10n = AppLocalizations.of(context)!;
    final colors = context.colors;

    final List<Widget> tabs = [
      const DashboardTab(),
      const TransactionsTab(),
      const BudgetTab(),
      const AnalyticsTab(),
    ];

    final tabTitles = [
      l10n.appTitleHome,
      l10n.appTitleTransactions,
      l10n.appTitleBudgets,
      l10n.appTitleAnalytics,
    ];

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        elevation: 0,
        title: Row(
          children: [
            Icon(Icons.auto_graph_rounded, color: colors.primary, size: 24),
            const SizedBox(width: 8),
            Text(
              // Home greets the user by the name in their profile.
              activeTab == 0 && name != 'Guest'
                  ? 'Hi, ${name.split(' ').first}'
                  : tabTitles[activeTab],
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 20,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: AppSizes.md),
            child: GestureDetector(
              onTap: () => _showProfileMenu(context, ref),
              child: CircleAvatar(
                radius: 18,
                backgroundColor: colors.border,
                backgroundImage:
                    user?.photoUrl != null && user!.photoUrl.isNotEmpty
                    ? NetworkImage(user.photoUrl)
                    : null,
                child: user?.photoUrl == null || user!.photoUrl.isEmpty
                    ? Text(
                        initialOf(name),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                        ),
                      )
                    : null,
              ),
            ),
          ),
        ],
      ),
      body: IndexedStack(index: activeTab, children: tabs),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showAddTransaction(context),
        backgroundColor: colors.primary,
        shape: const CircleBorder(),
        child: Container(
          width: 56,
          height: 56,
          decoration: const BoxDecoration(
            gradient: AppColors.primaryGradient,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.add, color: Colors.white, size: 28),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: BottomAppBar(
        color: colors.surface,
        shape: const CircularNotchedRectangle(),
        notchMargin: 8,
        padding: EdgeInsets.zero,
        height: 64,
        clipBehavior: Clip.antiAlias,
        // Two independent halves (rather than one Row with a fixed-width
        // gap) so the boundary between them always lands at the exact
        // center of the bar, matching where centerDocked positions the
        // FAB/notch -- a fixed gap can't do that when the item counts on
        // each side differ, since equal-flex items either side of a fixed
        // gap don't actually meet at the midpoint. Investments moved to the
        // profile menu (alongside Accounts/Goals) so this stays an even
        // 2-left/2-right split around the centered FAB.
        child: Row(
          children: [
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildBottomNavItem(
                    ref,
                    0,
                    Icons.dashboard_rounded,
                    l10n.navHome,
                  ),
                  _buildBottomNavItem(
                    ref,
                    1,
                    Icons.list_alt_rounded,
                    l10n.navLedger,
                  ),
                ],
              ),
            ),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildBottomNavItem(
                    ref,
                    2,
                    Icons.pie_chart_rounded,
                    l10n.navBudget,
                  ),
                  _buildBottomNavItem(
                    ref,
                    3,
                    Icons.insert_chart_rounded,
                    l10n.navCharts,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomNavItem(
    WidgetRef ref,
    int index,
    IconData icon,
    String label,
  ) {
    final activeTab = ref.watch(activeTabProvider);
    final isSelected = activeTab == index;
    final colors = context.colors;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSizes.radiusSm),
        onTap: () => ref.read(activeTabProvider.notifier).state = index,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color: isSelected ? colors.primary : colors.textSecondary,
                size: 22,
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? colors.primary : colors.textSecondary,
                  fontSize: 10,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
