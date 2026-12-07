import '../../tasks/models/task_enums.dart';
import '../../tasks/models/task_model.dart';
import '../models/reminder_rule.dart';
import '../models/reminder_schedule_config.dart';

/// Pure reminder planning engine (no Flutter, no platform, no I/O).
///
/// Every scheduling decision in TaskMate — priority cadence, custom offsets,
/// task-scoped exact times, deduplication, past-reminder skipping and snooze —
/// is resolved here so it can be unit tested exhaustively and reused by the
/// Android coordinator without duplicating rules.
class ReminderPlanner {
  const ReminderPlanner();

  /// Resolves the raw rules a task asks for, before any time filtering.
  ///
  /// Automatic rules come from the priority cadence, custom rules come from the
  /// task (`customReminderMinutes` offsets plus task-scoped exact times). The
  /// `ReminderMode` decides which families are active; identical rules are
  /// merged so "Auto + Custom" never double-schedules the same instant.
  List<ReminderRule> rulesForTask(
    TaskItem task,
    ReminderScheduleConfig config,
  ) {
    if (task.isCompleted || task.reminderMode == ReminderMode.none) {
      return const [];
    }

    final rules = <ReminderRule>[];

    final wantsAutomatic =
        task.reminderMode == ReminderMode.automatic ||
        task.reminderMode == ReminderMode.both;
    final wantsCustom =
        (task.reminderMode == ReminderMode.custom ||
            task.reminderMode == ReminderMode.both) &&
        config.customRemindersEnabled;

    if (wantsAutomatic) {
      for (final offset in config.offsetsFor(task.priority)) {
        rules.add(ReminderRule.before(offset));
      }
    }

    if (wantsCustom) {
      for (final minutes in task.customReminderMinutes) {
        if (minutes <= 0) continue;
        rules.add(
          ReminderRule.before(
            clampReminderOffset(Duration(minutes: minutes)),
            isCustom: true,
          ),
        );
      }
      for (final at in task.customReminderTimes) {
        rules.add(ReminderRule.exact(at));
      }
    }

    return dedupeRules(rules);
  }

  /// Keeps the first rule for each intent, preserving order.
  List<ReminderRule> dedupeRules(Iterable<ReminderRule> rules) {
    final seen = <String>{};
    final result = <ReminderRule>[];
    for (final rule in rules) {
      if (seen.add(rule.dedupeKey)) result.add(rule);
    }
    return result;
  }

  /// Resolves the instant a rule fires for [task], or null when the rule is
  /// unusable (e.g. an exact rule with no timestamp).
  DateTime? resolveTimestamp(
    ReminderRule rule,
    TaskItem task, {
    required DateTime now,
  }) {
    switch (rule.anchor) {
      case ReminderAnchor.before:
        return task.dueDateTime.subtract(rule.offset);
      case ReminderAnchor.exact:
        return rule.exactAt;
      case ReminderAnchor.after:
        // "After" anchors are evaluated from the moment the rule is created,
        // which is [now] at planning time (used by snooze only).
        return now.add(rule.offset);
    }
  }

  /// Computes the full set of future reminder occurrences for [task].
  ///
  /// * Reminders in the past are skipped (so creating a task 20 minutes before
  ///   its deadline only schedules what can still be delivered).
  /// * Reminders after the deadline are skipped.
  /// * Timestamps are normalised to whole minutes and deduplicated, so two
  ///   rules that resolve to the same instant produce one notification.
  List<ReminderOccurrence> planForTask(
    TaskItem task, {
    required DateTime now,
    required ReminderScheduleConfig config,
    ReminderAlertLevel Function(Duration lead, ReminderScheduleConfig)?
    alertLevelResolver,
  }) {
    if (task.isCompleted || task.reminderMode == ReminderMode.none) {
      return const [];
    }
    if (!task.dueDateTime.isAfter(now)) {
      // Deadline already passed: nothing to schedule, the task is overdue.
      return const [];
    }

    final rules = rulesForTask(task, config);
    final occurrences = <ReminderOccurrence>[];
    final seenMinutes = <int>{};

    for (final rule in rules) {
      final raw = resolveTimestamp(rule, task, now: now);
      if (raw == null) continue;
      final timestamp = minutePrecision(raw);

      if (!timestamp.isAfter(now)) continue;
      if (!config.allowSchedulingBeyondDeadline &&
          timestamp.isAfter(task.dueDateTime)) {
        continue;
      }
      if (!seenMinutes.add(timestamp.millisecondsSinceEpoch)) continue;

      final lead = task.dueDateTime.difference(timestamp);
      final level =
          alertLevelResolver?.call(lead, config) ??
          resolveAlertLevel(
            lead,
            alarmWithin: config.alarmWithin,
            alertWithin: config.alertWithin,
          );

      occurrences.add(
        ReminderOccurrence(
          taskId: task.id,
          rule: rule,
          timestamp: timestamp,
          source: rule.isCustom
              ? (rule.anchor == ReminderAnchor.after
                    ? ReminderSource.snooze
                    : ReminderSource.custom)
              : ReminderSource.automatic,
          alertLevel: level,
          reason: describeReminderRule(rule, task.dueDateTime),
          isLead: false,
        ),
      );
    }

    occurrences.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    if (occurrences.isEmpty) return occurrences;

    // The last reminder before the deadline is the "lead" reminder.
    final lead = occurrences.last;
    return [
      for (final occurrence in occurrences)
        occurrence == lead
            ? ReminderOccurrence(
                taskId: occurrence.taskId,
                rule: occurrence.rule,
                timestamp: occurrence.timestamp,
                source: occurrence.source,
                alertLevel: occurrence.alertLevel,
                reason: occurrence.reason,
                isLead: true,
              )
            : occurrence,
    ];
  }

  /// Builds a snooze occurrence for an active reminder.
  ///
  /// The snooze instant is relative to [now] (not to the deadline) and its id
  /// is derived from the original occurrence plus the snooze instant, so
  /// snoozing twice in a row never produces the same alarm id twice.
  ReminderOccurrence snoozeOccurrence({
    required ReminderOccurrence original,
    required TaskItem task,
    required Duration delay,
    required DateTime now,
  }) {
    final safeDelay = delay < const Duration(minutes: 1)
        ? const Duration(minutes: 1)
        : delay;
    final timestamp = minutePrecision(now.add(safeDelay));
    final rule = ReminderRule.after(
      safeDelay,
      label: 'Snoozed (${formatLeadDuration(safeDelay)})',
    );
    final lead = task.dueDateTime.difference(timestamp);
    return ReminderOccurrence(
      taskId: original.taskId,
      rule: rule,
      timestamp: timestamp,
      source: ReminderSource.snooze,
      alertLevel: lead.isNegative
          ? ReminderAlertLevel.alarm
          : resolveAlertLevel(lead),
      reason: 'Snoozed alarm fired after ${formatLeadDuration(safeDelay)}',
      isLead: lead.isNegative || lead <= const Duration(minutes: 30),
    );
  }

  /// Explains why a reminder is a no-op, for the task details UI.
  String describeWhyNothingScheduled(TaskItem task, DateTime now) {
    if (task.isCompleted) return 'Task completed. Reminders are paused.';
    if (task.reminderMode == ReminderMode.none) {
      return 'Reminders are turned off for this task.';
    }
    if (!task.dueDateTime.isAfter(now)) {
      return 'Deadline has passed. Reschedule the task to re-enable reminders.';
    }
    return 'No reminder intervals fit between now and the deadline.';
  }
}
