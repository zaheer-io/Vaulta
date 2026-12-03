/// Local calendar date utilities for consistent transaction, budget, and
/// recurrence boundaries.
class VaultaDateUtils {
  const VaultaDateUtils._();

  static DateTime startOfDay(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  static DateTime endOfDay(DateTime date) =>
      DateTime(date.year, date.month, date.day, 23, 59, 59, 999);

  static DateTime startOfMonth(DateTime date) =>
      DateTime(date.year, date.month, 1);

  static DateTime endOfMonth(DateTime date) {
    final nextMonth = DateTime(date.year, date.month + 1, 1);
    final lastDay = nextMonth.subtract(const Duration(days: 1));
    return endOfDay(lastDay);
  }

  static DateTime startOfWeek(
    DateTime date, {
    int firstDayOfWeek = DateTime.monday,
  }) {
    final diff = (date.weekday - firstDayOfWeek + 7) % 7;
    return startOfDay(date.subtract(Duration(days: diff)));
  }

  static DateTime endOfWeek(
    DateTime date, {
    int firstDayOfWeek = DateTime.monday,
  }) {
    final start = startOfWeek(date, firstDayOfWeek: firstDayOfWeek);
    return endOfDay(start.add(const Duration(days: 6)));
  }

  static int daysInMonth(int year, int month) {
    final nextMonth = DateTime(year, month + 1, 1);
    return nextMonth.subtract(const Duration(days: 1)).day;
  }

  /// Adds [months] while clamping the day to the target month's length
  /// (e.g. Jan 31 + 1 month -> Feb 28 or Feb 29 in a leap year).
  static DateTime addMonthsClamped(DateTime date, int months) {
    final totalMonths = (date.year * 12 + (date.month - 1)) + months;
    final targetYear = totalMonths ~/ 12;
    final targetMonth = (totalMonths % 12) + 1;
    final maxDay = daysInMonth(targetYear, targetMonth);
    final targetDay = date.day > maxDay ? maxDay : date.day;
    return DateTime(
      targetYear,
      targetMonth,
      targetDay,
      date.hour,
      date.minute,
      date.second,
      date.millisecond,
    );
  }

  static bool isSameLocalDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

