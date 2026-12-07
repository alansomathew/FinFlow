import 'package:shared_preferences/shared_preferences.dart';

/// How many AI tip requests are left: Free 3 a week (Monday to Sunday),
/// Pro 20 a day. Counted on the phone.
class InsightQuota {
  InsightQuota(this._prefs, this._now);

  final SharedPreferences _prefs;
  final DateTime Function() _now;

  static const freePerWeek = 3;
  static const proPerDay = 20;
  static const _keyPeriod = 'ai_tips_period';
  static const _keyCount = 'ai_tips_count';

  /// '2026-W49' style for Free (weeks start Monday), 'YYYY-MM-DD' for Pro.
  String _period(bool pro) {
    final n = _now();
    final day = DateTime(n.year, n.month, n.day);
    if (pro) {
      return '${day.year}-${day.month.toString().padLeft(2, '0')}-'
          '${day.day.toString().padLeft(2, '0')}';
    }
    final monday = day.subtract(Duration(days: day.weekday - 1));
    return 'w${monday.year}-${monday.month}-${monday.day}';
  }

  int limit(bool pro) => pro ? proPerDay : freePerWeek;

  int used(bool pro) =>
      _prefs.getString(_keyPeriod) == _period(pro)
          ? (_prefs.getInt(_keyCount) ?? 0)
          : 0;

  int remaining(bool pro) => (limit(pro) - used(pro)).clamp(0, limit(pro));

  /// Takes one request if any are left; false otherwise.
  Future<bool> take(bool pro) async {
    if (remaining(pro) <= 0) return false;
    final period = _period(pro);
    final count = used(pro) + 1;
    await _prefs.setString(_keyPeriod, period);
    await _prefs.setInt(_keyCount, count);
    return true;
  }

  /// Gives a request back (the call failed, so it shouldn't count).
  Future<void> giveBack(bool pro) async {
    final count = used(pro);
    if (count > 0) await _prefs.setInt(_keyCount, count - 1);
  }
}
