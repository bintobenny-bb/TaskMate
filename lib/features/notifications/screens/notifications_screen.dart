import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../shared/widgets/responsive_container.dart';
import '../../tasks/providers/task_providers.dart';
import '../../tasks/screens/task_details_screen.dart';
import '../../tasks/widgets/priority_badge.dart';
import '../models/delivered_notification.dart';
import '../models/reminder_record.dart';
import '../models/reminder_rule.dart';
import '../providers/notification_providers.dart';
import '../services/android_notification_service.dart';
import '../services/native_alarm_bridge.dart';

enum _NotificationsViewTab { scheduled, delivered }

/// Displays scheduled reminder plans separately from genuine delivered history.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  _NotificationsViewTab _viewTab = _NotificationsViewTab.scheduled;
  ReminderRecordKind? _selectedKind;

  Future<void> _showDiagnosticsSheet(BuildContext context) async {
    final service = ref.read(notificationServiceProvider);
    final bridge = ref.read(nativeAlarmBridgeProvider);
    Future<List<AlarmDiagnosticEntry>> loadLogs() =>
        service is AndroidNotificationService
            ? service.getDiagnosticLogs()
            : bridge.getDiagnosticLogs();

    var logs = await loadLogs();
    if (!context.mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final colors = context.appColors;
          final theme = Theme.of(context);
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
              child: SizedBox(
                height: MediaQuery.of(context).size.height * 0.65,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Native Alarm Diagnostics (${logs.length})',
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Refresh diagnostics',
                          icon: const Icon(Icons.refresh_rounded),
                          onPressed: () async {
                            final fresh = await loadLogs();
                            setSheetState(() => logs = fresh);
                          },
                        ),
                        if (logs.isNotEmpty)
                          TextButton(
                            onPressed: () async {
                              if (service is AndroidNotificationService) {
                                await service.clearDiagnosticLogs();
                              } else {
                                await bridge.clearDiagnosticLogs();
                              }
                              setSheetState(() => logs = const []);
                            },
                            child: const Text('Clear'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Stage-by-stage trace of broadcast receipt, foreground service startup, notification posting, and audio playback.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: logs.isEmpty
                          ? const EmptyStateView(
                              icon: Icons.bug_report_outlined,
                              title: 'No native pipeline logs yet',
                              message:
                                  'Schedule an alarm or run Test Alarm on an Android device to inspect live stage diagnostics.',
                            )
                          : ListView.separated(
                              itemCount: logs.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, idx) {
                                final entry = logs[idx];
                                final color = entry.success
                                    ? colors.success
                                    : colors.danger;
                                return Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: colors.surfaceElevated,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: color.withValues(alpha: 0.4),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            entry.success
                                                ? Icons.check_circle_outline
                                                : Icons.error_outline,
                                            size: 16,
                                            color: color,
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              entry.stage,
                                              style: theme.textTheme.titleSmall
                                                  ?.copyWith(color: color),
                                            ),
                                          ),
                                          Text(
                                            DateTimeUtils.formatTime(
                                              entry.timestamp,
                                            ),
                                            style: theme.textTheme.bodySmall,
                                          ),
                                        ],
                                      ),
                                      if (entry.detail.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          entry.detail,
                                          style: theme.textTheme.bodySmall,
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allScheduled = ref.watch(reminderRecordsProvider);
    final deliveredHistory = ref.watch(deliveredHistoryProvider);
    final notificationService = ref.watch(notificationServiceProvider);
    final colors = context.appColors;
    final theme = Theme.of(context);

    final filteredScheduled = _selectedKind == null
        ? allScheduled
        : allScheduled.where((r) => r.kind == _selectedKind).toList();

    final unreadDeliveredCount =
        deliveredHistory.where((d) => !d.isRead).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          IconButton(
            tooltip: 'Alarm pipeline diagnostics',
            icon: const Icon(Icons.troubleshoot_rounded),
            onPressed: () => _showDiagnosticsSheet(context),
          ),
          if (_viewTab == _NotificationsViewTab.scheduled &&
              allScheduled.any((r) => r.isAcknowledged))
            TextButton(
              onPressed: () {
                ref.read(acknowledgedRemindersProvider.notifier).reset();
              },
              child: const Text('Reset Read'),
            ),
          if (_viewTab == _NotificationsViewTab.delivered &&
              unreadDeliveredCount > 0)
            TextButton(
              onPressed: () {
                ref.read(deliveredHistoryProvider.notifier).markAllRead();
              },
              child: const Text('Mark All Read'),
            ),
          if (_viewTab == _NotificationsViewTab.delivered &&
              deliveredHistory.isNotEmpty)
            IconButton(
              tooltip: 'Clear delivered history',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () async {
                final ok = await showConfirmDialog(
                  context,
                  title: 'Clear Delivered History',
                  message:
                      'Clear all ${deliveredHistory.length} delivered notification record(s)?',
                  confirmLabel: 'Clear',
                );
                if (ok) {
                  await ref.read(deliveredHistoryProvider.notifier).clearAll();
                }
              },
            ),
        ],
      ),
      body: ResponsiveContainer(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.notifications_active_outlined,
                    color: AppColors.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      notificationService.supportsBackgroundOsNotifications
                          ? 'Android notifications and deadline alarms are active. Delivered History only logs alerts that actually fired.'
                          : 'Running in non-Android preview mode. Calculated reminder plans are shown below; OS-level Android scheduling activates on Android.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<_NotificationsViewTab>(
                segments: [
                  ButtonSegment(
                    value: _NotificationsViewTab.scheduled,
                    icon: const Icon(Icons.schedule_rounded),
                    label: Text('Scheduled (${allScheduled.length})'),
                  ),
                  ButtonSegment(
                    value: _NotificationsViewTab.delivered,
                    icon: const Icon(Icons.history_rounded),
                    label: Text('Delivered (${deliveredHistory.length})'),
                  ),
                ],
                selected: {_viewTab},
                onSelectionChanged: (sel) {
                  setState(() => _viewTab = sel.first);
                },
              ),
            ),
            const SizedBox(height: 12),
            if (_viewTab == _NotificationsViewTab.scheduled) ...[
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    ChoiceChip(
                      label: Text('All (${allScheduled.length})'),
                      selected: _selectedKind == null,
                      onSelected: (_) => setState(() => _selectedKind = null),
                    ),
                    const SizedBox(width: 8),
                    for (final kind in ReminderRecordKind.values) ...[
                      ChoiceChip(
                        label: Text(
                          '${kind.label} (${allScheduled.where((r) => r.kind == kind).length})',
                        ),
                        selected: _selectedKind == kind,
                        onSelected: (_) => setState(() => _selectedKind = kind),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: filteredScheduled.isEmpty
                    ? const SingleChildScrollView(
                        child: EmptyStateView(
                          icon: Icons.notifications_none_rounded,
                          title: 'No reminder records',
                          message:
                              'Add tasks with Automatic or Custom reminders to see calculated reminder schedules and alerts here.',
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 24),
                        itemCount: filteredScheduled.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) => _ScheduledRecordCard(
                          record: filteredScheduled[index],
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => TaskDetailsScreen(
                                  taskId: filteredScheduled[index].taskId,
                                ),
                              ),
                            );
                          },
                          onAcknowledge: () {
                            ref
                                .read(acknowledgedRemindersProvider.notifier)
                                .acknowledge(filteredScheduled[index].id);
                          },
                        ),
                      ),
              ),
            ] else ...[
              Expanded(
                child: deliveredHistory.isEmpty
                    ? const SingleChildScrollView(
                        child: EmptyStateView(
                          icon: Icons.mark_email_read_outlined,
                          title: 'No delivered notifications yet',
                          message:
                              'Only notifications and alarms that have actually fired or been opened on this device appear here.',
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 24),
                        itemCount: deliveredHistory.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final item = deliveredHistory[index];
                          return _DeliveredHistoryCard(
                            record: item,
                            onTap: () {
                              if (!item.isRead) {
                                ref
                                    .read(deliveredHistoryProvider.notifier)
                                    .markRead(item.id);
                              }
                              if (item.taskId == 'test_alarm_task') {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Test Alarm verification — not linked to a saved task.',
                                    ),
                                  ),
                                );
                                return;
                              }
                              final existing =
                                  ref.read(taskByIdProvider(item.taskId));
                              if (existing == null) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Task "${item.taskTitle}" is no longer in your task list.',
                                    ),
                                  ),
                                );
                                return;
                              }
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      TaskDetailsScreen(taskId: item.taskId),
                                ),
                              );
                            },
                            onMarkRead: () {
                              ref
                                  .read(deliveredHistoryProvider.notifier)
                                  .markRead(item.id);
                            },
                          );
                        },
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ScheduledRecordCard extends StatelessWidget {
  const _ScheduledRecordCard({
    required this.record,
    required this.onTap,
    required this.onAcknowledge,
  });

  final ReminderRecord record;
  final VoidCallback onTap;
  final VoidCallback onAcknowledge;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final theme = Theme.of(context);

    final Color accent = switch (record.kind) {
      ReminderRecordKind.overdue => colors.danger,
      ReminderRecordKind.dueSoon => colors.warning,
      ReminderRecordKind.upcoming => AppColors.primary,
      ReminderRecordKind.completed => colors.success,
    };
    final IconData icon = switch (record.kind) {
      ReminderRecordKind.overdue => Icons.error_outline_rounded,
      ReminderRecordKind.dueSoon => Icons.notifications_active_rounded,
      ReminderRecordKind.upcoming => Icons.schedule_rounded,
      ReminderRecordKind.completed => Icons.check_circle_outline_rounded,
    };

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accent, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            record.taskTitle,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: record.isAcknowledged
                                  ? colors.textSecondary
                                  : colors.textPrimary,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            record.kind.label,
                            style: TextStyle(
                              color: accent,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(record.description, style: theme.textTheme.bodySmall),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          DateTimeUtils.formatDateTime(record.scheduledAt),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (!record.isAcknowledged)
                          TextButton(
                            onPressed: onAcknowledge,
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text('Mark read'),
                          )
                        else
                          Text(
                            'Read',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.success,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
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

class _DeliveredHistoryCard extends StatelessWidget {
  const _DeliveredHistoryCard({
    required this.record,
    required this.onTap,
    required this.onMarkRead,
  });

  final DeliveredNotificationRecord record;
  final VoidCallback onTap;
  final VoidCallback onMarkRead;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final theme = Theme.of(context);
    final accent = switch (record.deliveryOutcome) {
      AlarmDeliveryOutcome.audioAndNotification => colors.success,
      AlarmDeliveryOutcome.audioOnly => colors.warning,
      AlarmDeliveryOutcome.notificationOnly => AppColors.primary,
      AlarmDeliveryOutcome.blocked => colors.danger,
      AlarmDeliveryOutcome.acted => AppColors.info,
    };

    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: record.isRead ? colors.border : accent.withValues(alpha: 0.5),
          width: record.isRead ? 1 : 1.3,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  record.wasBlocked
                      ? Icons.error_outline_rounded
                      : (record.alertLevel == ReminderAlertLevel.alarm
                            ? Icons.alarm_on_rounded
                            : Icons.notifications_rounded),
                  color: accent,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            record.taskTitle,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: record.isRead
                                  ? colors.textSecondary
                                  : colors.textPrimary,
                            ),
                          ),
                        ),
                        PriorityBadge(priority: record.priority, compact: true),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            record.deliveryOutcome.label,
                            style: TextStyle(
                              color: accent,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        for (final stage in record.stages)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: colors.surfaceElevated,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              _humanStage(stage),
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${record.alertLevel.label} • ${record.reason}',
                      style: theme.textTheme.bodySmall,
                    ),
                    if (record.diagnosticNote.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        record.diagnosticNote,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: record.wasBlocked
                              ? colors.danger
                              : colors.warning,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Delivered: ${DateTimeUtils.formatDateTime(record.deliveredAt)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (!record.isRead)
                          TextButton(
                            onPressed: onMarkRead,
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text('Mark read'),
                          )
                        else
                          Text(
                            'Read',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.success,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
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

  static String _humanStage(String stage) => switch (stage) {
        'broadcast_received' => 'Broadcast',
        'alarm_service_started' => 'Service OK',
        'alarm_service_blocked' => 'Service Blocked',
        'notification_displayed' => 'Notif Shown',
        'notification_blocked' => 'Notif Blocked',
        'audio_playback_started' => 'Audio Playing',
        'audio_playback_failed' => 'Audio Failed',
        _ => stage,
      };
}
