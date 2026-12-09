import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;

/// The three kinds of notification FinFlow sends. Each is its own Android
/// channel, so the user can silence one (say, the daily ones) in system
/// settings without losing the others.
enum NotificationChannelKind {
  /// Overspend and envelope alerts: something needs attention now.
  alerts(
    id: 'finflow_alerts',
    name: 'Budget alerts',
    description: 'When you go over today\'s limit or a budget envelope.',
    importance: Importance.high,
  ),

  /// Morning "today's budget" reminder.
  daily(
    id: 'finflow_daily',
    name: 'Daily budget',
    description: 'Your spending limit for the day, each morning.',
    importance: Importance.defaultImportance,
  ),

  /// Evening and monthly summaries.
  summaries(
    id: 'finflow_summaries',
    name: 'Summaries',
    description: 'How the day or month went, and what is left.',
    importance: Importance.low,
  );

  const NotificationChannelKind({
    required this.id,
    required this.name,
    required this.description,
    required this.importance,
  });

  final String id;
  final String name;
  final String description;
  final Importance importance;
}

/// Where a tapped notification should take the user: one of the home
/// screen's tabs. Sent as the notification payload.
enum NotificationTarget {
  dashboard(0),
  transactions(1),
  budget(2),
  analytics(3);

  const NotificationTarget(this.tabIndex);

  /// Index in the home screen's bottom navigation.
  final int tabIndex;

  /// The target named by [payload], or null when it names none (older or
  /// unknown payloads simply open the app where it was).
  static NotificationTarget? fromPayload(String? payload) {
    for (final target in values) {
      if (target.name == payload) return target;
    }
    return null;
  }
}

/// Sends local notifications. An interface so tests and later alert logic
/// can use a fake instead of the real plugin.
abstract class NotificationService {
  /// Sets up channels and tap handling. Safe to call more than once.
  /// Returns the target of the notification that launched the app, if any.
  Future<NotificationTarget?> init();

  /// Whether notifications are currently allowed for this app.
  Future<bool> isPermitted();

  /// Shows the system permission prompt (Android 13+). True if allowed.
  Future<bool> requestPermission();

  Future<void> show({
    required int id,
    required NotificationChannelKind channel,
    required String title,
    required String body,
    NotificationTarget? target,
  });

  /// Shows a notification at [at] (local time; a few minutes late is
  /// fine, so no exact-alarm permission is needed). Kept across a phone
  /// restart. Scheduling the same [id] again replaces it.
  Future<void> schedule({
    required int id,
    required NotificationChannelKind channel,
    required String title,
    required String body,
    required DateTime at,
    NotificationTarget? target,
  });

  Future<void> cancel(int id);
}

/// [NotificationService] backed by flutter_local_notifications.
class LocalNotificationService implements NotificationService {
  LocalNotificationService({required this.onTap});

  /// Called when the user taps a notification while the app is running.
  final void Function(NotificationTarget target) onTap;

  final _plugin = FlutterLocalNotificationsPlugin();
  Future<NotificationTarget?>? _ready;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<NotificationTarget?> init() => _ready ??= _init();

  Future<NotificationTarget?> _init() async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        // One-colour status bar icon (res/drawable/ic_stat_finflow.xml);
        // the full-colour launcher icon shows as a white square there.
        android: AndroidInitializationSettings('@drawable/ic_stat_finflow'),
      ),
      onDidReceiveNotificationResponse: (response) {
        final target = NotificationTarget.fromPayload(response.payload);
        if (target != null) onTap(target);
      },
    );

    final android = _android;
    if (android != null) {
      for (final kind in NotificationChannelKind.values) {
        await android.createNotificationChannel(
          AndroidNotificationChannel(
            kind.id,
            kind.name,
            description: kind.description,
            importance: kind.importance,
          ),
        );
      }
    }

    // A tap that started the app isn't delivered to the callback above.
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      return NotificationTarget.fromPayload(
        launch!.notificationResponse?.payload,
      );
    }
    return null;
  }

  @override
  Future<bool> isPermitted() async {
    await init();
    return await _android?.areNotificationsEnabled() ?? false;
  }

  @override
  Future<bool> requestPermission() async {
    await init();
    return await _android?.requestNotificationsPermission() ?? false;
  }

  @override
  Future<void> show({
    required int id,
    required NotificationChannelKind channel,
    required String title,
    required String body,
    NotificationTarget? target,
  }) async {
    await init();
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: _details(channel, body),
        payload: target?.name,
      );
    } catch (e) {
      // A notification failing must never break the save that caused it.
      debugPrint('Notification $id not shown: $e');
    }
  }

  @override
  Future<void> schedule({
    required int id,
    required NotificationChannelKind channel,
    required String title,
    required String body,
    required DateTime at,
    NotificationTarget? target,
  }) async {
    await init();
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        // An absolute instant, so UTC needs no time-zone database.
        scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
        notificationDetails: _details(channel, body),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: target?.name,
      );
    } catch (e) {
      debugPrint('Notification $id not scheduled: $e');
    }
  }

  NotificationDetails _details(NotificationChannelKind channel, String body) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        channel.id,
        channel.name,
        channelDescription: channel.description,
        icon: 'ic_stat_finflow',
        // FinFlow indigo for the icon and accents.
        color: const Color(0xFF6366F1),
        importance: channel.importance,
        priority: channel.importance == Importance.high
            ? Priority.high
            : Priority.defaultPriority,
        styleInformation: BigTextStyleInformation(body),
      ),
    );
  }

  @override
  Future<void> cancel(int id) async {
    await init();
    await _plugin.cancel(id: id);
  }
}

/// The notification a user tapped, waiting for the home screen to open
/// its tab. The home screen sets it back to null once handled.
final notificationTapProvider = StateProvider<NotificationTarget?>(
  (ref) => null,
);

final notificationServiceProvider = Provider<NotificationService>((ref) {
  return LocalNotificationService(
    onTap: (target) =>
        ref.read(notificationTapProvider.notifier).state = target,
  );
});
