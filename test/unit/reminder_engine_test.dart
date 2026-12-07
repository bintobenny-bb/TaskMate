import 'package:flutter_test/flutter_test.dart';

import 'package:taskmate/features/notifications/models/reminder_record.dart';
import 'package:taskmate/features/notifications/models/reminder_rule.dart';
import 'package:taskmate/features/notifications/models/reminder_schedule_config.dart';
import 'package:taskmate/features/notifications/services/reminder_engine_service.dart';
import 'package:taskmate/features/tasks/models/task_enums.dart';
import 'package:taskmate/features/tasks/models/task_model.dart';

void main() {
  const engine = ReminderEngineService();
  final now = DateTime(2026, 12, 3, 12, 0);

  TaskItem buildTask({
    String id = 'task_1',
    TaskPriority priority = TaskPriority.high,
    ReminderMode reminderMode = ReminderMode.automatic,
    TaskStatus status = TaskStatus.pending,
    DateTime? dueDateTime,
    List<int> customMinutes = const [60],
    List<DateTime> customTimes = const [],
  }) {
    return TaskItem(
      id: id,
      title: 'Apply Leave',
      category: 'Work',
      priority: priority,
      dueDateTime: dueDateTime ?? now.add(const Duration(days: 3)),
      status: status,
      reminderMode: reminderMode,
      customReminderMinutes: customMinutes,
      customReminderTimes: customTimes,
      createdAt: now,
      updatedAt: now,
    );
  }

  group('ReminderEngineService & ReminderPlanner', () {
    test('schedules exact default counts for Low, Medium, High, Urgent', () {
      expect(
        engine.planOccurrencesForTask(
          buildTask(priority: TaskPriority.low),
          now: now,
        ).length,
        2,
      );
      expect(
        engine.planOccurrencesForTask(
          buildTask(priority: TaskPriority.medium),
          now: now,
        ).length,
        3,
      );
      expect(
        engine.planOccurrencesForTask(
          buildTask(priority: TaskPriority.high),
          now: now,
        ).length,
        6,
      );
      expect(
        engine.planOccurrencesForTask(
          buildTask(priority: TaskPriority.urgent),
          now: now,
        ).length,
        8,
      );
    });

    test('honors configurable priority schedule overrides', () {
      const customConfig = ReminderScheduleConfig(
        priorityOffsets: {
          TaskPriority.low: [Duration(minutes: 45)],
        },
      );
      final plan = engine.planOccurrencesForTask(
        buildTask(priority: TaskPriority.low),
        now: now,
        config: customConfig,
      );

      expect(plan.length, 1);
      expect(
        plan.first.timestamp,
        now.add(const Duration(days: 3)).subtract(const Duration(minutes: 45)),
      );
      expect(plan.first.alertLevel, ReminderAlertLevel.alert);
    });

    test('skips reminders that are already in the past', () {
      final task = buildTask(
        priority: TaskPriority.high,
        dueDateTime: now.add(const Duration(hours: 2)),
      );
      final plan = engine.planOccurrencesForTask(task, now: now);

      // Only 1h, 30m, 10m remain in the future.
      expect(plan.length, 3);
      expect(plan.last.alertLevel, ReminderAlertLevel.alarm);
      expect(plan.last.isLead, isTrue);
    });

    test('supports custom exact DateTimes and deduplicates against offsets', () {
      final due = now.add(const Duration(days: 2));
      final duplicateExact = due.subtract(const Duration(hours: 1));
      final uniqueExact = due.subtract(const Duration(hours: 3));

      final task = buildTask(
        priority: TaskPriority.low, // 24h and 1h
        dueDateTime: due,
        reminderMode: ReminderMode.both,
        customMinutes: const [60, 180], // 60m duplicates 1h
        customTimes: [duplicateExact, uniqueExact], // both already present
      );
      final plan = engine.planOccurrencesForTask(task, now: now);

      expect(plan.length, 3); // 24h, 3h, 1h
    });

    test('recalculates schedule when deadline or priority changes', () {
      final initial = buildTask(
        priority: TaskPriority.low,
        dueDateTime: now.add(const Duration(hours: 30)),
      );
      final initialPlan = engine.planOccurrencesForTask(initial, now: now);
      expect(initialPlan.length, 2);

      final updatedPriority = initial.copyWith(priority: TaskPriority.urgent);
      final urgentPlan = engine.planOccurrencesForTask(updatedPriority, now: now);
      expect(urgentPlan.length, 7); // 48h is past, 7 remaining

      final closerDeadline = updatedPriority.copyWith(
        dueDateTime: now.add(const Duration(minutes: 20)),
      );
      final closerPlan = engine.planOccurrencesForTask(closerDeadline, now: now);
      expect(closerPlan.length, 2); // 10m and 5m
    });

    test('generates snooze occurrence relative to now', () {
      final task = buildTask(
        priority: TaskPriority.urgent,
        dueDateTime: now.add(const Duration(minutes: 15)),
      );
      final original = engine.planOccurrencesForTask(task, now: now).last;
      final snoozed = engine.planner.snoozeOccurrence(
        original: original,
        task: task,
        delay: const Duration(minutes: 10),
        now: now,
      );

      expect(snoozed.source, ReminderSource.snooze);
      expect(snoozed.timestamp, now.add(const Duration(minutes: 10)));
      expect(snoozed.alertLevel, ReminderAlertLevel.alarm);
      expect(snoozed.notificationId, isNot(original.notificationId));
    });

    test('plans multiple tasks chronologically with unique notification IDs', () {
      final t1 = buildTask(
        id: 't1',
        priority: TaskPriority.low,
        dueDateTime: now.add(const Duration(hours: 5)),
      );
      final t2 = buildTask(
        id: 't2',
        priority: TaskPriority.medium,
        dueDateTime: now.add(const Duration(hours: 4)),
      );
      final all = engine.planForTasks([t1, t2], now: now);
      expect(all.length, 2); // t2 @ +3h, t1 @ +4h
      expect(all.first.taskId, 't2');
      expect(all.last.taskId, 't1');
    });

    test('returns empty schedule when completed or ReminderMode.none', () {
      expect(
        engine.calculateScheduleForTask(
          buildTask(status: TaskStatus.completed),
          now: now,
        ),
        isEmpty,
      );
      expect(
        engine.calculateScheduleForTask(
          buildTask(reminderMode: ReminderMode.none),
          now: now,
        ),
        isEmpty,
      );
    });

    test('builds overdue record when deadline has passed', () {
      final overdueTask = buildTask(
        dueDateTime: now.subtract(const Duration(minutes: 30)),
      );
      final records = engine.buildInAppReminderRecords([overdueTask], now: now);

      expect(records.length, 1);
      expect(records.first.kind, ReminderRecordKind.overdue);
    });
  });
}
