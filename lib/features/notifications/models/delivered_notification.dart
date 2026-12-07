import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../tasks/models/task_enums.dart';
import 'reminder_rule.dart';

/// Truthful outcome of a native reminder/alarm delivery attempt.
enum AlarmDeliveryOutcome {
  audioAndNotification('audio_and_notification', 'Audible Alarm'),
  audioOnly('audio_only', 'Audio Only'),
  notificationOnly('notification_only', 'Notification Only'),
  blocked('blocked', 'Blocked / Suppressed'),
  acted('acted', 'User Action');

  const AlarmDeliveryOutcome(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static AlarmDeliveryOutcome fromWire(String? value) {
    return AlarmDeliveryOutcome.values.firstWhere(
      (e) => e.wireValue == value,
      orElse: () => AlarmDeliveryOutcome.notificationOnly,
    );
  }
}

/// Persisted record of a notification or alarm delivery attempt.
///
/// Only recorded after actual OS execution, and records [deliveryOutcome] plus
/// verified [stages] so a silent/blocked attempt is never mislabeled as audible.
class DeliveredNotificationRecord {
  const DeliveredNotificationRecord({
    required this.id,
    required this.taskId,
    required this.taskTitle,
    required this.priority,
    required this.dueDateTime,
    required this.deliveredAt,
    required this.reason,
    required this.alertLevel,
    this.deliveryOutcome = AlarmDeliveryOutcome.notificationOnly,
    this.stages = const [],
    this.diagnosticNote = '',
    this.isRead = false,
  });

  final String id;
  final String taskId;
  final String taskTitle;
  final TaskPriority priority;
  final DateTime dueDateTime;
  final DateTime deliveredAt;
  final String reason;
  final ReminderAlertLevel alertLevel;
  final AlarmDeliveryOutcome deliveryOutcome;
  final List<String> stages;
  final String diagnosticNote;
  final bool isRead;

  bool get wasBlocked => deliveryOutcome == AlarmDeliveryOutcome.blocked;

  DeliveredNotificationRecord copyWith({bool? isRead}) {
    return DeliveredNotificationRecord(
      id: id,
      taskId: taskId,
      taskTitle: taskTitle,
      priority: priority,
      dueDateTime: dueDateTime,
      deliveredAt: deliveredAt,
      reason: reason,
      alertLevel: alertLevel,
      deliveryOutcome: deliveryOutcome,
      stages: stages,
      diagnosticNote: diagnosticNote,
      isRead: isRead ?? this.isRead,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'taskId': taskId,
        'taskTitle': taskTitle,
        'priority': priority.name,
        'dueDateTime': dueDateTime.toIso8601String(),
        'deliveredAt': deliveredAt.toIso8601String(),
        'reason': reason,
        'alertLevel': alertLevel.name,
        'deliveryOutcome': deliveryOutcome.wireValue,
        'stages': stages,
        'diagnosticNote': diagnosticNote,
        'isRead': isRead,
      };

  factory DeliveredNotificationRecord.fromJson(Map<String, dynamic> json) {
    final alertName = json['alertLevel'] as String?;
    final level = ReminderAlertLevel.values.firstWhere(
      (e) => e.name == alertName,
      orElse: () => ReminderAlertLevel.notification,
    );
    final rawStages = json['stages'];
    final parsedStages = rawStages is List
        ? rawStages.whereType<String>().toList()
        : const <String>[];

    return DeliveredNotificationRecord(
      id: json['id'] as String,
      taskId: json['taskId'] as String,
      taskTitle: json['taskTitle'] as String? ?? 'Task Reminder',
      priority: TaskPriority.fromName(json['priority'] as String?),
      dueDateTime: json['dueDateTime'] != null
          ? DateTime.parse(json['dueDateTime'] as String).toLocal()
          : DateTime.now(),
      deliveredAt: DateTime.parse(json['deliveredAt'] as String).toLocal(),
      reason: json['reason'] as String? ?? 'Reminder delivered',
      alertLevel: level,
      deliveryOutcome: AlarmDeliveryOutcome.fromWire(
        json['deliveryOutcome'] as String?,
      ),
      stages: parsedStages,
      diagnosticNote: json['diagnosticNote'] as String? ?? '',
      isRead: json['isRead'] as bool? ?? false,
    );
  }

  static String encodeList(List<DeliveredNotificationRecord> items) =>
      jsonEncode(items.map((e) => e.toJson()).toList());

  static List<DeliveredNotificationRecord> decodeList(String raw) {
    if (raw.trim().isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(DeliveredNotificationRecord.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }
}

/// SharedPreferences store for genuine delivered notification history.
class DeliveredNotificationStorage {
  DeliveredNotificationStorage(this._prefs);

  final SharedPreferences _prefs;
  static const String _storageKey = 'taskmate_delivered_history_v1';
  static const int _maxRecords = 200;

  List<DeliveredNotificationRecord> loadAll() {
    final raw = _prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return [];
    final items = DeliveredNotificationRecord.decodeList(raw)
      ..sort((a, b) => b.deliveredAt.compareTo(a.deliveredAt));
    return items;
  }

  Future<List<DeliveredNotificationRecord>> append(
    DeliveredNotificationRecord record,
  ) async {
    final current = loadAll();
    if (current.any((item) => item.id == record.id)) {
      return current;
    }
    final next = [record, ...current].take(_maxRecords).toList();
    await _save(next);
    return next;
  }

  Future<List<DeliveredNotificationRecord>> appendMany(
    List<DeliveredNotificationRecord> records,
  ) async {
    if (records.isEmpty) return loadAll();
    final current = loadAll();
    final existingIds = current.map((e) => e.id).toSet();
    final fresh = records.where((r) => existingIds.add(r.id)).toList();
    if (fresh.isEmpty) return current;
    final next = [...fresh, ...current]
      ..sort((a, b) => b.deliveredAt.compareTo(a.deliveredAt));
    final capped = next.take(_maxRecords).toList();
    await _save(capped);
    return capped;
  }

  Future<List<DeliveredNotificationRecord>> markRead(String id) async {
    final current = loadAll();
    final next = [
      for (final item in current)
        if (item.id == id) item.copyWith(isRead: true) else item,
    ];
    await _save(next);
    return next;
  }

  Future<List<DeliveredNotificationRecord>> markAllRead() async {
    final current = loadAll();
    final next = [for (final item in current) item.copyWith(isRead: true)];
    await _save(next);
    return next;
  }

  Future<void> clearAll() async {
    await _prefs.remove(_storageKey);
  }

  Future<void> _save(List<DeliveredNotificationRecord> items) async {
    await _prefs.setString(
      _storageKey,
      DeliveredNotificationRecord.encodeList(items),
    );
  }
}
