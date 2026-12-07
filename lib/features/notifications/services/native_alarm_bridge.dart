import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../tasks/models/task_enums.dart';
import '../models/delivered_notification.dart';

/// Data payload sent to the Android native alarm scheduler/foreground service.
class NativeAlarmPayload {
  const NativeAlarmPayload({
    required this.alarmId,
    required this.taskId,
    required this.taskTitle,
    required this.priority,
    required this.dueDateTime,
    required this.triggerAtMillis,
    required this.reason,
    required this.soundKey,
    required this.vibrate,
    this.occurrenceKey = '',
    this.alertLevel = 'alarm',
    this.playSound = true,
    this.fullScreen = true,
    this.maxDurationMinutes = 5,
    this.isSnooze = false,
  });

  final int alarmId;
  final String taskId;
  final String taskTitle;
  final TaskPriority priority;
  final DateTime dueDateTime;
  final int triggerAtMillis;
  final String reason;
  final String soundKey;
  final bool vibrate;
  final String occurrenceKey;
  final String alertLevel;
  final bool playSound;
  final bool fullScreen;
  final int maxDurationMinutes;
  final bool isSnooze;

  Map<String, Object?> toMap() => {
        'alarmId': alarmId,
        'taskId': taskId,
        'taskTitle': taskTitle,
        'priority': priority.name,
        'dueDateTimeIso': dueDateTime.toIso8601String(),
        'triggerAtMillis': triggerAtMillis,
        'reason': reason,
        'soundKey': soundKey,
        'vibrate': vibrate,
        'occurrenceKey': occurrenceKey,
        'alertLevel': alertLevel,
        'playSound': playSound,
        'fullScreen': fullScreen,
        'maxDurationMinutes': maxDurationMinutes,
        'isSnooze': isSnooze,
      };

  factory NativeAlarmPayload.fromMap(Map<dynamic, dynamic> map) {
    final dueIso = map['dueDateTimeIso'] as String?;
    final parsedDue = dueIso != null && dueIso.isNotEmpty
        ? DateTime.tryParse(dueIso)?.toLocal()
        : null;

    return NativeAlarmPayload(
      alarmId: (map['alarmId'] as num?)?.toInt() ?? 999,
      taskId: map['taskId'] as String? ?? '',
      taskTitle: map['taskTitle'] as String? ?? 'Task Alarm',
      priority: TaskPriority.fromName(map['priority'] as String?),
      dueDateTime: parsedDue ?? DateTime.now(),
      triggerAtMillis: (map['triggerAtMillis'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      reason: map['reason'] as String? ?? 'Deadline alarm',
      soundKey: map['soundKey'] as String? ?? 'pulse_chime',
      vibrate: map['vibrate'] as bool? ?? true,
      occurrenceKey: map['occurrenceKey'] as String? ?? '',
      alertLevel: map['alertLevel'] as String? ?? 'alarm',
      playSound: map['playSound'] as bool? ?? true,
      fullScreen: map['fullScreen'] as bool? ?? true,
      maxDurationMinutes:
          (map['maxDurationMinutes'] as num?)?.toInt() ?? 5,
      isSnooze: map['isSnooze'] as bool? ?? false,
    );
  }
}

/// Pending action triggered from notification buttons while the app was closed.
class PendingNativeAlarmAction {
  const PendingNativeAlarmAction({
    required this.action,
    required this.taskId,
    required this.timestampMillis,
    this.snoozeMinutes,
  });

  final String action; // 'snooze', 'dismiss', 'complete'
  final String taskId;
  final int timestampMillis;
  final int? snoozeMinutes;

  factory PendingNativeAlarmAction.fromMap(Map<dynamic, dynamic> map) {
    return PendingNativeAlarmAction(
      action: map['action'] as String? ?? '',
      taskId: map['taskId'] as String? ?? '',
      timestampMillis: (map['timestampMillis'] as num?)?.toInt() ?? 0,
      snoozeMinutes: (map['snoozeMinutes'] as num?)?.toInt(),
    );
  }
}

/// Event captured when native Android delivers (or fails to deliver) an alarm.
class NativeDeliveredAlarmEvent {
  const NativeDeliveredAlarmEvent({
    required this.alarmId,
    required this.taskId,
    required this.taskTitle,
    required this.priority,
    required this.dueDateTime,
    required this.reason,
    required this.deliveredAt,
    this.deliveryOutcome = AlarmDeliveryOutcome.notificationOnly,
    this.stages = const [],
    this.diagnosticNote = '',
  });

  final int alarmId;
  final String taskId;
  final String taskTitle;
  final TaskPriority priority;
  final DateTime dueDateTime;
  final String reason;
  final DateTime deliveredAt;
  final AlarmDeliveryOutcome deliveryOutcome;
  final List<String> stages;
  final String diagnosticNote;

  factory NativeDeliveredAlarmEvent.fromMap(Map<dynamic, dynamic> map) {
    final dueIso = map['dueDateTimeIso'] as String?;
    final parsedDue = dueIso != null && dueIso.isNotEmpty
        ? DateTime.tryParse(dueIso)?.toLocal()
        : null;
    final deliveredMs = (map['deliveredAtMillis'] as num?)?.toInt() ??
        DateTime.now().millisecondsSinceEpoch;
    final rawStages = map['stages'];
    final stages = rawStages is List
        ? rawStages.whereType<String>().toList()
        : const <String>[];

    return NativeDeliveredAlarmEvent(
      alarmId: (map['alarmId'] as num?)?.toInt() ?? 0,
      taskId: map['taskId'] as String? ?? '',
      taskTitle: map['taskTitle'] as String? ?? 'Task Alarm',
      priority: TaskPriority.fromName(map['priority'] as String?),
      dueDateTime: parsedDue ?? DateTime.now(),
      reason: map['reason'] as String? ?? 'Deadline alarm',
      deliveredAt: DateTime.fromMillisecondsSinceEpoch(deliveredMs).toLocal(),
      deliveryOutcome: AlarmDeliveryOutcome.fromWire(
        map['deliveryOutcome'] as String?,
      ),
      stages: stages,
      diagnosticNote: map['diagnosticNote'] as String? ?? '',
    );
  }
}

/// Native pipeline stage diagnostic log entry.
class AlarmDiagnosticEntry {
  const AlarmDiagnosticEntry({
    required this.timestamp,
    required this.stage,
    required this.taskId,
    required this.alarmId,
    required this.success,
    required this.detail,
  });

  final DateTime timestamp;
  final String stage;
  final String taskId;
  final int alarmId;
  final bool success;
  final String detail;

  factory AlarmDiagnosticEntry.fromMap(Map<dynamic, dynamic> map) {
    final ms = (map['timestampMillis'] as num?)?.toInt() ??
        DateTime.now().millisecondsSinceEpoch;
    return AlarmDiagnosticEntry(
      timestamp: DateTime.fromMillisecondsSinceEpoch(ms).toLocal(),
      stage: map['stage'] as String? ?? 'unknown',
      taskId: map['taskId'] as String? ?? '',
      alarmId: (map['alarmId'] as num?)?.toInt() ?? -1,
      success: map['success'] as bool? ?? true,
      detail: map['detail'] as String? ?? '',
    );
  }
}

/// Safe platform-channel bridge to Android native `AlarmManager` & `AlarmForegroundService`.
class NativeAlarmBridge {
  const NativeAlarmBridge();

  static const MethodChannel _method = MethodChannel('com.binto.taskmate/alarms');
  static const EventChannel _events =
      EventChannel('com.binto.taskmate/alarm_events');

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Stream<Map<dynamic, dynamic>> get alarmEventsStream {
    if (!isSupported) return const Stream.empty();
    return _events
        .receiveBroadcastStream()
        .where((event) => event is Map)
        .cast<Map<dynamic, dynamic>>();
  }

  Future<bool> scheduleAlarm(NativeAlarmPayload payload) async {
    if (!isSupported) return false;
    try {
      final result =
          await _method.invokeMethod<bool>('scheduleAlarm', payload.toMap());
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> cancelAlarm(int alarmId) async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<bool>('cancelAlarm', alarmId);
    } catch (_) {}
  }

  Future<void> cancelTaskAlarms(String taskId) async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<bool>('cancelTaskAlarms', taskId);
    } catch (_) {}
  }

  Future<void> cancelAllAlarms() async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<bool>('cancelAllAlarms');
    } catch (_) {}
  }

  Future<bool> triggerTestAlarm({
    required String soundKey,
    required bool vibrate,
    String taskTitle = 'Test Alarm – TaskMate',
    String reason = 'Alarm audio & vibration check from Settings',
  }) async {
    if (!isSupported) return false;
    try {
      final res = await _method.invokeMethod<bool>('triggerTestAlarm', {
        'taskId': 'test_alarm_task',
        'taskTitle': taskTitle,
        'priority': TaskPriority.urgent.name,
        'dueDateTimeIso':
            DateTime.now().add(const Duration(minutes: 5)).toIso8601String(),
        'reason': reason,
        'soundKey': soundKey,
        'vibrate': vibrate,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopActiveAlarm() async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<bool>('stopActiveAlarm');
    } catch (_) {}
  }

  Future<NativeAlarmPayload?> getActiveAlarm() async {
    if (!isSupported) return null;
    try {
      final raw = await _method.invokeMethod<Map<dynamic, dynamic>>(
        'getActiveAlarm',
      );
      if (raw == null) return null;
      return NativeAlarmPayload.fromMap(raw);
    } catch (_) {
      return null;
    }
  }

  Future<String?> consumeLaunchAlarmTaskId() async {
    if (!isSupported) return null;
    try {
      return await _method.invokeMethod<String>('consumeLaunchAlarmTaskId');
    } catch (_) {
      return null;
    }
  }

  Future<void> setSnoozeMinutes(int minutes) async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<bool>('setSnoozeMinutes', minutes);
    } catch (_) {}
  }

  Future<void> setAlarmSettings({
    required bool playSound,
    required bool vibrate,
    required String soundKey,
  }) async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<bool>('setAlarmSettings', {
        'playSound': playSound,
        'vibrate': vibrate,
        'soundKey': soundKey,
      });
    } catch (_) {}
  }

  Future<List<PendingNativeAlarmAction>> consumePendingActions() async {
    if (!isSupported) return const [];
    try {
      final list = await _method.invokeListMethod<Map<dynamic, dynamic>>(
        'consumePendingActions',
      );
      return list?.map(PendingNativeAlarmAction.fromMap).toList() ?? const [];
    } catch (_) {
      return const [];
    }
  }

  Future<List<NativeDeliveredAlarmEvent>> consumeDeliveredEvents() async {
    if (!isSupported) return const [];
    try {
      final list = await _method.invokeListMethod<Map<dynamic, dynamic>>(
        'consumeDeliveredEvents',
      );
      return list?.map(NativeDeliveredAlarmEvent.fromMap).toList() ?? const [];
    } catch (_) {
      return const [];
    }
  }

  Future<List<AlarmDiagnosticEntry>> getDiagnosticLogs() async {
    if (!isSupported) return const [];
    try {
      final list = await _method.invokeListMethod<Map<dynamic, dynamic>>(
        'getDiagnosticLogs',
      );
      return list?.map(AlarmDiagnosticEntry.fromMap).toList() ?? const [];
    } catch (_) {
      return const [];
    }
  }

  Future<void> clearDiagnosticLogs() async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<bool>('clearDiagnosticLogs');
    } catch (_) {}
  }

  Future<bool> canScheduleExactAlarms() async {
    if (!isSupported) return false;
    try {
      return await _method.invokeMethod<bool>('canScheduleExactAlarms') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> canUseFullScreenIntent() async {
    if (!isSupported) return false;
    try {
      return await _method.invokeMethod<bool>('canUseFullScreenIntent') ??
          true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> openExactAlarmSettings() async {
    if (!isSupported) return false;
    try {
      return await _method.invokeMethod<bool>('openExactAlarmSettings') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openFullScreenIntentSettings() async {
    if (!isSupported) return false;
    try {
      return await _method.invokeMethod<bool>(
            'openFullScreenIntentSettings',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openAppNotificationSettings() async {
    if (!isSupported) return false;
    try {
      return await _method.invokeMethod<bool>('openAppNotificationSettings') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openBatteryOptimizationSettings() async {
    if (!isSupported) return false;
    try {
      return await _method
              .invokeMethod<bool>('openBatteryOptimizationSettings') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openAppDetailsSettings() async {
    if (!isSupported) return false;
    try {
      return await _method.invokeMethod<bool>('openAppDetailsSettings') ??
          false;
    } catch (_) {
      return false;
    }
  }
}
