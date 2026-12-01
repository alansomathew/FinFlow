/// Formats a date as 'YYYY-MM' -- the key budgets and the SMS-parse counter
/// use to identify which calendar month a row belongs to. Shared in one
/// place so every caller agrees on the exact same format.
String monthKeyOf(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}';

/// Number of days in [date]'s calendar month (28-31). Day 0 of the next
/// month is the last day of this one, and DateTime rolls month 13 over
/// into January of the next year.
int daysInMonth(DateTime date) => DateTime(date.year, date.month + 1, 0).day;

/// Days left in [date]'s month, counting [date] itself -- so it is 1 on the
/// last day of the month and never 0. Used to spread the remaining budget
/// over the rest of the month.
int daysLeftInMonth(DateTime date) => daysInMonth(date) - date.day + 1;
