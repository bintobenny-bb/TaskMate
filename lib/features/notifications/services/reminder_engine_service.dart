import '../../tasks/models/task_enums.dart';
import '../../tasks/models/task_model.dart';
import '../models/reminder_record.dart';
import '../models/reminder_rule.dart';
import '../models/reminder_schedule_config.dart';
import 'reminder_planner.dart';

/// Pure calculation service for smart priority-based and custom reminders.
///
/// Phase 2 routes every calculation through [ReminderPlanner]; this service
/// keeps the Phase 1 API surface (used by the task editor preview, the details
/// screen and the reminder history) while delegating the actual rules.
class ReminderEngineService {
  const ReminderEngineService({
    ReminderPlanner planner = const ReminderPlanner(),
  }) : _planner = planner; // ignore: prefer_initializing_formals

  final ReminderPlanner _planner;

  ReminderPlanner get planner => _planner;

  /// Computes future reminder timestamps for [task] relative to [now].
  ///
  /// Kept for backward compatibility with Phase 1 widgets. New code should use
  /// [planOccurrencesForTask] which carries alert level and stable ids.
  List<({DateTime timestamp, String sourceLabel})> calculateScheduleForTask(
    TaskItem task, {
    DateTime? now,
    ReminderScheduleConfig config = const ReminderScheduleConfig(),
  }) {
    final occurrences = planOccurrencesForTask(
      task,
      now: now ?? DateTime.now(),
      config: config,
    );
    return [
      for (final occurrence in occurrences)
        (
          timestamp: occurrence.timestamp,
          sourceLabel: occurrence.source == ReminderSource.automatic
              ? 'Smart (${task.priority.label})'
              : (occurrence.source == ReminderSource.snooze
                    ? occurrence.rule.label ?? 'Snooze'
                    : 'Custom (${formatLeadDuration(_leadOf(task, occurrence))})'),
        ),
    ];
  }

  /// Full reminder plan for a single task.
  List<ReminderOccurrence> planOccurrencesForTask(
    TaskItem task, {
    required DateTime now,
    ReminderScheduleConfig config = const ReminderScheduleConfig(),
  }) {
    return _planner.planForTask(task, now: now, config: config);
  }

  /// Full reminder plan for many tasks, sorted by delivery time.
  List<ReminderOccurrence> planForTasks(
    List<TaskItem> tasks, {
    required DateTime now,
    ReminderScheduleConfig config = const ReminderScheduleConfig(),
  }) {
    final all = <ReminderOccurrence>[
      for (final task in tasks)
        ..._planner.planForTask(task, now: now, config: config),
    ];
    all.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return all;
  }

  static Duration _leadOf(TaskItem task, ReminderOccurrence occurrence) =>
      task.dueDateTime.difference(occurrence.timestamp);

  /// Generates in-app reminder history records across all [tasks].
  ///
  /// These are *calculated* upcoming reminders plus completed/overdue markers.
  /// Delivered notifications are tracked separately by the coordinator so the
  /// history screen can distinguish "scheduled" from "delivered".
  List<ReminderRecord> buildInAppReminderRecords(
    List<TaskItem> tasks, {
    DateTime? now,
    Set<String> acknowledgedIds = const {},
    ReminderScheduleConfig config = const ReminderScheduleConfig(),
  }) {
    final reference = now ?? DateTime.now();
    final records = <ReminderRecord>[];

    for (final task in tasks) {
      final effective = task.effectiveStatus(reference);

      if (effective == TaskStatus.completed) {
        final completedTime = task.completedAt ?? task.updatedAt;
        final id =
            'completed_${task.id}_${completedTime.millisecondsSinceEpoch}';
        records.add(
          ReminderRecord(
            id: id,
            taskId: task.id,
            taskTitle: task.title,
            priority: task.priority,
            category: task.category,
            scheduledAt: completedTime,
            dueDateTime: task.dueDateTime,
            kind: ReminderRecordKind.completed,
            description: 'Task completed. Pending reminders cleared.',
            isAcknowledged: acknowledgedIds.contains(id),
          ),
        );
        continue;
      }

      if (effective == TaskStatus.overdue) {
        final id =
            'overdue_${task.id}_${task.dueDateTime.millisecondsSinceEpoch}';
        records.add(
          ReminderRecord(
            id: id,
            taskId: task.id,
            taskTitle: task.title,
            priority: task.priority,
            category: task.category,
            scheduledAt: task.dueDateTime,
            dueDateTime: task.dueDateTime,
            kind: ReminderRecordKind.overdue,
            description: 'Deadline passed. Reschedule or mark complete.',
            isAcknowledged: acknowledgedIds.contains(id),
          ),
        );
        continue;
      }

      final plan = planOccurrencesForTask(task, now: reference, config: config);
      for (final occurrence in plan) {
        final isSoon =
            occurrence.timestamp.difference(reference) <=
            const Duration(hours: 2);
        final id = _recordIdFor(occurrence);
        final reasonLabel = switch (occurrence.source) {
          ReminderSource.automatic => 'Smart (${task.priority.label})',
          ReminderSource.custom => 'Custom',
          ReminderSource.snooze => 'Snooze',
        };
        records.add(
          ReminderRecord(
            id: id,
            taskId: task.id,
            taskTitle: task.title,
            priority: task.priority,
            category: task.category,
            scheduledAt: occurrence.timestamp,
            dueDateTime: task.dueDateTime,
            kind: isSoon
                ? ReminderRecordKind.dueSoon
                : ReminderRecordKind.upcoming,
            description:
                '$reasonLabel reminder • ${occurrence.reason} • ${occurrence.alertLevel.label}',
            isAcknowledged: acknowledgedIds.contains(id),
          ),
        );
      }
    }

    records.sort((a, b) {
      final orderA = _kindSortOrder(a.kind);
      final orderB = _kindSortOrder(b.kind);
      if (orderA != orderB) return orderA.compareTo(orderB);
      if (a.kind == ReminderRecordKind.completed) {
        return b.scheduledAt.compareTo(a.scheduledAt);
      }
      return a.scheduledAt.compareTo(b.scheduledAt);
    });

    return records;
  }

  /// Stable id shared with the coordinator's delivery records.
  static String _recordIdFor(ReminderOccurrence occurrence) =>
      'rem_${occurrence.notificationId}';

  static int _kindSortOrder(ReminderRecordKind kind) => switch (kind) {
    ReminderRecordKind.overdue => 0,
    ReminderRecordKind.dueSoon => 1,
    ReminderRecordKind.upcoming => 2,
    ReminderRecordKind.completed => 3,
  };

  static String formatOffsetLabel(Duration offset) =>
      '${formatLeadDuration(offset)} before';
}
