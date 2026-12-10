/// Formats a date as 'YYYY-MM' -- the key budgets and the SMS-parse counter
/// use to identify which calendar month a row belongs to. Shared in one
/// place so every caller agrees on the exact same format.
String monthKeyOf(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}';

/// Number of days in [date]'s calendar month (28-31). Day 0 of the next
/// month is the last day of this one, and DateTime rolls month 13 over
/// into January of the next year.
int daysInMonth(DateTime date) => DateTime(date.year, date.month + 1, 0).day;

/// Days left in [date]'s budget month, counting [date] itself -- so it is
/// 1 on the last day and never 0. Used to spread the remaining budget over
/// the rest of the month. A calendar month unless budgets start on another
/// day ([budgetStartDay]).
int daysLeftInMonth(DateTime date) =>
    budgetMonthLength(date) - budgetDayOf(date) + 1;

/// The day of the month budgets start on, 1 to 28 (1: calendar months).
/// Someone paid on the 25th can run their budget from the 25th to the
/// 24th. Loaded from settings at start-up (main and the background job)
/// and changed in Settings; plain functions read it, so every screen and
/// job agrees on the same periods.
int budgetStartDay = 1;

/// The budget month [date] belongs to, as 'YYYY-MM'. A period is named
/// after the month it ends in: with a start day of 25, 25 Nov to 24 Dec is
/// the December budget ('2026-12'), so salary paid at the end of November
/// funds December.
String budgetMonthOf(DateTime date) {
  if (budgetStartDay <= 1 || date.day < budgetStartDay) {
    return monthKeyOf(date);
  }
  return monthKeyOf(DateTime(date.year, date.month + 1));
}

/// The first day of budget month [key] and the first day after it.
({DateTime start, DateTime end}) budgetMonthRange(String key) {
  final parts = key.split('-');
  final y = int.parse(parts[0]);
  final m = int.parse(parts[1]);
  if (budgetStartDay <= 1) {
    return (start: DateTime(y, m), end: DateTime(y, m + 1));
  }
  return (
    start: DateTime(y, m - 1, budgetStartDay),
    end: DateTime(y, m, budgetStartDay),
  );
}

int _daysBetween(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// Days in the budget month [date] falls in.
int budgetMonthLength(DateTime date) {
  final r = budgetMonthRange(budgetMonthOf(date));
  return _daysBetween(r.start, r.end);
}

/// Which day of its budget month [date] is (1 = the first day).
int budgetDayOf(DateTime date) =>
    _daysBetween(budgetMonthRange(budgetMonthOf(date)).start, date) + 1;

/// [key] moved by [by] months: shiftMonthKey('2026-01', -1) is '2025-12'.
String shiftMonthKey(String key, int by) {
  final parts = key.split('-');
  return monthKeyOf(DateTime(int.parse(parts[0]), int.parse(parts[1]) + by));
}

/// '25 Nov – 24 Dec' for budget month [key], or null for calendar months.
String? budgetMonthSpan(String key) {
  if (budgetStartDay <= 1) return null;
  const names = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final r = budgetMonthRange(key);
  final last = r.end.subtract(const Duration(days: 1));
  return '${r.start.day} ${names[r.start.month - 1]} – '
      '${last.day} ${names[last.month - 1]}';
}
