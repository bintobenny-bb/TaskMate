import '../../tasks/models/task_enums.dart';

/// Category of locally tracked in-app reminder record.
enum ReminderRecordKind {
  upcoming,
  dueSoon,
  overdue,
  completed;

  String get label => switch (this) {
        ReminderRecordKind.upcoming => 'Upcoming',
        ReminderRecordKind.dueSoon => 'Due Soon',
        ReminderRecordKind.overdue => 'Overdue',
        ReminderRecordKind.completed => 'Completed',
      };
}

/// Represents a calculated or locally recorded reminder item.
class ReminderRecord {
  const ReminderRecord({
    required this.id,
    required this.taskId,
    required this.taskTitle,
    required this.priority,
    required this.category,
    required this.scheduledAt,
    required this.dueDateTime,
    required this.kind,
    required this.description,
    this.isAcknowledged = false,
  });

  final String id;
  final String taskId;
  final String taskTitle;
  final TaskPriority priority;
  final String category;
  final DateTime scheduledAt;
  final DateTime dueDateTime;
  final ReminderRecordKind kind;
  final String description;
  final bool isAcknowledged;

  ReminderRecord copyWith({bool? isAcknowledged}) {
    return ReminderRecord(
      id: id,
      taskId: taskId,
      taskTitle: taskTitle,
      priority: priority,
      category: category,
      scheduledAt: scheduledAt,
      dueDateTime: dueDateTime,
      kind: kind,
      description: description,
      isAcknowledged: isAcknowledged ?? this.isAcknowledged,
    );
  }
}
