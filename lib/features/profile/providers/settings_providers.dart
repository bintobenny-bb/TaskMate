import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../notifications/models/alarm_tone.dart';
import '../../notifications/models/reminder_rule.dart';
import '../../notifications/models/reminder_schedule_config.dart';
import '../../tasks/models/task_enums.dart';
import '../../tasks/providers/task_providers.dart';
import '../models/user_settings.dart';
import '../services/settings_storage_service.dart';

final settingsStorageServiceProvider = Provider<SettingsStorageService>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return SettingsStorageService(prefs);
});

class SettingsNotifier extends Notifier<UserSettings> {
  @override
  UserSettings build() {
    return ref.read(settingsStorageServiceProvider).loadSettings();
  }

  Future<void> _save(UserSettings next) async {
    state = next;
    await ref.read(settingsStorageServiceProvider).saveSettings(next);
  }

  Future<void> updateDisplayName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await _save(state.copyWith(displayName: trimmed));
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      _save(state.copyWith(themeMode: mode));

  Future<void> setDefaultPriority(TaskPriority priority) =>
      _save(state.copyWith(defaultPriority: priority));

  Future<void> setDefaultReminderMode(ReminderMode mode) =>
      _save(state.copyWith(defaultReminderMode: mode));

  Future<void> setNotificationsEnabled(bool enabled) =>
      _save(state.copyWith(notificationsEnabled: enabled));

  Future<void> setAlarmSoundEnabled(bool enabled) async {
    await _save(
      state.copyWith(
        alarmSoundEnabled: enabled,
        alarmBehavior: state.alarmBehavior.copyWith(playSound: enabled),
      ),
    );
  }

  Future<void> setVibrationEnabled(bool enabled) async {
    await _save(
      state.copyWith(
        vibrationEnabled: enabled,
        alarmBehavior: state.alarmBehavior.copyWith(vibrate: enabled),
      ),
    );
  }

  Future<void> setSelectedAlarmTone(String tone) =>
      _save(state.copyWith(selectedAlarmTone: tone));

  Future<void> setAlarmTone(AlarmTone tone) =>
      _save(state.copyWith(selectedAlarmTone: tone.label));

  // ---------------------------------------------------------------------------
  // Phase 2: reminder cadence & alarm behaviour
  // ---------------------------------------------------------------------------

  Future<void> setReminderSchedule(ReminderScheduleConfig schedule) =>
      _save(state.copyWith(reminderSchedule: schedule));

  /// Replaces the automatic reminder offsets for one priority.
  Future<void> setPriorityOffsets(
    TaskPriority priority,
    List<Duration> offsets,
  ) {
    final cleaned =
        offsets
            .where((d) => d.inMinutes > 0)
            .map(clampReminderOffset)
            .toSet()
            .toList()
          ..sort((a, b) => b.compareTo(a));
    if (cleaned.isEmpty) return Future.value();
    return setReminderSchedule(
      state.reminderSchedule.withPriorityOffsets(priority, cleaned),
    );
  }

  Future<void> resetPriorityOffsets(TaskPriority priority) =>
      setReminderSchedule(state.reminderSchedule.resetPriority(priority));

  Future<void> resetAllScheduleDefaults() => setReminderSchedule(
    ReminderScheduleConfig(
      alarmWithin: state.reminderSchedule.alarmWithin,
      alertWithin: state.reminderSchedule.alertWithin,
      customRemindersEnabled: state.reminderSchedule.customRemindersEnabled,
    ),
  );

  Future<void> setAlarmWithin(Duration duration) {
    final schedule = state.reminderSchedule;
    final alert = schedule.alertWithin;
    final safeAlarm = duration > alert ? alert : duration;
    return setReminderSchedule(schedule.copyWith(alarmWithin: safeAlarm));
  }

  Future<void> setAlertWithin(Duration duration) {
    final schedule = state.reminderSchedule;
    final alarm = schedule.alarmWithin;
    final safeAlert = duration < alarm ? alarm : duration;
    return setReminderSchedule(schedule.copyWith(alertWithin: safeAlert));
  }

  Future<void> setCustomRemindersEnabled(bool enabled) => setReminderSchedule(
    state.reminderSchedule.copyWith(customRemindersEnabled: enabled),
  );

  Future<void> setDefaultSnoozeMinutes(int minutes) {
    final clamped = minutes.clamp(1, 120);
    final options = {...state.snoozeOptions, clamped}.toList()..sort();
    return _save(
      state.copyWith(defaultSnoozeMinutes: clamped, snoozeOptions: options),
    );
  }

  Future<void> setAlarmBehavior(AlarmBehavior behavior) async {
    await _save(
      state.copyWith(
        alarmBehavior: behavior,
        alarmSoundEnabled: behavior.playSound,
        vibrationEnabled: behavior.vibrate,
      ),
    );
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, UserSettings>(
  SettingsNotifier.new,
);
