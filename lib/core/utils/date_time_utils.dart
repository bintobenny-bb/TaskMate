import 'package:intl/intl.dart';

/// Date and time formatting and comparison helpers.
abstract final class DateTimeUtils {
  static final DateFormat _dateFormat = DateFormat('EEE, d MMM yyyy');
  static final DateFormat _shortDateFormat = DateFormat('d MMM yyyy');
  static final DateFormat _monthYearFormat = DateFormat('MMMM yyyy');
  static final DateFormat _timeFormat = DateFormat('h:mm a');
  static final DateFormat _dateTimeFormat = DateFormat('d MMM yyyy, h:mm a');
  static final DateFormat _dashboardDateFormat = DateFormat('EEEE, d MMMM yyyy');

  static String formatDate(DateTime dt) => _dateFormat.format(dt);

  static String formatShortDate(DateTime dt) => _shortDateFormat.format(dt);

  static String formatMonthYear(DateTime dt) => _monthYearFormat.format(dt);

  static String formatTime(DateTime dt) => _timeFormat.format(dt);

  static String formatDateTime(DateTime dt) => _dateTimeFormat.format(dt);

  static String formatDashboardDate(DateTime dt) =>
      _dashboardDateFormat.format(dt);

  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static bool isToday(DateTime dt, [DateTime? reference]) {
    final now = reference ?? DateTime.now();
    return isSameDay(dt, now);
  }

  static String formatRelativeDateLabel(DateTime dt, [DateTime? reference]) {
    final now = reference ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final diffDays = target.difference(today).inDays;

    if (diffDays == 0) return 'Today';
    if (diffDays == 1) return 'Tomorrow';
    if (diffDays == -1) return 'Yesterday';
    return formatShortDate(dt);
  }

  static String greetingForHour(int hour) {
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }
}
