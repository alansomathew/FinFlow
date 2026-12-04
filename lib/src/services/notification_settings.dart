import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The quiet window, in minutes after midnight. It may wrap past midnight
/// (the usual case: 22:00 → 07:00).
class QuietHours {
  const QuietHours(this.startMinute, this.endMinute);

  /// 22:00 to 07:00.
  static const standard = QuietHours(22 * 60, 7 * 60);

  final int startMinute;
  final int endMinute;

  TimeOfDay get start =>
      TimeOfDay(hour: startMinute ~/ 60, minute: startMinute % 60);
  TimeOfDay get end => TimeOfDay(hour: endMinute ~/ 60, minute: endMinute % 60);

  /// Whether [time] falls in the window. Equal start and end means no
  /// quiet hours.
  bool contains(DateTime time) {
    final m = time.hour * 60 + time.minute;
    if (startMinute == endMinute) return false;
    if (startMinute < endMinute) return m >= startMinute && m < endMinute;
    return m >= startMinute || m < endMinute;
  }
}

/// Alert settings shown in Settings → Notifications. Stored on the phone.
class NotificationSettings {
  const NotificationSettings({
    this.alertsOn = true,
    this.quietHours = QuietHours.standard,
  });

  /// Overspend and budget-envelope alerts.
  final bool alertsOn;
  final QuietHours quietHours;

  static const alertsKey = 'alerts_on';
  static const quietStartKey = 'quiet_start_minute';
  static const quietEndKey = 'quiet_end_minute';

  static Future<NotificationSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return NotificationSettings(
      alertsOn: prefs.getBool(alertsKey) ?? true,
      quietHours: QuietHours(
        prefs.getInt(quietStartKey) ?? QuietHours.standard.startMinute,
        prefs.getInt(quietEndKey) ?? QuietHours.standard.endMinute,
      ),
    );
  }

  static Future<void> setAlertsOn(bool on) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(alertsKey, on);
  }

  static Future<void> setQuietHours(QuietHours hours) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(quietStartKey, hours.startMinute);
    await prefs.setInt(quietEndKey, hours.endMinute);
  }
}

final notificationSettingsProvider = FutureProvider<NotificationSettings>(
  (ref) => NotificationSettings.load(),
);
