import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:taskmate/features/notifications/models/delivered_notification.dart';
import 'package:taskmate/features/notifications/models/reminder_rule.dart';
import 'package:taskmate/features/notifications/providers/notification_providers.dart';
import 'package:taskmate/features/notifications/services/native_alarm_bridge.dart';
import 'package:taskmate/features/notifications/services/notification_service.dart';
import 'package:taskmate/features/tasks/models/task_enums.dart';
import 'package:taskmate/features/tasks/models/task_model.dart';
import 'package:taskmate/features/tasks/providers/task_providers.dart';

class _SpyNotificationService implements NotificationService {
  final List<String> syncedTaskIds = [];
  final List<String> cancelledTaskIds = [];

  @override
  bool get supportsBackgroundOsNotifications => true;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> syncTaskReminders(TaskItem task) async {
    syncedTaskIds.add(task.id);
  }

  @override
  Future<void> cancelTaskReminders(String taskId) async {
    cancelledTaskIds.add(taskId);
  }

  @override
  Future<bool> requestNotificationPermission() async => true;

  @override
  Future<bool> requestExactAlarmPermission() async => true;

  @override
  Future<NotificationPermissions> checkPermissions() async =>
      const NotificationPermissions.unknown();

  @override
  Future<bool> openNotificationSettings() async => true;

  @override
  Future<bool> openExactAlarmSettings() async => true;

  @override
  Future<Set<String>> loadAcknowledgedIds() async => <String>{};

  @override
  Future<void> acknowledgeReminder(String reminderId) async {}

  @override
  Future<void> clearAcknowledged() async {}
}

void main() {
  test('TasksNotifier syncs & cancels notifications across full lifecycle', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final spy = _SpyNotificationService();

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        notificationServiceProvider.overrideWithValue(spy),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(tasksProvider.notifier);

    // 1. Create task -> syncs reminders
    final created = await notifier.addTask(
      title: 'Renew Passport',
      category: 'Personal',
      priority: TaskPriority.high,
      dueDateTime: DateTime.now().add(const Duration(days: 2)),
      reminderMode: ReminderMode.automatic,
    );
    expect(spy.syncedTaskIds, [created.id]);

    // 2. Edit task -> re-syncs reminders
    await notifier.updateTask(
      created.copyWith(priority: TaskPriority.urgent),
    );
    expect(spy.syncedTaskIds, [created.id, created.id]);

    // 3. Complete task -> cancels reminders
    await notifier.toggleCompleted(created.id);
    expect(spy.cancelledTaskIds, [created.id]);

    // 4. Reopen task -> re-syncs reminders
    await notifier.toggleCompleted(created.id);
    expect(spy.syncedTaskIds, [created.id, created.id, created.id]);

    // 5. Delete task -> cancels reminders
    await notifier.deleteTask(created.id);
    expect(spy.cancelledTaskIds, [created.id, created.id]);
  });

  test('DeliveredNotificationStorage persists, deduplicates, and marks read', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = DeliveredNotificationStorage(prefs);

    final record = DeliveredNotificationRecord(
      id: 'alarm_101_1',
      taskId: 't1',
      taskTitle: 'Submit Tax Form',
      priority: TaskPriority.urgent,
      dueDateTime: DateTime(2026, 12, 5, 17, 0),
      deliveredAt: DateTime(2026, 12, 5, 16, 30),
      reason: '30 minutes before deadline',
      alertLevel: ReminderAlertLevel.alarm,
    );

    await storage.append(record);
    await storage.append(record); // duplicate ID ignored
    expect(storage.loadAll().length, 1);
    expect(storage.loadAll().first.isRead, isFalse);

    await storage.markRead('alarm_101_1');
    expect(storage.loadAll().first.isRead, isTrue);

    await storage.clearAll();
    expect(storage.loadAll(), isEmpty);
  });

  test('distinguishes blocked/fallback delivery outcomes and diagnostic stages', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = DeliveredNotificationStorage(prefs);

    final event = NativeDeliveredAlarmEvent.fromMap({
      'alarmId': 777,
      'taskId': 't_bg',
      'taskTitle': 'Background Alarm',
      'priority': 'urgent',
      'dueDateTimeIso': DateTime(2026, 12, 5, 13, 29).toIso8601String(),
      'reason': '10 minutes before deadline',
      'deliveryOutcome': 'notification_only',
      'stages': ['broadcast_received', 'alarm_service_blocked', 'notification_displayed'],
      'diagnosticNote': 'startForegroundService blocked: ForegroundServiceStartNotAllowedException',
      'deliveredAtMillis': DateTime(2026, 12, 5, 13, 19).millisecondsSinceEpoch,
    });

    expect(event.deliveryOutcome, AlarmDeliveryOutcome.notificationOnly);
    expect(event.stages, contains('alarm_service_blocked'));
    expect(event.diagnosticNote, contains('ForegroundServiceStartNotAllowedException'));

    final blockedRecord = DeliveredNotificationRecord(
      id: 'blocked_777',
      taskId: event.taskId,
      taskTitle: event.taskTitle,
      priority: event.priority,
      dueDateTime: event.dueDateTime,
      deliveredAt: event.deliveredAt,
      reason: event.reason,
      alertLevel: ReminderAlertLevel.alarm,
      deliveryOutcome: AlarmDeliveryOutcome.blocked,
      stages: const ['broadcast_received', 'alarm_service_blocked', 'notification_blocked'],
      diagnosticNote: 'POST_NOTIFICATIONS disabled by user',
    );

    await storage.append(blockedRecord);
    final loaded = storage.loadAll().single;
    expect(loaded.wasBlocked, isTrue);
    expect(loaded.deliveryOutcome, AlarmDeliveryOutcome.blocked);
    expect(loaded.stages, ['broadcast_received', 'alarm_service_blocked', 'notification_blocked']);
    expect(loaded.diagnosticNote, 'POST_NOTIFICATIONS disabled by user');
  });

  test('NativeAlarmPayload serializes full alarm behavior metadata', () {
    final payload = NativeAlarmPayload(
      alarmId: 42,
      taskId: 't_1',
      taskTitle: 'Submit Form',
      priority: TaskPriority.urgent,
      dueDateTime: DateTime(2026, 12, 5, 15, 0),
      triggerAtMillis: 1796462400000,
      reason: '10 minutes before deadline',
      soundKey: 'urgent_beacon',
      vibrate: true,
      occurrenceKey: 'pre:before:10@123',
      alertLevel: 'alarm',
      playSound: true,
      fullScreen: true,
      maxDurationMinutes: 5,
      isSnooze: false,
    );

    final map = payload.toMap();
    expect(map['occurrenceKey'], 'pre:before:10@123');
    expect(map['alertLevel'], 'alarm');
    expect(map['playSound'], isTrue);
    expect(map['fullScreen'], isTrue);
    expect(map['maxDurationMinutes'], 5);
    expect(map['isSnooze'], isFalse);
  });
}
