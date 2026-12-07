import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../shared/widgets/responsive_container.dart';
import '../../notifications/models/alarm_tone.dart';
import '../../notifications/models/reminder_rule.dart';
import '../../notifications/providers/notification_providers.dart';
import '../../notifications/screens/alarm_screen.dart';
import '../../notifications/services/android_notification_service.dart';
import '../../notifications/services/native_alarm_bridge.dart';
import '../../notifications/services/notification_service.dart';
import '../../tasks/models/task_enums.dart';
import '../../tasks/providers/task_providers.dart';
import '../../tasks/widgets/priority_badge.dart';
import '../models/user_settings.dart';
import '../providers/settings_providers.dart';

/// User profile and comprehensive reminder/alarm/application settings screen.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _reconcileAfterSettingChange(WidgetRef ref) async {
    await ref.read(tasksProvider.notifier).reconcileReminders();
  }

  Future<void> _editDisplayName(
    BuildContext context,
    WidgetRef ref,
    String currentName,
  ) async {
    final controller = TextEditingController(text: currentName);
    String? error;

    final updated = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Edit Display Name'),
          content: TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: 'Display Name',
              hintText: 'Enter your name',
              errorText: error,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final val = controller.text.trim();
                if (val.isEmpty) {
                  setDialogState(() => error = 'Name cannot be empty.');
                  return;
                }
                Navigator.of(dialogContext).pop(val);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();

    if (updated != null) {
      await ref.read(settingsProvider.notifier).updateDisplayName(updated);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Display name updated.')),
        );
      }
    }
  }

  Future<void> _selectAlarmTone(
    BuildContext context,
    WidgetRef ref,
    AlarmTone currentTone,
  ) async {
    final chosen = await showDialog<AlarmTone>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Alarm Sound Tone'),
        children: [
          for (final tone in AlarmTone.values)
            ListTile(
              leading: Icon(
                tone == currentTone
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: tone == currentTone ? AppColors.primary : null,
              ),
              title: Text(tone.label),
              onTap: () => Navigator.of(dialogContext).pop(tone),
            ),
        ],
      ),
    );

    if (chosen != null) {
      await ref.read(settingsProvider.notifier).setAlarmTone(chosen);
      await _reconcileAfterSettingChange(ref);
    }
  }

  Future<void> _selectDefaultSnooze(
    BuildContext context,
    WidgetRef ref,
    int currentMinutes,
  ) async {
    final chosen = await showDialog<int>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Default Snooze Duration'),
        children: [
          for (final mins in const [5, 10, 15, 30])
            ListTile(
              leading: Icon(
                mins == currentMinutes
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: mins == currentMinutes ? AppColors.primary : null,
              ),
              title: Text('$mins minutes'),
              onTap: () => Navigator.of(dialogContext).pop(mins),
            ),
        ],
      ),
    );

    if (chosen != null) {
      await ref.read(settingsProvider.notifier).setDefaultSnoozeMinutes(chosen);
    }
  }

  Future<void> _editPriorityCadence(
    BuildContext context,
    WidgetRef ref,
    TaskPriority priority,
    List<Duration> currentOffsets,
  ) async {
    const candidates = <Duration>[
      Duration(hours: 72),
      Duration(hours: 48),
      Duration(hours: 24),
      Duration(hours: 12),
      Duration(hours: 6),
      Duration(hours: 3),
      Duration(hours: 1),
      Duration(minutes: 30),
      Duration(minutes: 15),
      Duration(minutes: 10),
      Duration(minutes: 5),
    ];

    final selected = currentOffsets.toSet();
    final saved = await showDialog<List<Duration>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('${priority.label} Priority Schedule'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Choose which automatic reminders are scheduled before deadlines for ${priority.label.toLowerCase()} priority tasks:',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final d in candidates)
                      FilterChip(
                        label: Text(formatLeadDuration(d)),
                        selected: selected.any(
                          (e) => e.inMinutes == d.inMinutes,
                        ),
                        onSelected: (isSel) {
                          setDialogState(() {
                            if (isSel) {
                              selected.add(d);
                            } else if (selected.length > 1) {
                              selected.removeWhere(
                                (e) => e.inMinutes == d.inMinutes,
                              );
                            }
                          });
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await ref
                    .read(settingsProvider.notifier)
                    .resetPriorityOffsets(priority);
                await _reconcileAfterSettingChange(ref);
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
              },
              child: const Text('Reset Default'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final list = selected.toList()
                  ..sort((a, b) => b.compareTo(a));
                Navigator.of(dialogContext).pop(list);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (saved != null && saved.isNotEmpty) {
      await ref
          .read(settingsProvider.notifier)
          .setPriorityOffsets(priority, saved);
      await _reconcileAfterSettingChange(ref);
    }
  }

  Future<void> _triggerTestAlarm(
    BuildContext context,
    WidgetRef ref,
    UserSettings settings,
  ) async {
    final service = ref.read(notificationServiceProvider);
    final now = DateTime.now();
    final testPayload = NativeAlarmPayload(
      alarmId: 99999,
      taskId: 'test_alarm_task',
      taskTitle: 'Test Alarm – TaskMate',
      priority: TaskPriority.urgent,
      dueDateTime: now.add(const Duration(minutes: 5)),
      triggerAtMillis: now.millisecondsSinceEpoch,
      reason: 'Alarm audio & vibration check from Settings',
      soundKey: settings.alarmTone.key,
      vibrate: settings.vibrationEnabled,
    );

    if (service is AndroidNotificationService) {
      await service.triggerTestAlarm(settings);
    }

    if (context.mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => AlarmScreen(alarm: testPayload),
        ),
      );
    }
  }

  void _showAboutDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('About TaskMate'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppConstants.appFullTitle,
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 6),
            Text('Version: ${AppConstants.appVersion}'),
            SizedBox(height: 10),
            Text(
              'Smart productivity with priority-driven local reminders, native Android alarm foreground playback, snooze/dismiss controls, and reboot recovery.',
            ),
            SizedBox(height: 10),
            Text(
              'Note on Android reliability: Battery optimization, Doze mode, OEM background killers, or revoked notification/exact-alarm permissions can restrict delivery if disabled in system settings.',
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final tasks = ref.watch(tasksProvider).asData?.value ?? const [];
    final permissionsAsync = ref.watch(notificationPermissionsProvider);
    final notifService = ref.watch(notificationServiceProvider);
    final colors = context.appColors;
    final theme = Theme.of(context);

    final initials = settings.displayName.isNotEmpty
        ? settings.displayName
            .trim()
            .split(RegExp(r'\s+'))
            .take(2)
            .map((part) => part[0].toUpperCase())
            .join()
        : 'TM';

    return Scaffold(
      appBar: AppBar(title: const Text('Profile & Settings')),
      body: SingleChildScrollView(
        child: ResponsiveContainer(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // User Profile Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 28,
                        backgroundColor: AppColors.primary,
                        child: Text(
                          initials,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              settings.displayName,
                              style: theme.textTheme.titleLarge,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Local Profile • ${tasks.length} saved task(s)',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _editDisplayName(
                          context,
                          ref,
                          settings.displayName,
                        ),
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: const Text('Edit'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // Android Permissions & Reliability
              Text(
                'Android Permissions & Reliability',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              Card(
                child: permissionsAsync.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (_, _) => const ListTile(
                    title: Text('Unable to inspect system permissions'),
                  ),
                  data: (perms) {
                    final isAndroid =
                        notifService.supportsBackgroundOsNotifications;
                    return Column(
                      children: [
                        ListTile(
                          leading: Icon(
                            perms.canDeliver
                                ? Icons.check_circle_outline_rounded
                                : Icons.notifications_off_outlined,
                            color: perms.canDeliver
                                ? colors.success
                                : colors.warning,
                          ),
                          title: const Text('Notification Permission'),
                          subtitle: Text(
                            isAndroid
                                ? '${perms.notifications.label} • Needed to show deadline reminders & alarm controls.'
                                : 'Only applicable on Android devices.',
                          ),
                          trailing: isAndroid && !perms.canDeliver
                              ? FilledButton(
                                  onPressed: () async {
                                    final ok = await ref
                                        .read(
                                          notificationPermissionsProvider
                                              .notifier,
                                        )
                                        .requestNotifications();
                                    if (!ok) {
                                      await notifService
                                          .openNotificationSettings();
                                    }
                                    await _reconcileAfterSettingChange(ref);
                                  },
                                  child: const Text('Allow'),
                                )
                              : (isAndroid
                                  ? TextButton(
                                      onPressed:
                                          notifService.openNotificationSettings,
                                      child: const Text('Settings'),
                                    )
                                  : null),
                        ),
                        const Divider(),
                        ListTile(
                          leading: Icon(
                            perms.canScheduleExactly
                                ? Icons.alarm_on_rounded
                                : Icons.alarm_off_rounded,
                            color: perms.canScheduleExactly
                                ? colors.success
                                : colors.warning,
                          ),
                          title: const Text('Exact Alarm Permission'),
                          subtitle: Text(
                            isAndroid
                                ? '${perms.exactAlarms.label} • Needed on Android 12+ for exact deadline alarms through Doze.'
                                : 'Only applicable on Android devices.',
                          ),
                          trailing: isAndroid &&
                                  perms.exactAlarms ==
                                      ExactAlarmPermissionStatus.denied
                              ? FilledButton(
                                  onPressed: () async {
                                    final ok = await ref
                                        .read(
                                          notificationPermissionsProvider
                                              .notifier,
                                        )
                                        .requestExactAlarms();
                                    if (!ok) {
                                      await notifService
                                          .openExactAlarmSettings();
                                    }
                                    await _reconcileAfterSettingChange(ref);
                                  },
                                  child: const Text('Enable'),
                                )
                              : (isAndroid
                                  ? TextButton(
                                      onPressed:
                                          notifService.openExactAlarmSettings,
                                      child: const Text('Settings'),
                                    )
                                  : null),
                        ),
                        if (isAndroid) ...[
                          const Divider(),
                          ListTile(
                            leading: Icon(
                              perms.fullScreenIntentAllowed
                                  ? Icons.fullscreen_rounded
                                  : Icons.warning_amber_rounded,
                              color: perms.fullScreenIntentAllowed
                                  ? colors.success
                                  : colors.warning,
                            ),
                            title: const Text('Full-Screen Alarm Display'),
                            subtitle: Text(
                              perms.fullScreenIntentAllowed
                                  ? 'Allowed • Can display AlarmScreen over lock screen.'
                                  : 'Restricted (Android 14+) • Enable so alarms pop up full-screen.',
                            ),
                            trailing: TextButton(
                              onPressed: () {
                                if (notifService
                                    is AndroidNotificationService) {
                                  notifService.openFullScreenIntentSettings();
                                }
                              },
                              child: Text(
                                perms.fullScreenIntentAllowed
                                    ? 'Settings'
                                    : 'Allow',
                              ),
                            ),
                          ),
                          const Divider(),
                          ListTile(
                            leading: const Icon(Icons.battery_saver_rounded),
                            title: const Text(
                              'Background & OEM Power (iQOO / Vivo)',
                            ),
                            subtitle: const Text(
                              'Enable Autostart / Associated startup and set Battery usage to Unrestricted so alarms fire even after swiping TaskMate from Recents.',
                            ),
                            trailing: Wrap(
                              spacing: 4,
                              children: [
                                TextButton(
                                  onPressed: () {
                                    if (notifService
                                        is AndroidNotificationService) {
                                      notifService
                                          .openBatteryOptimizationSettings();
                                    }
                                  },
                                  child: const Text('Battery'),
                                ),
                                TextButton(
                                  onPressed: () {
                                    if (notifService
                                        is AndroidNotificationService) {
                                      notifService.openAppDetailsSettings();
                                    }
                                  },
                                  child: const Text('App Info'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 18),

              // Theme Section
              Text('Appearance', style: theme.textTheme.titleMedium),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('App Theme', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<ThemeMode>(
                          segments: const [
                            ButtonSegment(
                              value: ThemeMode.dark,
                              icon: Icon(Icons.dark_mode_outlined),
                              label: Text('Dark'),
                            ),
                            ButtonSegment(
                              value: ThemeMode.light,
                              icon: Icon(Icons.light_mode_outlined),
                              label: Text('Light'),
                            ),
                            ButtonSegment(
                              value: ThemeMode.system,
                              icon: Icon(Icons.brightness_auto_outlined),
                              label: Text('System'),
                            ),
                          ],
                          selected: {settings.themeMode},
                          onSelectionChanged: (selection) {
                            ref
                                .read(settingsProvider.notifier)
                                .setThemeMode(selection.first);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // Notification & Alarm Settings
              Text(
                'Notifications & Alarm Behavior',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      value: settings.notificationsEnabled,
                      onChanged: (val) async {
                        await ref
                            .read(settingsProvider.notifier)
                            .setNotificationsEnabled(val);
                        await _reconcileAfterSettingChange(ref);
                      },
                      title: const Text('Enable Scheduled Reminders'),
                      subtitle: const Text(
                        'Automatically schedule notifications and alarms for active tasks',
                      ),
                    ),
                    const Divider(),
                    SwitchListTile(
                      value: settings.alarmSoundEnabled,
                      onChanged: (val) async {
                        await ref
                            .read(settingsProvider.notifier)
                            .setAlarmSoundEnabled(val);
                        await _reconcileAfterSettingChange(ref);
                      },
                      title: const Text('Audible Deadline Alarms'),
                      subtitle: const Text(
                        'Play continuous alarm tone near final deadlines',
                      ),
                    ),
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.music_note_outlined),
                      title: const Text('Alarm Sound Tone'),
                      subtitle: Text(settings.alarmTone.label),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _selectAlarmTone(
                        context,
                        ref,
                        settings.alarmTone,
                      ),
                    ),
                    const Divider(),
                    SwitchListTile(
                      value: settings.vibrationEnabled,
                      onChanged: (val) async {
                        await ref
                            .read(settingsProvider.notifier)
                            .setVibrationEnabled(val);
                        await _reconcileAfterSettingChange(ref);
                      },
                      title: const Text('Vibration'),
                      subtitle: const Text('Vibrate on alerts and alarms'),
                    ),
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.snooze_rounded),
                      title: const Text('Default Snooze Duration'),
                      subtitle: Text('${settings.defaultSnoozeMinutes} minutes'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _selectDefaultSnooze(
                        context,
                        ref,
                        settings.defaultSnoozeMinutes,
                      ),
                    ),
                    const Divider(),
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () =>
                              _triggerTestAlarm(context, ref, settings),
                          icon: const Icon(Icons.alarm_on_rounded),
                          label: const Text('Test Alarm Sound & Screen'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Priority Cadence & Custom Preferences
              Text(
                'Smart Priority Schedules & Defaults',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      value: settings.reminderSchedule.customRemindersEnabled,
                      onChanged: (val) async {
                        await ref
                            .read(settingsProvider.notifier)
                            .setCustomRemindersEnabled(val);
                        await _reconcileAfterSettingChange(ref);
                      },
                      title: const Text('Allow Custom Task Reminders'),
                      subtitle: const Text(
                        'Include per-task custom times and offsets alongside automatic cadence',
                      ),
                    ),
                    const Divider(),
                    for (final priority in TaskPriority.values) ...[
                      ListTile(
                        leading: PriorityBadge(
                          priority: priority,
                          compact: true,
                        ),
                        title: Text(
                          '${settings.reminderSchedule.offsetsFor(priority).length} reminder(s)',
                          style: theme.textTheme.bodyMedium,
                        ),
                        subtitle: Text(
                          settings.reminderSchedule
                              .offsetsFor(priority)
                              .map(formatLeadDuration)
                              .join(', '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const Icon(Icons.tune_rounded, size: 18),
                        onTap: () => _editPriorityCadence(
                          context,
                          ref,
                          priority,
                          settings.reminderSchedule.offsetsFor(priority),
                        ),
                      ),
                      if (priority != TaskPriority.urgent) const Divider(),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Task Defaults
              Text('Task Creation Defaults', style: theme.textTheme.titleMedium),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Default Priority',
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final priority in TaskPriority.values)
                            ChoiceChip(
                              label: Text(priority.label),
                              selected: settings.defaultPriority == priority,
                              onSelected: (_) {
                                ref
                                    .read(settingsProvider.notifier)
                                    .setDefaultPriority(priority);
                              },
                            ),
                        ],
                      ),
                      const Divider(height: 24),
                      Text(
                        'Default Reminder Mode',
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final mode in ReminderMode.values)
                            ChoiceChip(
                              label: Text(mode.label),
                              selected: settings.defaultReminderMode == mode,
                              onSelected: (_) {
                                ref
                                    .read(settingsProvider.notifier)
                                    .setDefaultReminderMode(mode);
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // Data & About
              Text('Application', style: theme.textTheme.titleMedium),
              const SizedBox(height: 10),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.info_outline_rounded),
                      title: const Text('About TaskMate'),
                      subtitle: const Text(AppConstants.appVersion),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _showAboutDialog(context),
                    ),
                    const Divider(),
                    ListTile(
                      leading: Icon(
                        Icons.delete_sweep_outlined,
                        color: colors.danger,
                      ),
                      title: Text(
                        'Clear All Saved Tasks',
                        style: TextStyle(color: colors.danger),
                      ),
                      subtitle: const Text(
                        'Removes all locally persisted tasks and cancels their alarms',
                      ),
                      onTap: tasks.isEmpty
                          ? null
                          : () async {
                              final confirmed = await showConfirmDialog(
                                context,
                                title: 'Clear All Tasks',
                                message:
                                    'Remove all ${tasks.length} locally saved tasks? This cannot be undone.',
                                confirmLabel: 'Clear All',
                              );
                              if (confirmed && context.mounted) {
                                await ref
                                    .read(tasksProvider.notifier)
                                    .clearAllTasks();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('All local tasks cleared.'),
                                    ),
                                  );
                                }
                              }
                            },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
