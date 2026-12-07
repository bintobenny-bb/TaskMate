import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/utils/countdown_utils.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../shared/widgets/responsive_container.dart';
import '../../notifications/models/reminder_rule.dart';
import '../../notifications/providers/notification_providers.dart';
import '../../profile/providers/settings_providers.dart';
import '../models/task_enums.dart';
import '../providers/task_providers.dart';
import '../widgets/priority_badge.dart';
import '../widgets/status_badge.dart';
import 'add_edit_task_screen.dart';

/// Displays complete task details, live countdown, reminder schedule, and actions.
class TaskDetailsScreen extends ConsumerWidget {
  const TaskDetailsScreen({
    super.key,
    required this.taskId,
  });

  final String taskId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasksAsync = ref.watch(tasksProvider);
    if (tasksAsync.isLoading && tasksAsync.asData == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Task Details')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final task = ref.watch(taskByIdProvider(taskId));
    if (task == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Task Details')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('This task is no longer available.'),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('Go Back'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final now = ref.watch(currentTimeProvider);
    final effectiveStatus = task.effectiveStatus(now);
    final countdown = CountdownUtils.compute(
      dueDateTime: task.dueDateTime,
      now: now,
      isCompleted: task.isCompleted,
    );
    final settings = ref.watch(settingsProvider);
    final schedule = ref
        .watch(reminderEngineProvider)
        .planOccurrencesForTask(
          task,
          now: now,
          config: settings.effectiveSchedule,
        );
    final colors = context.appColors;
    final theme = Theme.of(context);

    final Color countdownAccent = switch (countdown.urgency) {
      CountdownUrgency.completed => colors.success,
      CountdownUrgency.normal => AppColors.primary,
      CountdownUrgency.approaching => colors.warning,
      CountdownUrgency.critical => colors.danger,
      CountdownUrgency.overdue => colors.danger,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Task Details'),
        actions: [
          IconButton(
            tooltip: 'Edit Task',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AddEditTaskScreen(existingTask: task),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Delete Task',
            icon: Icon(Icons.delete_outline_rounded, color: colors.danger),
            onPressed: () async {
              final confirmed = await showConfirmDialog(
                context,
                title: 'Delete Task',
                message:
                    'Delete "${task.title}"? This removes the task from local storage.',
              );
              if (confirmed && context.mounted) {
                await ref.read(tasksProvider.notifier).deleteTask(task.id);
                if (context.mounted) {
                  Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Task deleted.')),
                  );
                }
              }
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: ResponsiveContainer(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          PriorityBadge(priority: task.priority),
                          StatusBadge(status: effectiveStatus),
                          Chip(
                            label: Text(task.category),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        task.title,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          decoration: task.isCompleted
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      if (task.description.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          task.description,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Live Countdown Card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: countdownAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: countdownAccent.withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          countdown.isOverdue
                              ? Icons.warning_amber_rounded
                              : Icons.timer_outlined,
                          color: countdownAccent,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          countdown.isOverdue
                              ? 'Deadline Overdue'
                              : task.isCompleted
                                  ? 'Status'
                                  : 'Live Countdown',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: countdownAccent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      countdown.formattedText,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: countdownAccent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Final Deadline: ${DateTimeUtils.formatDateTime(task.dueDateTime)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Schedule & Metadata
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Reminder Schedule', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 6),
                      Text(
                        'Mode: ${task.reminderMode.label}',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      if (task.isCompleted)
                        Text(
                          'Task completed. Reminders are paused.',
                          style: theme.textTheme.bodySmall,
                        )
                      else if (schedule.isEmpty)
                        Text(
                          task.reminderMode == ReminderMode.none
                              ? 'Reminders are turned off for this task.'
                              : 'No upcoming reminders remain before this deadline.',
                          style: theme.textTheme.bodySmall,
                        )
                      else
                        Column(
                          children: [
                            for (final entry in schedule)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  children: [
                                    Icon(
                                      entry.alertLevel ==
                                              ReminderAlertLevel.alarm
                                          ? Icons.alarm_on_rounded
                                          : Icons.notifications_none_rounded,
                                      size: 18,
                                      color: entry.alertLevel ==
                                              ReminderAlertLevel.alarm
                                          ? colors.warning
                                          : AppColors.primary,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            DateTimeUtils.formatDateTime(
                                              entry.timestamp,
                                            ),
                                            style: theme.textTheme.bodyMedium,
                                          ),
                                          Text(
                                            '${entry.source.label} • ${entry.reason}',
                                            style: theme.textTheme.bodySmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: (entry.alertLevel ==
                                                    ReminderAlertLevel.alarm
                                                ? colors.warning
                                                : AppColors.primary)
                                            .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Text(
                                        entry.alertLevel.label,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: entry.alertLevel ==
                                                  ReminderAlertLevel.alarm
                                              ? colors.warning
                                              : AppColors.primary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      const Divider(height: 24),
                      _MetaRow(
                        label: 'Created',
                        value: DateTimeUtils.formatDateTime(task.createdAt),
                      ),
                      const SizedBox(height: 6),
                      _MetaRow(
                        label: 'Last Updated',
                        value: DateTimeUtils.formatDateTime(task.updatedAt),
                      ),
                      if (task.completedAt != null) ...[
                        const SizedBox(height: 6),
                        _MetaRow(
                          label: 'Completed At',
                          value: DateTimeUtils.formatDateTime(task.completedAt!),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border(top: BorderSide(color: colors.border)),
          ),
          child: ResponsiveContainer(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                if (!task.isCompleted) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        final nextStatus =
                            task.status == TaskStatus.inProgress
                                ? TaskStatus.pending
                                : TaskStatus.inProgress;
                        ref
                            .read(tasksProvider.notifier)
                            .setTaskStatus(task.id, nextStatus);
                      },
                      icon: Icon(
                        task.status == TaskStatus.inProgress
                            ? Icons.pause_circle_outline_rounded
                            : Icons.play_circle_outline_rounded,
                      ),
                      label: Text(
                        task.status == TaskStatus.inProgress
                            ? 'Set Pending'
                            : 'In Progress',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FilledButton.icon(
                    style: task.isCompleted
                        ? null
                        : FilledButton.styleFrom(
                            backgroundColor: colors.success,
                          ),
                    onPressed: () {
                      ref
                          .read(tasksProvider.notifier)
                          .toggleCompleted(task.id);
                    },
                    icon: Icon(
                      task.isCompleted
                          ? Icons.replay_rounded
                          : Icons.check_circle_outline_rounded,
                    ),
                    label: Text(
                      task.isCompleted ? 'Reopen Task' : 'Mark Completed',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: theme.textTheme.bodySmall),
        Text(value, style: theme.textTheme.bodyMedium),
      ],
    );
  }
}
