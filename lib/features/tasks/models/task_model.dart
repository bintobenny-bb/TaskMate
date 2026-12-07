import 'dart:convert';

import 'task_enums.dart';

/// Core Task entity designed for both local storage and future Firestore sync.
class TaskItem {
  const TaskItem({
    required this.id,
    required this.title,
    this.description = '',
    required this.category,
    required this.priority,
    required this.dueDateTime,
    required this.status,
    required this.reminderMode,
    this.customReminderMinutes = const [60],
    this.customReminderTimes = const [],
    required this.createdAt,
    required this.updatedAt,
    this.completedAt,
  });

  final String id;
  final String title;
  final String description;
  final String category;
  final TaskPriority priority;
  final DateTime dueDateTime;
  final TaskStatus status;
  final ReminderMode reminderMode;
  final List<int> customReminderMinutes;

  /// Absolute custom reminder instants for this task.
  ///
  /// Added in Phase 2 alongside the offset-based [customReminderMinutes] so
  /// users can pin an exact date and time. Older stored tasks simply decode to
  /// an empty list.
  final List<DateTime> customReminderTimes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? completedAt;

  bool get isCompleted => status == TaskStatus.completed;

  /// Computes the live effective status, elevating active tasks past deadline to [TaskStatus.overdue].
  TaskStatus effectiveStatus([DateTime? reference]) {
    if (status == TaskStatus.completed) return TaskStatus.completed;
    final now = reference ?? DateTime.now();
    if (dueDateTime.isBefore(now)) return TaskStatus.overdue;
    return status == TaskStatus.overdue ? TaskStatus.pending : status;
  }

  bool isOverdue([DateTime? reference]) =>
      effectiveStatus(reference) == TaskStatus.overdue;

  TaskItem copyWith({
    String? id,
    String? title,
    String? description,
    String? category,
    TaskPriority? priority,
    DateTime? dueDateTime,
    TaskStatus? status,
    ReminderMode? reminderMode,
    List<int>? customReminderMinutes,
    List<DateTime>? customReminderTimes,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? completedAt,
    bool clearCompletedAt = false,
  }) {
    return TaskItem(
      id: id ?? this.id,
      title: title ?? this.title,
      description: description ?? this.description,
      category: category ?? this.category,
      priority: priority ?? this.priority,
      dueDateTime: dueDateTime ?? this.dueDateTime,
      status: status ?? this.status,
      reminderMode: reminderMode ?? this.reminderMode,
      customReminderMinutes:
          customReminderMinutes ?? this.customReminderMinutes,
      customReminderTimes: customReminderTimes ?? this.customReminderTimes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      completedAt:
          clearCompletedAt ? null : (completedAt ?? this.completedAt),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'description': description,
      'category': category,
      'priority': priority.name,
      'dueDateTime': dueDateTime.toIso8601String(),
      'status': status.name,
      'reminderMode': reminderMode.name,
      'customReminderMinutes': customReminderMinutes,
      'customReminderTimes': [
        for (final time in customReminderTimes) time.toIso8601String(),
      ],
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'completedAt': completedAt?.toIso8601String(),
    };
  }

  factory TaskItem.fromJson(Map<String, dynamic> json) {
    final rawCustom = json['customReminderMinutes'];
    final customMinutes = rawCustom is List
        ? rawCustom.whereType<num>().map((e) => e.toInt()).toList()
        : const <int>[60];

    final rawTimes = json['customReminderTimes'];
    final customTimes = rawTimes is List
        ? rawTimes
            .whereType<String>()
            .map(DateTime.parse)
            .map((d) => d.toLocal())
            .toList()
        : <DateTime>[];

    return TaskItem(
      id: json['id'] as String,
      title: json['title'] as String? ?? 'Untitled Task',
      description: json['description'] as String? ?? '',
      category: json['category'] as String? ?? 'Personal',
      priority: TaskPriority.fromName(json['priority'] as String?),
      dueDateTime: DateTime.parse(json['dueDateTime'] as String).toLocal(),
      status: TaskStatus.fromName(json['status'] as String?),
      reminderMode: ReminderMode.fromName(json['reminderMode'] as String?),
      customReminderMinutes: customMinutes,
      customReminderTimes: customTimes,
      createdAt: DateTime.parse(json['createdAt'] as String).toLocal(),
      updatedAt: DateTime.parse(json['updatedAt'] as String).toLocal(),
      completedAt: json['completedAt'] != null
          ? DateTime.parse(json['completedAt'] as String).toLocal()
          : null,
    );
  }

  static String encodeList(List<TaskItem> tasks) {
    return jsonEncode(tasks.map((t) => t.toJson()).toList());
  }

  static List<TaskItem> decodeList(String raw) {
    if (raw.trim().isEmpty) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(TaskItem.fromJson)
        .toList();
  }
}
