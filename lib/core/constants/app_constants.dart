/// Application-wide constants for TaskMate.
abstract final class AppConstants {
  static const String appName = 'TaskMate';
  static const String appFullTitle = 'TaskMate – Smart Task & Reminder';
  static const String appVersion = '2.0.0 (Phase 2)';

  static const String tasksStorageKey = 'taskmate_tasks_v1';
  static const String settingsStorageKey = 'taskmate_settings_v1';
  static const String reminderHistoryStorageKey = 'taskmate_reminders_v1';

  // Phase 2 storage
  static const String deliveredNotificationsKey =
      'taskmate_delivered_notifications_v1';
  static const String snoozesStorageKey = 'taskmate_snoozes_v1';
  static const String notificationWatermarkKey =
      'taskmate_notification_watermark_v1';
  static const String lastReconcileKey = 'taskmate_last_reconcile_v1';

  static const double maxContentWidth = 760;

  static const List<String> defaultCategories = [
    'Work',
    'Personal',
    'Study',
    'Health',
    'Finance',
    'Errands',
  ];

  static const List<String> alarmToneOptions = [
    'Pulse Chime (Default)',
    'Crystal Bell',
    'Urgent Beacon',
    'Soft Horizon',
  ];

  // Phase 2 Android notification channels
  static const String notificationChannelId = 'taskmate_reminders_v1';
  static const String alertChannelId = 'taskmate_alerts_v1';
  static const String alarmChannelId = 'taskmate_alarm_channel_v1';
  static const String notificationChannelGroupId = 'taskmate_reminders';

  /// Upper bound of delivered-notification history entries kept on device.
  static const int deliveredHistoryLimit = 300;
}
