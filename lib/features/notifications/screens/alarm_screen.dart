import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/utils/countdown_utils.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../shared/widgets/responsive_container.dart';
import '../../profile/providers/settings_providers.dart';
import '../../tasks/models/task_enums.dart';
import '../../tasks/providers/task_providers.dart';
import '../../tasks/widgets/priority_badge.dart';
import '../providers/notification_providers.dart';
import '../services/android_notification_service.dart';
import '../services/native_alarm_bridge.dart';

/// Full-screen alarm interface shown when a deadline alarm fires or is tested.
class AlarmScreen extends ConsumerStatefulWidget {
  const AlarmScreen({
    super.key,
    required this.alarm,
  });

  final NativeAlarmPayload alarm;

  @override
  ConsumerState<AlarmScreen> createState() => _AlarmScreenState();
}

class _AlarmScreenState extends ConsumerState<AlarmScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  late int _selectedSnoozeMinutes;
  bool _isBusy = false;

  bool get _isTestAlarm => widget.alarm.taskId == 'test_alarm_task';

  @override
  void initState() {
    super.initState();
    _selectedSnoozeMinutes = ref.read(settingsProvider).defaultSnoozeMinutes;
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _stopNativeAlarm() async {
    _pulseController.stop();
    final service = ref.read(notificationServiceProvider);
    if (service is AndroidNotificationService) {
      await service.stopActiveAlarm();
    } else {
      await ref.read(nativeAlarmBridgeProvider).stopActiveAlarm();
    }
    ref.read(activeAlarmProvider.notifier).clear();
  }

  Future<void> _handleDismiss() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    await _stopNativeAlarm();
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _handleSnooze(int minutes) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    await _stopNativeAlarm();

    final task = ref.read(taskByIdProvider(widget.alarm.taskId));
    final service = ref.read(notificationServiceProvider);
    if (task != null && service is AndroidNotificationService) {
      await service.scheduleSnooze(
        task: task,
        minutes: minutes,
        customReason: 'Snoozed for $minutes min',
      );
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isTestAlarm
                ? 'Test alarm snoozed ($minutes min simulated).'
                : 'Alarm snoozed for $minutes minutes.',
          ),
        ),
      );
      Navigator.of(context).pop();
    }
  }

  Future<void> _handleMarkCompleted() async {
    if (_isBusy || _isTestAlarm) return;
    setState(() => _isBusy = true);
    await _stopNativeAlarm();

    await ref
        .read(tasksProvider.notifier)
        .setTaskStatus(widget.alarm.taskId, TaskStatus.completed);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Task marked completed and pending reminders cleared.'),
        ),
      );
      Navigator.of(context).pop();
    }
  }

  Future<void> _pickCustomSnooze() async {
    final controller = TextEditingController(text: '$_selectedSnoozeMinutes');
    final customMinutes = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        String? error;
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Custom Snooze Duration'),
            content: TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Snooze minutes',
                hintText: '1 to 120',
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
                  final parsed = int.tryParse(controller.text.trim());
                  if (parsed == null || parsed < 1 || parsed > 120) {
                    setDialogState(
                      () => error = 'Enter a duration between 1 and 120 min.',
                    );
                    return;
                  }
                  Navigator.of(dialogContext).pop(parsed);
                },
                child: const Text('Snooze'),
              ),
            ],
          ),
        );
      },
    );
    controller.dispose();

    if (customMinutes != null) {
      setState(() => _selectedSnoozeMinutes = customMinutes);
      await _handleSnooze(customMinutes);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(currentTimeProvider);
    final task = ref.watch(taskByIdProvider(widget.alarm.taskId));
    final settings = ref.watch(settingsProvider);
    final colors = context.appColors;
    final theme = Theme.of(context);

    final title = task?.title ?? widget.alarm.taskTitle;
    final priority = task?.priority ?? widget.alarm.priority;
    final due = task?.dueDateTime ?? widget.alarm.dueDateTime;
    final countdown = CountdownUtils.compute(
      dueDateTime: due,
      now: now,
      isCompleted: task?.isCompleted ?? false,
    );

    final snoozeChoices = {
      ...settings.snoozeOptions,
      5,
      10,
      15,
      30,
      _selectedSnoozeMinutes,
    }.toList()
      ..sort();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) {
          await _handleDismiss();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: ResponsiveContainer(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    PriorityBadge(priority: priority),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: priority.color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _isTestAlarm ? 'TEST ALARM' : 'DEADLINE ALARM',
                        style: TextStyle(
                          color: priority.color,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                AnimatedBuilder(
                  animation: _pulseController,
                  builder: (context, child) {
                    final scale = 1.0 + (_pulseController.value * 0.09);
                    return Transform.scale(
                      scale: scale,
                      child: Container(
                        width: 104,
                        height: 104,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: priority.color.withValues(alpha: 0.16),
                          border: Border.all(
                            color: priority.color.withValues(alpha: 0.55),
                            width: 2.5,
                          ),
                        ),
                        child: Icon(
                          Icons.alarm_on_rounded,
                          size: 48,
                          color: priority.color,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 24),
                Text(
                  title,
                  style: theme.textTheme.headlineMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                Text(
                  widget.alarm.reason,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: priority.color,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: colors.border),
                  ),
                  child: Column(
                    children: [
                      Text(
                        countdown.formattedText,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: countdown.isOverdue
                              ? colors.danger
                              : AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Final Deadline: ${DateTimeUtils.formatDateTime(due)}',
                        style: theme.textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Text(
                  'Snooze Duration',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final mins in snoozeChoices)
                      ChoiceChip(
                        label: Text('$mins min'),
                        selected: _selectedSnoozeMinutes == mins,
                        onSelected: (_) {
                          setState(() => _selectedSnoozeMinutes = mins);
                        },
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('Custom'),
                      onPressed: _isBusy ? null : _pickCustomSnooze,
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isBusy ? null : _handleDismiss,
                        icon: const Icon(Icons.notifications_off_outlined),
                        label: const Text('Dismiss'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _isBusy
                            ? null
                            : () => _handleSnooze(_selectedSnoozeMinutes),
                        icon: const Icon(Icons.snooze_rounded),
                        label: Text('Snooze ${_selectedSnoozeMinutes}m'),
                      ),
                    ),
                  ],
                ),
                if (!_isTestAlarm) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.success,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _isBusy ? null : _handleMarkCompleted,
                      icon: const Icon(Icons.check_circle_outline_rounded),
                      label: const Text('Mark Completed'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
