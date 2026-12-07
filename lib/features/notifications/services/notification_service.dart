import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/app_constants.dart';
import '../../tasks/models/task_model.dart';

/// Android notification permission state, as seen by the app.
enum NotificationPermissionStatus {
  /// Notifications can be posted (and the channel is enabled).
  granted,

  /// Android 13+ runtime permission `POST_NOTIFICATIONS` is denied.
  denied,

  /// Posting is blocked by the user or the OS for another reason.
  blocked;

  String get label => switch (this) {
    NotificationPermissionStatus.granted => 'Granted',
    NotificationPermissionStatus.denied => 'Not granted',
    NotificationPermissionStatus.blocked => 'Blocked',
  };
}

/// Exact-alarm capability (`SCHEDULE_EXACT_ALARM` / `USE_EXACT_ALARM`).
enum ExactAlarmPermissionStatus {
  granted,

  /// Android 12+ requires the user to allow "Alarms & reminders".
  denied,

  /// Not required on this Android version.
  notApplicable;

  String get label => switch (this) {
    ExactAlarmPermissionStatus.granted => 'Allowed',
    ExactAlarmPermissionStatus.denied => 'Not allowed',
    ExactAlarmPermissionStatus.notApplicable => 'Not required',
  };
}

/// Snapshot of the platform capabilities the reminder engine depends on.
class NotificationPermissions {
  const NotificationPermissions({
    required this.notifications,
    required this.exactAlarms,
    this.fullScreenIntentAllowed = true,
    this.alarmsEnabledForApp = true,
  });

  const NotificationPermissions.unknown()
    : notifications = NotificationPermissionStatus.granted,
      exactAlarms = ExactAlarmPermissionStatus.notApplicable,
      fullScreenIntentAllowed = true,
      alarmsEnabledForApp = true;

  final NotificationPermissionStatus notifications;
  final ExactAlarmPermissionStatus exactAlarms;

  /// Android 14+ `USE_FULL_SCREEN_INTENT` allowance.
  final bool fullScreenIntentAllowed;

  /// Whether the alarm channel itself is enabled (users can disable a channel).
  final bool alarmsEnabledForApp;

  bool get canDeliver => notifications == NotificationPermissionStatus.granted;

  bool get canScheduleExactly =>
      exactAlarms != ExactAlarmPermissionStatus.denied;

  bool get isHealthy =>
      canDeliver &&
      canScheduleExactly &&
      fullScreenIntentAllowed &&
      alarmsEnabledForApp;
}

/// Abstraction for device notification scheduling.
///
/// Phase 1 shipped [InAppNotificationService] which only tracked in-app
/// acknowledgements. Phase 2 adds a real Android implementation; keeping this
/// interface means the rest of the app never talks to a plugin directly.
abstract class NotificationService {
  /// True when the implementation actually schedules OS-level notifications.
  bool get supportsBackgroundOsNotifications;

  /// Initialises channels/permissions plumbing. Safe to call more than once.
  Future<void> initialize();

  /// Schedules (or idempotently replaces) a reminder for [task].
  ///
  /// Implementations must tolerate being called repeatedly with the same task.
  Future<void> syncTaskReminders(TaskItem task);

  /// Removes every pending notification belonging to [taskId].
  Future<void> cancelTaskReminders(String taskId);

  /// Requests `POST_NOTIFICATIONS` from the user (Android 13+).
  Future<bool> requestNotificationPermission();

  /// Requests exact-alarm permission (Android 12+).
  Future<bool> requestExactAlarmPermission();

  /// Current capability snapshot.
  Future<NotificationPermissions> checkPermissions();

  /// Opens the OS screen where the user can enable notifications.
  Future<bool> openNotificationSettings();

  /// Opens the OS screen where the user can allow exact alarms.
  Future<bool> openExactAlarmSettings();

  Future<Set<String>> loadAcknowledgedIds();
  Future<void> acknowledgeReminder(String reminderId);
  Future<void> clearAcknowledged();
}

/// Phase 1 local implementation (in-app reminder tracking only).
///
/// Retained for desktop/web/test runs where the Android plugin is unavailable.
/// It deliberately schedules nothing rather than faking OS notifications.
class InAppNotificationService implements NotificationService {
  InAppNotificationService(this._prefs);

  final SharedPreferences _prefs;

  @override
  bool get supportsBackgroundOsNotifications => false;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> syncTaskReminders(TaskItem task) async {}

  @override
  Future<void> cancelTaskReminders(String taskId) async {}

  @override
  Future<bool> requestNotificationPermission() async => false;

  @override
  Future<bool> requestExactAlarmPermission() async => false;

  @override
  Future<NotificationPermissions> checkPermissions() async =>
      const NotificationPermissions(
        notifications: NotificationPermissionStatus.blocked,
        exactAlarms: ExactAlarmPermissionStatus.notApplicable,
        fullScreenIntentAllowed: false,
        alarmsEnabledForApp: false,
      );

  @override
  Future<bool> openNotificationSettings() async => false;

  @override
  Future<bool> openExactAlarmSettings() async => false;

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
}
