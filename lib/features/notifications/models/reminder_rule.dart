import 'dart:math';

/// Direction of a reminder rule relative to the final deadline.
enum ReminderAnchor {
  /// N minutes/hours/days before the deadline.
  before,

  /// An absolute wall-clock instant picked by the user.
  exact,

  /// A relative delay from "now" (used by alarm snooze).
  after,
}

/// A single reminder rule the user (or the priority defaults) asked for.
///
/// Rules are pure data: they carry no timestamps, so they can be persisted,
/// edited, deduplicated and tested without any platform dependency.
class ReminderRule {
  const ReminderRule({
    required this.anchor,
    this.offset = Duration.zero,
    this.exactAt,
    this.isCustom = false,
    this.label,
  });

  /// A rule that fires [offset] before the task deadline.
  const ReminderRule.before(this.offset, {this.isCustom = false, this.label})
    : anchor = ReminderAnchor.before,
      exactAt = null;

  /// A rule that fires at an absolute date/time.
  const ReminderRule.exact(DateTime at, {this.isCustom = true, this.label})
    : anchor = ReminderAnchor.exact,
      offset = Duration.zero,
      exactAt = at;

  /// A rule that fires [offset] after the moment it was created.
  ///
  /// Only used for snooze, which is a timer-relative concept: "remind me again
  /// in 10 minutes" must not shift if the task deadline changes afterwards.
  const ReminderRule.after(this.offset, {this.label})
    : anchor = ReminderAnchor.after,
      exactAt = null,
      isCustom = true;

  final ReminderAnchor anchor;

  /// Offset used by [ReminderAnchor.before] and [ReminderAnchor.after].
  final Duration offset;

  /// Absolute instant used by [ReminderAnchor.exact].
  final DateTime? exactAt;

  /// True when the user added this rule manually instead of inheriting it from
  /// the priority defaults.
  final bool isCustom;

  /// Optional human readable override. When null a label is derived from the
  /// offset or the exact timestamp.
  final String? label;

  /// Stable identity of the rule's *intent*, used for deduplication.
  ///
  /// Two rules with the same key would produce the same reminder instant for a
  /// given deadline, so only one of them is kept.
  String get dedupeKey => switch (anchor) {
    ReminderAnchor.before => 'before:${offset.inMinutes}',
    ReminderAnchor.exact => 'exact:${exactAt?.millisecondsSinceEpoch ?? 0}',
    ReminderAnchor.after => 'after:${offset.inMinutes}',
  };

  Map<String, dynamic> toJson() => {
    'anchor': anchor.name,
    'offsetMinutes': offset.inMinutes,
    'exactAt': exactAt?.toIso8601String(),
    'isCustom': isCustom,
    'label': label,
  };

  factory ReminderRule.fromJson(Map<String, dynamic> json) {
    final anchor = ReminderAnchor.values.firstWhere(
      (a) => a.name == json['anchor'],
      orElse: () => ReminderAnchor.before,
    );
    final rawExact = json['exactAt'] as String?;
    return ReminderRule(
      anchor: anchor,
      offset: Duration(minutes: (json['offsetMinutes'] as num?)?.toInt() ?? 0),
      exactAt: rawExact == null ? null : DateTime.parse(rawExact).toLocal(),
      isCustom: json['isCustom'] as bool? ?? false,
      label: json['label'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReminderRule &&
      other.anchor == anchor &&
      other.offset == offset &&
      other.exactAt?.millisecondsSinceEpoch == exactAt?.millisecondsSinceEpoch;

  @override
  int get hashCode =>
      Object.hash(anchor, offset.inSeconds, exactAt?.millisecondsSinceEpoch);
}

/// Who owns a reminder's timestamp.
enum ReminderSource {
  /// Derived from the task priority's default intervals.
  automatic,

  /// Chosen by the user for this task.
  custom,

  /// A snooze of an earlier alarm.
  snooze;

  String get label => switch (this) {
    ReminderSource.automatic => 'Automatic',
    ReminderSource.custom => 'Custom',
    ReminderSource.snooze => 'Snooze',
  };
}

/// The alert style delivered to the user when a reminder fires.
enum ReminderAlertLevel {
  /// Heads-up notification with sound. Default for far-away reminders.
  notification,

  /// Notification + platform signal (sound/vibration per settings), no sound
  /// looping.
  alert,

  /// Continuous audible alarm + full screen alarm UI. Reserved for the
  /// reminders closest to the deadline.
  alarm;

  String get label => switch (this) {
    ReminderAlertLevel.notification => 'Notification',
    ReminderAlertLevel.alert => 'Alert',
    ReminderAlertLevel.alarm => 'Alarm',
  };
}

/// A concrete, resolved reminder instant for a task.
class ReminderOccurrence {
  const ReminderOccurrence({
    required this.taskId,
    required this.rule,
    required this.timestamp,
    required this.source,
    required this.alertLevel,
    required this.reason,
    required this.isLead,
  });

  final String taskId;
  final ReminderRule rule;
  final DateTime timestamp;
  final ReminderSource source;
  final ReminderAlertLevel alertLevel;

  /// Human readable "reminder reason" shown in notifications and the alarm UI.
  final String reason;

  /// True when this is the final reminder for the task (closest to the
  /// deadline). Used for history bookkeeping and for stopping an active alarm
  /// once the task is resolved.
  final bool isLead;

  /// Stable key for the occurrence. Rounding to the minute + the rule's intent
  /// means recomputing the schedule for the same task always yields the same
  /// key, which is what prevents duplicate notifications during recovery.
  String get occurrenceKey =>
      'pre:${rule.dedupeKey}@${timestamp.millisecondsSinceEpoch ~/ 60000}';

  /// Derives a deterministic 31-bit notification id from the occurrence key.
  ///
  /// The id is stable across app restarts and device reboots so Android
  /// replaces rather than duplicates an alarm with the same business identity.
  int get notificationId => taskmateNotificationId(occurrenceKey);

  @override
  String toString() =>
      'ReminderOccurrence($occurrenceKey, $alertLevel, $reason)';
}

/// FNV-1a hash mapped into the positive 31-bit range accepted by Android.
int taskmateNotificationId(String key, {int salt = 0}) {
  var hash = 0x811C9DC5 ^ salt;
  for (final unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7FFFFFFF;
  }
  // Android reserves 0 for some APIs; keep ids in 1..2^31-1.
  return hash == 0 ? 1 : hash;
}

/// Computes the alert level for a reminder based on its remaining lead time.
///
/// * <= [alarmWithin] of the deadline -> audible alarm
/// * <= [alertWithin] of the deadline -> alert (sound/vibration, no looping)
/// * otherwise -> plain notification
ReminderAlertLevel resolveAlertLevel(
  Duration lead, {
  Duration alarmWithin = const Duration(minutes: 30),
  Duration alertWithin = const Duration(hours: 6),
}) {
  if (lead <= alarmWithin) return ReminderAlertLevel.alarm;
  if (lead <= alertWithin) return ReminderAlertLevel.alert;
  return ReminderAlertLevel.notification;
}

/// Formats a lead time as "5 minutes before", "2 days before", "at 09:00".
String describeReminderRule(ReminderRule rule, DateTime deadline) {
  if (rule.label != null && rule.label!.trim().isNotEmpty) return rule.label!;
  switch (rule.anchor) {
    case ReminderAnchor.before:
      return '${formatLeadDuration(rule.offset)} before deadline';
    case ReminderAnchor.exact:
      final at = rule.exactAt;
      if (at == null) return 'At a specific time';
      final lead = deadline.difference(at);
      if (lead.isNegative) return 'After the deadline';
      return '${formatLeadDuration(lead)} before deadline';
    case ReminderAnchor.after:
      return 'In ${formatLeadDuration(rule.offset)} (snoozed)';
  }
}

/// Human readable, coarse duration ("1 day", "6 hours", "10 minutes").
String formatLeadDuration(Duration offset) {
  final d = offset.inDays;
  final h = offset.inHours.remainder(24);
  final m = offset.inMinutes.remainder(60);

  if (d > 0 && h == 0 && m == 0) return '$d ${d == 1 ? 'day' : 'days'}';
  if (d > 0) {
    final parts = <String>['$d ${d == 1 ? 'day' : 'days'}'];
    if (h > 0) parts.add('$h ${h == 1 ? 'hour' : 'hours'}');
    return parts.join(' ');
  }
  if (h > 0 && m == 0) return '$h ${h == 1 ? 'hour' : 'hours'}';
  if (h > 0) {
    return '$h ${h == 1 ? 'hour' : 'hours'} $m ${m == 1 ? 'minute' : 'minutes'}';
  }
  return '$m ${m == 1 ? 'minute' : 'minutes'}';
}

/// Produces a random-but-stable jitter in seconds for inexact scheduling.
///
/// Used only when exact alarms are not permitted: spreading inexact alarms
/// avoids a thundering herd of identical timestamps.
Duration inexactJitter(String key, {int maxSeconds = 300}) {
  if (maxSeconds <= 0) return Duration.zero;
  return Duration(seconds: taskmateNotificationId(key, salt: 7) % maxSeconds);
}

/// Convenience: smallest positive delta between two instants.
Duration difference(DateTimelinePoint a, DateTimelinePoint b) =>
    a.value.difference(b.value).abs();

/// Tiny wrapper that lets [difference] stay testable and explicit.
class DateTimelinePoint {
  const DateTimelinePoint(this.value);
  final DateTime value;
}

/// Clamps an offset to a sane range (0 < offset <= 60 days).
Duration clampReminderOffset(Duration offset) {
  const min = Duration(minutes: 1);
  const max = Duration(days: 60);
  if (offset < min) return min;
  if (offset > max) return max;
  return offset;
}

/// Rounds a [DateTime] down to whole minutes.
///
/// Notification ids are derived from minute-resolution timestamps, and the
/// platform schedules to second precision, so normalising here keeps ids and
/// displayed times consistent.
DateTime minutePrecision(DateTime value) =>
    DateTime(value.year, value.month, value.day, value.hour, value.minute);

/// Adds [days]/[hours]/[minutes] as a wall clock offset, preserving ordering.
Duration durationFromParts({int days = 0, int hours = 0, int minutes = 0}) =>
    Duration(days: days, hours: hours, minutes: minutes);

/// Guards against absurd inputs coming from free-text custom reminders.
int clampCustomMinutes(int minutes) => max(1, min(minutes, 60 * 24 * 60));
