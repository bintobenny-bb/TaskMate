import '../../tasks/models/task_enums.dart';

/// User-configurable reminder cadence.
///
/// Every interval the smart engine uses is stored here rather than hardcoded in
/// the UI or the task model, so changing a priority's cadence from Settings
/// immediately changes what gets scheduled.
class ReminderScheduleConfig {
  const ReminderScheduleConfig({
    this.priorityOffsets = defaultPriorityOffsets,
    this.alarmWithin = const Duration(minutes: 30),
    this.alertWithin = const Duration(hours: 6),
    this.customRemindersEnabled = true,
    this.allowSchedulingBeyondDeadline = false,
  });

  /// Minutes/hours before the deadline for each priority level.
  final Map<TaskPriority, List<Duration>> priorityOffsets;

  /// Reminders at or under this lead time are delivered as audible alarms.
  final Duration alarmWithin;

  /// Reminders at or under this lead time get sound/vibration but do not loop.
  final Duration alertWithin;

  /// When false, user-added custom reminders are ignored (automatic only).
  final bool customRemindersEnabled;

  /// Reserved for tasks whose reminders legitimately land after the deadline.
  final bool allowSchedulingBeyondDeadline;

  static const Map<TaskPriority, List<Duration>> defaultPriorityOffsets = {
    TaskPriority.low: [Duration(hours: 24), Duration(hours: 1)],
    TaskPriority.medium: [
      Duration(hours: 24),
      Duration(hours: 6),
      Duration(hours: 1),
    ],
    TaskPriority.high: [
      Duration(hours: 48),
      Duration(hours: 24),
      Duration(hours: 6),
      Duration(hours: 1),
      Duration(minutes: 30),
      Duration(minutes: 10),
    ],
    TaskPriority.urgent: [
      Duration(hours: 48),
      Duration(hours: 24),
      Duration(hours: 12),
      Duration(hours: 6),
      Duration(hours: 1),
      Duration(minutes: 30),
      Duration(minutes: 10),
      Duration(minutes: 5),
    ],
  };

  List<Duration> offsetsFor(TaskPriority priority) {
    final offsets = priorityOffsets[priority];
    if (offsets == null || offsets.isEmpty) {
      return defaultPriorityOffsets[priority]!;
    }
    final cleaned = offsets.where((o) => o.inMinutes > 0).toList()..sort();
    return cleaned.isEmpty ? defaultPriorityOffsets[priority]! : cleaned;
  }

  ReminderScheduleConfig copyWith({
    Map<TaskPriority, List<Duration>>? priorityOffsets,
    Duration? alarmWithin,
    Duration? alertWithin,
    bool? customRemindersEnabled,
    bool? allowSchedulingBeyondDeadline,
  }) {
    return ReminderScheduleConfig(
      priorityOffsets: priorityOffsets ?? this.priorityOffsets,
      alarmWithin: alarmWithin ?? this.alarmWithin,
      alertWithin: alertWithin ?? this.alertWithin,
      customRemindersEnabled:
          customRemindersEnabled ?? this.customRemindersEnabled,
      allowSchedulingBeyondDeadline:
          allowSchedulingBeyondDeadline ?? this.allowSchedulingBeyondDeadline,
    );
  }

  /// Replaces the offsets for a single priority.
  ReminderScheduleConfig withPriorityOffsets(
    TaskPriority priority,
    List<Duration> offsets,
  ) {
    return copyWith(
      priorityOffsets: {
        ...priorityOffsets,
        priority: List<Duration>.unmodifiable(offsets),
      },
    );
  }

  /// Returns to the factory cadence for one priority.
  ReminderScheduleConfig resetPriority(TaskPriority priority) {
    return withPriorityOffsets(priority, defaultPriorityOffsets[priority]!);
  }

  Map<String, dynamic> toJson() => {
    'priorityOffsets': {
      for (final entry in priorityOffsets.entries)
        entry.key.name: entry.value.map((d) => d.inMinutes).toList(),
    },
    'alarmWithinMinutes': alarmWithin.inMinutes,
    'alertWithinMinutes': alertWithin.inMinutes,
    'customRemindersEnabled': customRemindersEnabled,
    'allowSchedulingBeyondDeadline': allowSchedulingBeyondDeadline,
  };

  factory ReminderScheduleConfig.fromJson(Map<String, dynamic> json) {
    final rawOffsets = json['priorityOffsets'];
    final offsets = <TaskPriority, List<Duration>>{};
    if (rawOffsets is Map) {
      for (final priority in TaskPriority.values) {
        final raw = rawOffsets[priority.name];
        if (raw is List) {
          final minutes = raw.whereType<num>().map((e) => e.toInt()).toList();
          if (minutes.isNotEmpty) {
            offsets[priority] = minutes
                .where((m) => m > 0)
                .map((m) => Duration(minutes: m))
                .toList();
          }
        }
      }
    }

    int minutesOf(Object? value, int fallback) {
      final parsed = value is num ? value.toInt() : null;
      return parsed == null || parsed < 0 ? fallback : parsed;
    }

    return ReminderScheduleConfig(
      priorityOffsets: offsets.isEmpty
          ? defaultPriorityOffsets
          : {
              for (final priority in TaskPriority.values)
                priority:
                    offsets[priority] ?? defaultPriorityOffsets[priority]!,
            },
      alarmWithin: Duration(minutes: minutesOf(json['alarmWithinMinutes'], 30)),
      alertWithin: Duration(
        minutes: minutesOf(json['alertWithinMinutes'], 360),
      ),
      customRemindersEnabled: json['customRemindersEnabled'] as bool? ?? true,
      allowSchedulingBeyondDeadline:
          json['allowSchedulingBeyondDeadline'] as bool? ?? false,
    );
  }
}
