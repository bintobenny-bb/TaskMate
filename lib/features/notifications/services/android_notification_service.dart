import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../profile/models/user_settings.dart';
import '../../profile/services/settings_storage_service.dart';
import '../../tasks/models/task_enums.dart';
import '../../tasks/models/task_model.dart';
import '../models/delivered_notification.dart';
import '../models/reminder_rule.dart';
import 'native_alarm_bridge.dart';
import 'notification_service.dart';
import 'reminder_planner.dart';

/// Production Android notification and alarm scheduling implementation.
///
/// Uses `flutter_local_notifications` + `timezone` for standard/alert scheduled
/// notifications and [NativeAlarmBridge] (`AlarmManager.setAlarmClock` +
/// `AlarmForegroundService`) for continuous audible deadline alarms.
class AndroidNotificationService implements NotificationService {
  AndroidNotificationService(
    this._prefs, {
    FlutterLocalNotificationsPlugin? plugin,
    NativeAlarmBridge? alarmBridge,
    ReminderPlanner? planner,
  })  : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
        _alarmBridge = alarmBridge ?? const NativeAlarmBridge(),
        _planner = planner ?? const ReminderPlanner(),
        _settingsStorage = SettingsStorageService(_prefs),
        _deliveryStorage = DeliveredNotificationStorage(_prefs);

  final SharedPreferences _prefs;
  final FlutterLocalNotificationsPlugin _plugin;
  final NativeAlarmBridge _alarmBridge;
  final ReminderPlanner _planner;
  final SettingsStorageService _settingsStorage;
  final DeliveredNotificationStorage _deliveryStorage;

  static const String _trackedIdsKey = 'taskmate_tracked_notif_ids_v1';

  final StreamController<String> _tapTaskIdController =
      StreamController<String>.broadcast();
  final StreamController<void> _deliveryChangedController =
      StreamController<void>.broadcast();

  bool _initialized = false;
  String? _initialLaunchTaskId;

  Stream<String> get onNotificationTapTaskId => _tapTaskIdController.stream;
  Stream<void> get onDeliveryHistoryChanged =>
      _deliveryChangedController.stream;
  String? consumeInitialLaunchTaskId() {
    final id = _initialLaunchTaskId;
    _initialLaunchTaskId = null;
    return id;
  }

  @override
  bool get supportsBackgroundOsNotifications =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<void> initialize() async {
    if (_initialized || !supportsBackgroundOsNotifications) return;

    try {
      await refreshLocalTimezone();

      const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidSettings);

      await _plugin.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: _handleNotificationResponse,
      );

      await _createNotificationChannels();

      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails != null &&
          launchDetails.didNotificationLaunchApp &&
          launchDetails.notificationResponse != null) {
        final taskId = _extractTaskId(launchDetails.notificationResponse!);
        if (taskId != null && taskId.isNotEmpty) {
          _initialLaunchTaskId = taskId;
        }
        await _recordDeliveryFromResponse(launchDetails.notificationResponse!);
      }

      _initialized = true;
    } on MissingPluginException {
      // Safe no-op in headless widget tests without Android plugin bindings.
    }
  }

  Future<void> refreshLocalTimezone() async {
    tz_data.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }
  }

  Future<void> _createNotificationChannels() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;

    final channels = [
      const AndroidNotificationChannel(
        'taskmate_low',
        'Low Priority Reminders',
        description: 'Scheduled reminders for low-priority tasks',
        importance: Importance.defaultImportance,
      ),
      const AndroidNotificationChannel(
        'taskmate_medium',
        'Medium Priority Reminders',
        description: 'Scheduled reminders for medium-priority tasks',
        importance: Importance.high,
      ),
      const AndroidNotificationChannel(
        'taskmate_high',
        'High Priority Reminders',
        description: 'Time-sensitive reminders for high-priority tasks',
        importance: Importance.high,
      ),
      const AndroidNotificationChannel(
        'taskmate_urgent',
        'Urgent Deadline Alerts',
        description: 'Critical reminders for urgent tasks',
        importance: Importance.max,
        enableVibration: true,
      ),
    ];

    for (final channel in channels) {
      await android.createNotificationChannel(channel);
    }
  }

  void _handleNotificationResponse(NotificationResponse response) {
    _recordDeliveryFromResponse(response);
    final taskId = _extractTaskId(response);
    if (taskId != null && taskId.isNotEmpty) {
      _tapTaskIdController.add(taskId);
    }
  }

  String? _extractTaskId(NotificationResponse response) {
    final payload = response.payload;
    if (payload == null || payload.isEmpty) return null;
    try {
      final map = jsonDecode(payload);
      if (map is Map<String, dynamic>) {
        return map['taskId'] as String?;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _recordDeliveryFromResponse(
    NotificationResponse response,
  ) async {
    final payload = response.payload;
    if (payload == null || payload.isEmpty) return;
    try {
      final map = jsonDecode(payload);
      if (map is! Map<String, dynamic>) return;
      final taskId = map['taskId'] as String?;
      if (taskId == null || taskId.isEmpty) return;

      final notifId = (map['notificationId'] as num?)?.toInt() ?? 0;
      final levelName = map['alertLevel'] as String?;
      final level = ReminderAlertLevel.values.firstWhere(
        (e) => e.name == levelName,
        orElse: () => ReminderAlertLevel.notification,
      );
      final dueIso = map['dueDateTimeIso'] as String?;
      final scheduledIso = map['scheduledAtIso'] as String?;

      final record = DeliveredNotificationRecord(
        id: 'delivered_${notifId}_${scheduledIso ?? ''}',
        taskId: taskId,
        taskTitle: map['title'] as String? ?? 'Task Reminder',
        priority: TaskPriority.fromName(map['priority'] as String?),
        dueDateTime: dueIso != null
            ? DateTime.parse(dueIso).toLocal()
            : DateTime.now(),
        deliveredAt: scheduledIso != null
            ? DateTime.parse(scheduledIso).toLocal()
            : DateTime.now(),
        reason: map['reason'] as String? ?? 'Scheduled reminder opened',
        alertLevel: level,
        deliveryOutcome: AlarmDeliveryOutcome.notificationOnly,
        stages: const ['notification_displayed'],
        isRead: true,
      );

      await _deliveryStorage.append(record);
      _deliveryChangedController.add(null);
    } catch (_) {}
  }

  @override
  Future<void> syncTaskReminders(TaskItem task) async {
    if (!supportsBackgroundOsNotifications) return;
    await initialize();

    await cancelTaskReminders(task.id);

    final settings = _settingsStorage.loadSettings();
    if (!settings.notificationsEnabled ||
        task.isCompleted ||
        task.reminderMode == ReminderMode.none) {
      return;
    }

    final now = DateTime.now();
    final occurrences = _planner.planForTask(
      task,
      now: now,
      config: settings.effectiveSchedule,
    );
    if (occurrences.isEmpty) return;

    final perms = await checkPermissions();
    final scheduleMode = perms.canScheduleExactly
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;

    final scheduledNotifIds = <int>[];

    for (final occurrence in occurrences) {
      var triggerAt = occurrence.timestamp;
      if (!perms.canScheduleExactly) {
        triggerAt = triggerAt.add(inexactJitter(occurrence.occurrenceKey));
      }
      if (!triggerAt.isAfter(now)) continue;

      if (occurrence.alertLevel == ReminderAlertLevel.alarm &&
          settings.alarmSoundEnabled) {
        await _alarmBridge.scheduleAlarm(
          NativeAlarmPayload(
            alarmId: occurrence.notificationId,
            taskId: task.id,
            taskTitle: task.title,
            priority: task.priority,
            dueDateTime: task.dueDateTime,
            triggerAtMillis: triggerAt.millisecondsSinceEpoch,
            reason: occurrence.reason,
            soundKey: settings.alarmTone.key,
            vibrate: settings.vibrationEnabled,
            occurrenceKey: occurrence.occurrenceKey,
            alertLevel: occurrence.alertLevel.name,
            playSound: settings.alarmBehavior.playSound,
            fullScreen: settings.alarmBehavior.useFullScreen,
            maxDurationMinutes: settings.alarmBehavior.maxDurationMinutes,
          ),
        );
        continue;
      }

      final tzTime = tz.TZDateTime.from(triggerAt, tz.local);
      final channelId = _channelIdForPriority(task.priority);
      final channelName = _channelNameForPriority(task.priority);
      final isUrgentAlert = occurrence.alertLevel == ReminderAlertLevel.alert ||
          task.priority == TaskPriority.urgent;

      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          channelName,
          importance: isUrgentAlert ? Importance.max : Importance.high,
          priority: isUrgentAlert ? Priority.max : Priority.high,
          playSound: true,
          enableVibration: settings.vibrationEnabled,
          category: AndroidNotificationCategory.reminder,
          fullScreenIntent:
              occurrence.alertLevel == ReminderAlertLevel.alarm &&
              settings.alarmBehavior.useFullScreen,
          subText: '${task.priority.label} Priority',
        ),
      );

      final payload = jsonEncode({
        'taskId': task.id,
        'notificationId': occurrence.notificationId,
        'title': task.title,
        'priority': task.priority.name,
        'dueDateTimeIso': task.dueDateTime.toIso8601String(),
        'scheduledAtIso': triggerAt.toIso8601String(),
        'reason': occurrence.reason,
        'alertLevel': occurrence.alertLevel.name,
      });

      final bodyText =
          '${occurrence.reason} • Due ${DateTimeUtils.formatDateTime(task.dueDateTime)}';

      try {
        await _plugin.zonedSchedule(
          id: occurrence.notificationId,
          title: '[${task.priority.label}] ${task.title}',
          body: bodyText,
          scheduledDate: tzTime,
          notificationDetails: details,
          androidScheduleMode: scheduleMode,
          payload: payload,
        );
        scheduledNotifIds.add(occurrence.notificationId);
      } catch (_) {
        // Fallback cleanly if OS rejects exact scheduling due to concurrent permission revocation
        if (scheduleMode != AndroidScheduleMode.inexactAllowWhileIdle) {
          try {
            await _plugin.zonedSchedule(
              id: occurrence.notificationId,
              title: '[${task.priority.label}] ${task.title}',
              body: bodyText,
              scheduledDate: tzTime,
              notificationDetails: details,
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
              payload: payload,
            );
            scheduledNotifIds.add(occurrence.notificationId);
          } catch (_) {}
        }
      }
    }

    await _saveTrackedIds(task.id, scheduledNotifIds);
  }

  /// Schedules a snooze alarm/notification [minutes] from now.
  Future<void> scheduleSnooze({
    required TaskItem task,
    required int minutes,
    String? customReason,
  }) async {
    if (!supportsBackgroundOsNotifications) return;
    await initialize();

    final settings = _settingsStorage.loadSettings();
    final safeMinutes = minutes.clamp(1, 240);
    final triggerAt = DateTime.now().add(Duration(minutes: safeMinutes));
    final alarmId = taskmateNotificationId(
      'snooze_${task.id}_${triggerAt.millisecondsSinceEpoch ~/ 60000}',
    );
    final reason = customReason ?? 'Snoozed for $safeMinutes min';

    if (settings.alarmSoundEnabled) {
      await _alarmBridge.scheduleAlarm(
        NativeAlarmPayload(
          alarmId: alarmId,
          taskId: task.id,
          taskTitle: task.title,
          priority: task.priority,
          dueDateTime: task.dueDateTime,
          triggerAtMillis: triggerAt.millisecondsSinceEpoch,
          reason: reason,
          soundKey: settings.alarmTone.key,
          vibrate: settings.vibrationEnabled,
          occurrenceKey:
              'snooze_${task.id}_${triggerAt.millisecondsSinceEpoch ~/ 60000}',
          alertLevel: ReminderAlertLevel.alarm.name,
          playSound: settings.alarmBehavior.playSound,
          fullScreen: settings.alarmBehavior.useFullScreen,
          maxDurationMinutes: settings.alarmBehavior.maxDurationMinutes,
          isSnooze: true,
        ),
      );
    } else {
      final perms = await checkPermissions();
      final tzTime = tz.TZDateTime.from(triggerAt, tz.local);
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          _channelIdForPriority(task.priority),
          _channelNameForPriority(task.priority),
          importance: Importance.max,
          priority: Priority.max,
          playSound: false,
          enableVibration: settings.vibrationEnabled,
        ),
      );
      await _plugin.zonedSchedule(
        id: alarmId,
        title: '[Snoozed] ${task.title}',
        body: '$reason • Due ${DateTimeUtils.formatDateTime(task.dueDateTime)}',
        scheduledDate: tzTime,
        notificationDetails: details,
        androidScheduleMode: perms.canScheduleExactly
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        payload: jsonEncode({
          'taskId': task.id,
          'notificationId': alarmId,
          'title': task.title,
          'priority': task.priority.name,
          'dueDateTimeIso': task.dueDateTime.toIso8601String(),
          'scheduledAtIso': triggerAt.toIso8601String(),
          'reason': reason,
          'alertLevel': ReminderAlertLevel.alert.name,
        }),
      );
      final tracked = _loadTrackedIds();
      final existing = tracked[task.id] ?? <int>[];
      await _saveTrackedIds(task.id, {...existing, alarmId}.toList());
    }
  }

  @override
  Future<void> cancelTaskReminders(String taskId) async {
    if (!supportsBackgroundOsNotifications) return;

    await _alarmBridge.cancelTaskAlarms(taskId);

    final tracked = _loadTrackedIds();
    final ids = tracked[taskId] ?? const <int>[];
    for (final id in ids) {
      await _plugin.cancel(id: id);
    }
    if (tracked.containsKey(taskId)) {
      tracked.remove(taskId);
      await _saveAllTrackedIds(tracked);
    }
  }

  /// Reconciles all persisted tasks on startup, timezone change, or settings update.
  Future<List<PendingNativeAlarmAction>> reconcileAllTasks(
    List<TaskItem> tasks,
  ) async {
    if (!supportsBackgroundOsNotifications) return const [];
    await initialize();
    await refreshLocalTimezone();

    // 1. Ingest any native alarm deliveries recorded while the app was closed
    final deliveredEvents = await _alarmBridge.consumeDeliveredEvents();
    if (deliveredEvents.isNotEmpty) {
      final records = [
        for (final ev in deliveredEvents)
          DeliveredNotificationRecord(
            id: 'alarm_${ev.alarmId}_${ev.deliveredAt.millisecondsSinceEpoch}',
            taskId: ev.taskId,
            taskTitle: ev.taskTitle,
            priority: ev.priority,
            dueDateTime: ev.dueDateTime,
            deliveredAt: ev.deliveredAt,
            reason: ev.reason,
            alertLevel: ReminderAlertLevel.alarm,
            deliveryOutcome: ev.deliveryOutcome,
            stages: ev.stages,
            diagnosticNote: ev.diagnosticNote,
          ),
      ];
      await _deliveryStorage.appendMany(records);
      _deliveryChangedController.add(null);
    }

    // Mirror current alarm preferences to native AlarmStore
    final currentSettings = _settingsStorage.loadSettings();
    await _alarmBridge.setSnoozeMinutes(currentSettings.defaultSnoozeMinutes);
    await _alarmBridge.setAlarmSettings(
      playSound: currentSettings.alarmSoundEnabled,
      vibrate: currentSettings.vibrationEnabled,
      soundKey: currentSettings.alarmTone.key,
    );

    // 2. Consume native actions (complete/dismiss/snooze) triggered from notification buttons
    final pendingActions = await _alarmBridge.consumePendingActions();

    // 3. Cancel obsolete notification IDs for deleted/completed tasks
    final activeIds = tasks.where((t) => !t.isCompleted).map((t) => t.id).toSet();
    final tracked = _loadTrackedIds();
    final obsoleteTaskIds =
        tracked.keys.where((id) => !activeIds.contains(id)).toList();
    for (final id in obsoleteTaskIds) {
      await cancelTaskReminders(id);
    }

    // 4. Reconcile active tasks without creating duplicates
    final settings = _settingsStorage.loadSettings();
    if (!settings.notificationsEnabled) {
      await _plugin.cancelAllPendingNotifications();
      await _alarmBridge.cancelAllAlarms();
      await _saveAllTrackedIds({});
      return pendingActions;
    }

    for (final task in tasks) {
      if (!task.isCompleted) {
        await syncTaskReminders(task);
      }
    }

    return pendingActions;
  }

  Future<void> stopActiveAlarm() => _alarmBridge.stopActiveAlarm();

  Future<NativeAlarmPayload?> getActiveAlarm() => _alarmBridge.getActiveAlarm();

  Future<bool> triggerTestAlarm(UserSettings settings) {
    return _alarmBridge.triggerTestAlarm(
      soundKey: settings.alarmTone.key,
      vibrate: settings.vibrationEnabled,
    );
  }

  @override
  Future<bool> requestNotificationPermission() async {
    if (!supportsBackgroundOsNotifications) return false;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? false;
  }

  @override
  Future<bool> requestExactAlarmPermission() async {
    if (!supportsBackgroundOsNotifications) return false;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final granted = await android?.requestExactAlarmsPermission();
    return granted ?? await _alarmBridge.canScheduleExactAlarms();
  }

  @override
  Future<NotificationPermissions> checkPermissions() async {
    if (!supportsBackgroundOsNotifications) {
      return const NotificationPermissions(
        notifications: NotificationPermissionStatus.blocked,
        exactAlarms: ExactAlarmPermissionStatus.notApplicable,
        fullScreenIntentAllowed: false,
        alarmsEnabledForApp: false,
      );
    }
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final notifEnabled = await android?.areNotificationsEnabled() ?? false;
    final exactAllowed = await android?.canScheduleExactNotifications() ??
        await _alarmBridge.canScheduleExactAlarms();
    final fsiAllowed = await _alarmBridge.canUseFullScreenIntent();

    return NotificationPermissions(
      notifications: notifEnabled
          ? NotificationPermissionStatus.granted
          : NotificationPermissionStatus.denied,
      exactAlarms: exactAllowed
          ? ExactAlarmPermissionStatus.granted
          : ExactAlarmPermissionStatus.denied,
      fullScreenIntentAllowed: fsiAllowed,
      alarmsEnabledForApp: notifEnabled,
    );
  }

  @override
  Future<bool> openNotificationSettings() async {
    if (!supportsBackgroundOsNotifications) return false;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final ok = await android?.openAppNotificationSettings();
    if (ok == true) return true;
    return _alarmBridge.openAppNotificationSettings();
  }

  @override
  Future<bool> openExactAlarmSettings() =>
      _alarmBridge.openExactAlarmSettings();

  Future<bool> openBatteryOptimizationSettings() =>
      _alarmBridge.openBatteryOptimizationSettings();

  Future<bool> openFullScreenIntentSettings() =>
      _alarmBridge.openFullScreenIntentSettings();

  Future<bool> openAppDetailsSettings() =>
      _alarmBridge.openAppDetailsSettings();

  Future<List<AlarmDiagnosticEntry>> getDiagnosticLogs() =>
      _alarmBridge.getDiagnosticLogs();

  Future<void> clearDiagnosticLogs() => _alarmBridge.clearDiagnosticLogs();

  Future<String?> consumeLaunchAlarmTaskId() =>
      _alarmBridge.consumeLaunchAlarmTaskId();

  @override
  Future<Set<String>> loadAcknowledgedIds() async {
    final list = _prefs.getStringList(AppConstants.reminderHistoryStorageKey);
    return list?.toSet() ?? <String>{};
  }

  @override
  Future<void> acknowledgeReminder(String reminderId) async {
    final current = await loadAcknowledgedIds();
    current.add(reminderId);
    await _prefs.setStringList(
      AppConstants.reminderHistoryStorageKey,
      current.toList(),
    );
  }

  @override
  Future<void> clearAcknowledged() async {
    await _prefs.remove(AppConstants.reminderHistoryStorageKey);
  }

  String _channelIdForPriority(TaskPriority priority) => switch (priority) {
        TaskPriority.low => 'taskmate_low',
        TaskPriority.medium => 'taskmate_medium',
        TaskPriority.high => 'taskmate_high',
        TaskPriority.urgent => 'taskmate_urgent',
      };

  String _channelNameForPriority(TaskPriority priority) => switch (priority) {
        TaskPriority.low => 'Low Priority Reminders',
        TaskPriority.medium => 'Medium Priority Reminders',
        TaskPriority.high => 'High Priority Reminders',
        TaskPriority.urgent => 'Urgent Deadline Alerts',
      };

  Map<String, List<int>> _loadTrackedIds() {
    final raw = _prefs.getString(_trackedIdsKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return {};
      return {
        for (final entry in decoded.entries)
          if (entry.value is List)
            entry.key: (entry.value as List)
                .whereType<num>()
                .map((e) => e.toInt())
                .toList(),
      };
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveTrackedIds(String taskId, List<int> ids) async {
    final all = _loadTrackedIds();
    if (ids.isEmpty) {
      all.remove(taskId);
    } else {
      all[taskId] = ids;
    }
    await _saveAllTrackedIds(all);
  }

  Future<void> _saveAllTrackedIds(Map<String, List<int>> map) async {
    await _prefs.setString(_trackedIdsKey, jsonEncode(map));
  }

  void dispose() {
    _tapTaskIdController.close();
    _deliveryChangedController.close();
  }
}
