/// Visual urgency state derived from remaining time until deadline.
enum CountdownUrgency {
  completed,
  normal,
  approaching,
  critical,
  overdue,
}

/// Structured countdown result for UI badges and detail panels.
class CountdownInfo {
  const CountdownInfo({
    required this.remaining,
    required this.isOverdue,
    required this.urgency,
    required this.formattedText,
    required this.compactText,
    required this.days,
    required this.hours,
    required this.minutes,
    required this.seconds,
  });

  final Duration remaining;
  final bool isOverdue;
  final CountdownUrgency urgency;
  final String formattedText;
  final String compactText;
  final int days;
  final int hours;
  final int minutes;
  final int seconds;
}

/// Calculates live countdown strings and urgency thresholds.
///
/// NOTE: This utility only formats UI countdown state while the app is open.
/// Actual background notifications belong to the Phase 2 notification service.
abstract final class CountdownUtils {
  static CountdownInfo compute({
    required DateTime dueDateTime,
    required DateTime now,
    bool isCompleted = false,
  }) {
    if (isCompleted) {
      return const CountdownInfo(
        remaining: Duration.zero,
        isOverdue: false,
        urgency: CountdownUrgency.completed,
        formattedText: 'Completed',
        compactText: 'Done',
        days: 0,
        hours: 0,
        minutes: 0,
        seconds: 0,
      );
    }

    final diff = dueDateTime.difference(now);
    final isOverdue = diff.isNegative;
    final abs = diff.abs();

    final days = abs.inDays;
    final hours = abs.inHours.remainder(24);
    final minutes = abs.inMinutes.remainder(60);
    final seconds = abs.inSeconds.remainder(60);

    final urgency = _resolveUrgency(diff);
    final formatted = _formatLong(
      isOverdue: isOverdue,
      days: days,
      hours: hours,
      minutes: minutes,
      seconds: seconds,
    );
    final compact = _formatCompact(
      isOverdue: isOverdue,
      days: days,
      hours: hours,
      minutes: minutes,
      seconds: seconds,
    );

    return CountdownInfo(
      remaining: diff,
      isOverdue: isOverdue,
      urgency: urgency,
      formattedText: formatted,
      compactText: compact,
      days: days,
      hours: hours,
      minutes: minutes,
      seconds: seconds,
    );
  }

  static CountdownUrgency _resolveUrgency(Duration diff) {
    if (diff.isNegative) return CountdownUrgency.overdue;
    if (diff <= const Duration(hours: 2)) return CountdownUrgency.critical;
    if (diff <= const Duration(hours: 24)) return CountdownUrgency.approaching;
    return CountdownUrgency.normal;
  }

  static String _plural(int value, String singular) =>
      '$value $singular${value == 1 ? '' : 's'}';

  static String _formatLong({
    required bool isOverdue,
    required int days,
    required int hours,
    required int minutes,
    required int seconds,
  }) {
    final parts = <String>[];
    if (days > 0) {
      parts.add(_plural(days, 'Day'));
      parts.add(_plural(hours, 'Hour'));
      parts.add(_plural(minutes, 'Minute'));
    } else if (hours > 0) {
      parts.add(_plural(hours, 'Hour'));
      parts.add(_plural(minutes, 'Minute'));
      parts.add(_plural(seconds, 'Second'));
    } else if (minutes > 0) {
      parts.add(_plural(minutes, 'Minute'));
      parts.add(_plural(seconds, 'Second'));
    } else {
      parts.add(_plural(seconds, 'Second'));
    }

    final joined = parts.join(' ');
    return isOverdue ? 'Overdue by $joined' : '$joined Remaining';
  }

  static String _formatCompact({
    required bool isOverdue,
    required int days,
    required int hours,
    required int minutes,
    required int seconds,
  }) {
    final prefix = isOverdue ? 'Overdue ' : '';
    if (days > 0) return '$prefix${days}d ${hours}h ${minutes}m';
    if (hours > 0) return '$prefix${hours}h ${minutes}m ${seconds}s';
    if (minutes > 0) return '$prefix${minutes}m ${seconds}s';
    return '$prefix${seconds}s';
  }
}
