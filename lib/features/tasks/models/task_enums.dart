import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_colors.dart';

/// Priority levels influencing visual badges and automatic reminder cadence.
enum TaskPriority {
  low,
  medium,
  high,
  urgent;

  String get label => switch (this) {
        TaskPriority.low => 'Low',
        TaskPriority.medium => 'Medium',
        TaskPriority.high => 'High',
        TaskPriority.urgent => 'Urgent',
      };

  Color get color => switch (this) {
        TaskPriority.low => AppColors.success,
        TaskPriority.medium => AppColors.info,
        TaskPriority.high => AppColors.warning,
        TaskPriority.urgent => AppColors.danger,
      };

  int get sortWeight => switch (this) {
        TaskPriority.urgent => 4,
        TaskPriority.high => 3,
        TaskPriority.medium => 2,
        TaskPriority.low => 1,
      };

  IconData get icon => switch (this) {
        TaskPriority.low => Icons.flag_outlined,
        TaskPriority.medium => Icons.flag_rounded,
        TaskPriority.high => Icons.priority_high_rounded,
        TaskPriority.urgent => Icons.warning_amber_rounded,
      };

  /// Default automatic reminder offsets before the final deadline.
  List<Duration> get defaultReminderOffsets => switch (this) {
        TaskPriority.low => const [
            Duration(hours: 24),
            Duration(hours: 1),
          ],
        TaskPriority.medium => const [
            Duration(hours: 24),
            Duration(hours: 6),
            Duration(hours: 1),
          ],
        TaskPriority.high => const [
            Duration(hours: 48),
            Duration(hours: 24),
            Duration(hours: 6),
            Duration(hours: 1),
            Duration(minutes: 30),
            Duration(minutes: 10),
          ],
        TaskPriority.urgent => const [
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

  static TaskPriority fromName(String? value) {
    return TaskPriority.values.firstWhere(
      (e) => e.name == value,
      orElse: () => TaskPriority.medium,
    );
  }
}

/// Lifecycle status of a task.
enum TaskStatus {
  pending,
  inProgress,
  completed,
  overdue;

  String get label => switch (this) {
        TaskStatus.pending => 'Pending',
        TaskStatus.inProgress => 'In Progress',
        TaskStatus.completed => 'Completed',
        TaskStatus.overdue => 'Overdue',
      };

  Color get color => switch (this) {
        TaskStatus.pending => AppColors.info,
        TaskStatus.inProgress => AppColors.primary,
        TaskStatus.completed => AppColors.success,
        TaskStatus.overdue => AppColors.danger,
      };

  IconData get icon => switch (this) {
        TaskStatus.pending => Icons.radio_button_unchecked_rounded,
        TaskStatus.inProgress => Icons.timelapse_rounded,
        TaskStatus.completed => Icons.check_circle_rounded,
        TaskStatus.overdue => Icons.error_outline_rounded,
      };

  static TaskStatus fromName(String? value) {
    return TaskStatus.values.firstWhere(
      (e) => e.name == value,
      orElse: () => TaskStatus.pending,
    );
  }
}

/// Reminder scheduling strategy selected for a task.
enum ReminderMode {
  automatic,
  custom,
  both,
  none;

  String get label => switch (this) {
        ReminderMode.automatic => 'Automatic (Smart)',
        ReminderMode.custom => 'Custom',
        ReminderMode.both => 'Auto + Custom',
        ReminderMode.none => 'No Reminders',
      };

  String get description => switch (this) {
        ReminderMode.automatic =>
          'Calculates reminders automatically from priority and deadline.',
        ReminderMode.custom =>
          'Uses your selected custom reminder intervals before the deadline.',
        ReminderMode.both =>
          'Combines priority-based smart reminders with your custom offsets.',
        ReminderMode.none => 'Tracks countdown only without reminder alerts.',
      };

  static ReminderMode fromName(String? value) {
    return ReminderMode.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ReminderMode.automatic,
    );
  }
}

/// Sorting options on the All Tasks screen.
enum TaskSortOption {
  nearestDeadline,
  highestPriority,
  recentlyCreated;

  String get label => switch (this) {
        TaskSortOption.nearestDeadline => 'Nearest deadline',
        TaskSortOption.highestPriority => 'Highest priority',
        TaskSortOption.recentlyCreated => 'Recently created',
      };
}

/// Filter tabs on the All Tasks screen.
enum TaskFilterTab {
  all,
  today,
  upcoming,
  pending,
  inProgress,
  completed,
  overdue;

  String get label => switch (this) {
        TaskFilterTab.all => 'All',
        TaskFilterTab.today => 'Today',
        TaskFilterTab.upcoming => 'Upcoming',
        TaskFilterTab.pending => 'Pending',
        TaskFilterTab.inProgress => 'In Progress',
        TaskFilterTab.completed => 'Completed',
        TaskFilterTab.overdue => 'Overdue',
      };
}
