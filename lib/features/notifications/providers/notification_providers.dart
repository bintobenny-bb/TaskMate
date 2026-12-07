import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../profile/providers/settings_providers.dart';
import '../../tasks/providers/task_providers.dart';
import '../models/delivered_notification.dart';
import '../models/reminder_record.dart';
import '../services/android_notification_service.dart';
import '../services/native_alarm_bridge.dart';
import '../services/notification_service.dart';
import '../services/reminder_engine_service.dart';

final reminderEngineProvider = Provider<ReminderEngineService>(
  (ref) => const ReminderEngineService(),
);

final nativeAlarmBridgeProvider = Provider<NativeAlarmBridge>(
  (ref) => const NativeAlarmBridge(),
);

final notificationServiceProvider = Provider<NotificationService>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  final bridge = ref.watch(nativeAlarmBridgeProvider);

  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    final service = AndroidNotificationService(prefs, alarmBridge: bridge);
    ref.onDispose(service.dispose);
    return service;
  }
  return InAppNotificationService(prefs);
});

final deliveredStorageProvider = Provider<DeliveredNotificationStorage>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return DeliveredNotificationStorage(prefs);
});

class DeliveredHistoryNotifier
    extends Notifier<List<DeliveredNotificationRecord>> {
  @override
  List<DeliveredNotificationRecord> build() {
    return ref.read(deliveredStorageProvider).loadAll();
  }

  void refresh() {
    state = ref.read(deliveredStorageProvider).loadAll();
  }

  Future<void> append(DeliveredNotificationRecord record) async {
    state = await ref.read(deliveredStorageProvider).append(record);
  }

  Future<void> markRead(String id) async {
    state = await ref.read(deliveredStorageProvider).markRead(id);
  }

  Future<void> markAllRead() async {
    state = await ref.read(deliveredStorageProvider).markAllRead();
  }

  Future<void> clearAll() async {
    await ref.read(deliveredStorageProvider).clearAll();
    state = const [];
  }
}

final deliveredHistoryProvider = NotifierProvider<DeliveredHistoryNotifier,
    List<DeliveredNotificationRecord>>(
  DeliveredHistoryNotifier.new,
);

class NotificationPermissionsNotifier
    extends AsyncNotifier<NotificationPermissions> {
  @override
  Future<NotificationPermissions> build() async {
    final service = ref.read(notificationServiceProvider);
    return service.checkPermissions();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    final service = ref.read(notificationServiceProvider);
    state = AsyncData(await service.checkPermissions());
  }

  Future<bool> requestNotifications() async {
    final granted =
        await ref.read(notificationServiceProvider).requestNotificationPermission();
    await refresh();
    return granted;
  }

  Future<bool> requestExactAlarms() async {
    final granted =
        await ref.read(notificationServiceProvider).requestExactAlarmPermission();
    await refresh();
    return granted;
  }
}

final notificationPermissionsProvider = AsyncNotifierProvider<
    NotificationPermissionsNotifier, NotificationPermissions>(
  NotificationPermissionsNotifier.new,
);

class ActiveAlarmNotifier extends Notifier<NativeAlarmPayload?> {
  @override
  NativeAlarmPayload? build() => null;

  void setAlarm(NativeAlarmPayload? payload) => state = payload;

  void clear() => state = null;
}

final activeAlarmProvider =
    NotifierProvider<ActiveAlarmNotifier, NativeAlarmPayload?>(
  ActiveAlarmNotifier.new,
);

class PendingTapTaskIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void setTaskId(String? taskId) => state = taskId;

  void clear() => state = null;
}

final pendingTapTaskIdProvider =
    NotifierProvider<PendingTapTaskIdNotifier, String?>(
  PendingTapTaskIdNotifier.new,
);

class AcknowledgedRemindersNotifier extends AsyncNotifier<Set<String>> {
  @override
  Future<Set<String>> build() async {
    return ref.read(notificationServiceProvider).loadAcknowledgedIds();
  }

  Future<void> acknowledge(String id) async {
    await ref.read(notificationServiceProvider).acknowledgeReminder(id);
    final current = state.asData?.value ?? <String>{};
    state = AsyncData({...current, id});
  }

  Future<void> reset() async {
    await ref.read(notificationServiceProvider).clearAcknowledged();
    state = const AsyncData(<String>{});
  }
}

final acknowledgedRemindersProvider =
    AsyncNotifierProvider<AcknowledgedRemindersNotifier, Set<String>>(
  AcknowledgedRemindersNotifier.new,
);

/// Combines active tasks with the reminder engine and user schedule config.
final reminderRecordsProvider = Provider<List<ReminderRecord>>((ref) {
  final tasks = ref.watch(tasksProvider).asData?.value ?? const [];
  final engine = ref.watch(reminderEngineProvider);
  final now = ref.watch(currentTimeProvider);
  final settings = ref.watch(settingsProvider);
  final acknowledged =
      ref.watch(acknowledgedRemindersProvider).asData?.value ??
          const <String>{};

  return engine.buildInAppReminderRecords(
    tasks,
    now: now,
    acknowledgedIds: acknowledged,
    config: settings.effectiveSchedule,
  );
});

final unacknowledgedAlertCountProvider = Provider<int>((ref) {
  final records = ref.watch(reminderRecordsProvider);
  final scheduledAlerts = records
      .where(
        (r) =>
            !r.isAcknowledged &&
            (r.kind == ReminderRecordKind.overdue ||
                r.kind == ReminderRecordKind.dueSoon),
      )
      .length;
  final unreadDelivered =
      ref.watch(deliveredHistoryProvider).where((d) => !d.isRead).length;
  return scheduledAlerts + unreadDelivered;
});
