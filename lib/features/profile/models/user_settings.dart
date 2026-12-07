import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../notifications/models/alarm_tone.dart';
import '../../notifications/models/reminder_schedule_config.dart';
import '../../notifications/models/reminder_rule.dart';
import '../../tasks/models/task_enums.dart';

/// Persisted local user profile and preferences.
///
/// Phase 1 fields are preserved verbatim so existing installs keep their
/// settings; Phase 2 adds reminder cadence, alarm behaviour and snooze options.
class UserSettings {
  const UserSettings({
    this.displayName = 'Alex',
    this.themeMode = ThemeMode.dark,
    this.defaultPriority = TaskPriority.medium,
    this.defaultReminderMode = ReminderMode.automatic,
    this.notificationsEnabled = true,
    this.alarmSoundEnabled = true,
    this.vibrationEnabled = true,
    this.selectedAlarmTone = 'Pulse Chime (Default)',
    this.reminderSchedule = const ReminderScheduleConfig(),
    this.defaultSnoozeMinutes = 10,
    this.snoozeOptions = const [5, 10, 15, 30],
    this.alarmBehavior = const AlarmBehavior(),
  });

  final String displayName;
  final ThemeMode themeMode;
  final TaskPriority defaultPriority;
  final ReminderMode defaultReminderMode;

  /// When false, no reminders are scheduled at all (existing pending alarms are
  /// cancelled) while the in-app countdowns keep working.
  final bool notificationsEnabled;

  /// When false, alarm reminders present silently (notification + full-screen
  /// alarm UI without audio). Useful for quiet environments.
  final bool alarmSoundEnabled;
  final bool vibrationEnabled;

  /// Display label of the selected tone (kept for Phase 1 compatibility).
  final String selectedAlarmTone;

  /// Priority cadence, alert thresholds and custom reminder behaviour.
  final ReminderScheduleConfig reminderSchedule;

  /// Default snooze duration offered first on the alarm screen.
  final int defaultSnoozeMinutes;

  /// Snooze presets shown on the alarm screen.
  final List<int> snoozeOptions;

  /// Audio/vibration/full-screen/duration configuration for alarms.
  final AlarmBehavior alarmBehavior;

  AlarmTone get alarmTone => AlarmTone.fromLabel(selectedAlarmTone);

  UserSettings copyWith({
    String? displayName,
    ThemeMode? themeMode,
    TaskPriority? defaultPriority,
    ReminderMode? defaultReminderMode,
    bool? notificationsEnabled,
    bool? alarmSoundEnabled,
    bool? vibrationEnabled,
    String? selectedAlarmTone,
    ReminderScheduleConfig? reminderSchedule,
    int? defaultSnoozeMinutes,
    List<int>? snoozeOptions,
    AlarmBehavior? alarmBehavior,
  }) {
    return UserSettings(
      displayName: displayName ?? this.displayName,
      themeMode: themeMode ?? this.themeMode,
      defaultPriority: defaultPriority ?? this.defaultPriority,
      defaultReminderMode: defaultReminderMode ?? this.defaultReminderMode,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      alarmSoundEnabled: alarmSoundEnabled ?? this.alarmSoundEnabled,
      vibrationEnabled: vibrationEnabled ?? this.vibrationEnabled,
      selectedAlarmTone: selectedAlarmTone ?? this.selectedAlarmTone,
      reminderSchedule: reminderSchedule ?? this.reminderSchedule,
      defaultSnoozeMinutes: defaultSnoozeMinutes ?? this.defaultSnoozeMinutes,
      snoozeOptions: snoozeOptions ?? this.snoozeOptions,
      alarmBehavior: alarmBehavior ?? this.alarmBehavior,
    );
  }

  /// Effective alert thresholds taking the sound toggle into account.
  ///
  /// When the alarm sound is disabled, near-deadline reminders still open the
  /// alarm UI but resolve to [ReminderAlertLevel.notification] so the platform
  /// does not play audio.
  ReminderScheduleConfig get effectiveSchedule {
    if (alarmSoundEnabled) return reminderSchedule;
    return reminderSchedule.copyWith(alarmWithin: Duration.zero);
  }

  Map<String, dynamic> toJson() {
    return {
      'displayName': displayName,
      'themeMode': themeMode.name,
      'defaultPriority': defaultPriority.name,
      'defaultReminderMode': defaultReminderMode.name,
      'notificationsEnabled': notificationsEnabled,
      'alarmSoundEnabled': alarmSoundEnabled,
      'vibrationEnabled': vibrationEnabled,
      'selectedAlarmTone': selectedAlarmTone,
      'reminderSchedule': reminderSchedule.toJson(),
      'defaultSnoozeMinutes': defaultSnoozeMinutes,
      'snoozeOptions': snoozeOptions,
      'alarmBehavior': alarmBehavior.toJson(),
    };
  }

  factory UserSettings.fromJson(Map<String, dynamic> json) {
    final themeName = json['themeMode'] as String?;
    final themeMode = ThemeMode.values.firstWhere(
      (m) => m.name == themeName,
      orElse: () => ThemeMode.dark,
    );

    final rawSchedule = json['reminderSchedule'];
    final rawSnooze = json['snoozeOptions'];
    final rawBehavior = json['alarmBehavior'];

    final snooze = rawSnooze is List
        ? rawSnooze.whereType<num>().map((e) => e.toInt()).toList()
        : const <int>[];
    final validSnooze = snooze.where((m) => m > 0 && m <= 120).toList();

    final defaultSnooze = (json['defaultSnoozeMinutes'] as num?)?.toInt() ?? 10;

    return UserSettings(
      displayName: (json['displayName'] as String?)?.trim().isNotEmpty == true
          ? (json['displayName'] as String).trim()
          : 'Alex',
      themeMode: themeMode,
      defaultPriority: TaskPriority.fromName(
        json['defaultPriority'] as String?,
      ),
      defaultReminderMode: ReminderMode.fromName(
        json['defaultReminderMode'] as String?,
      ),
      notificationsEnabled: json['notificationsEnabled'] as bool? ?? true,
      alarmSoundEnabled: json['alarmSoundEnabled'] as bool? ?? true,
      vibrationEnabled: json['vibrationEnabled'] as bool? ?? true,
      selectedAlarmTone:
          json['selectedAlarmTone'] as String? ?? 'Pulse Chime (Default)',
      reminderSchedule: rawSchedule is Map<String, dynamic>
          ? ReminderScheduleConfig.fromJson(rawSchedule)
          : const ReminderScheduleConfig(),
      defaultSnoozeMinutes: defaultSnooze > 0 && defaultSnooze <= 120
          ? defaultSnooze
          : 10,
      snoozeOptions: validSnooze.isEmpty ? const [5, 10, 15, 30] : validSnooze,
      alarmBehavior: rawBehavior is Map<String, dynamic>
          ? AlarmBehavior.fromJson(rawBehavior)
          : const AlarmBehavior(),
    );
  }

  String encode() => jsonEncode(toJson());

  static UserSettings decode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return UserSettings.fromJson(decoded);
      }
    } catch (_) {}
    return const UserSettings();
  }
}
