import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/section_header.dart';
import '../../../shared/providers/navigation_provider.dart';
import '../../../shared/widgets/responsive_container.dart';
import '../../profile/providers/settings_providers.dart';
import '../../tasks/models/task_enums.dart';
import '../../tasks/models/task_model.dart';
import '../../tasks/providers/task_providers.dart';
import '../../tasks/screens/add_edit_task_screen.dart';
import '../../tasks/screens/task_details_screen.dart';
import '../../tasks/widgets/task_card.dart';
import '../widgets/dashboard_stat_card.dart';

/// Home Dashboard displaying greeting, stats, today's tasks, and upcoming deadlines.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  void _openTasksWithFilter(
    WidgetRef ref, {
    TaskFilterTab filter = TaskFilterTab.all,
    TaskPriority? priority,
  }) {
    ref.read(taskFilterProvider.notifier).setFilter(filter);
    ref.read(taskPriorityFilterProvider.notifier).setPriority(priority);
    ref.read(selectedTabProvider.notifier).setTab(1);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final tasksAsync = ref.watch(tasksProvider);
    final now = ref.watch(currentTimeProvider);
    final colors = context.appColors;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.check_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            const Text('TaskMate'),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const AddEditTaskScreen(),
                  ),
                );
              },
              style: FilledButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Quick Add'),
            ),
          ),
        ],
      ),
      body: tasksAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Failed to load tasks: $err')),
        data: (tasks) {
          final totalCount = tasks.length;
          final completedCount = tasks.where((t) => t.isCompleted).length;
          final overdueTasks = tasks
              .where((t) => t.effectiveStatus(now) == TaskStatus.overdue)
              .toList()
            ..sort((a, b) => a.dueDateTime.compareTo(b.dueDateTime));
          final pendingCount = tasks
              .where((t) =>
                  t.effectiveStatus(now) == TaskStatus.pending ||
                  t.effectiveStatus(now) == TaskStatus.inProgress)
              .length;
          final urgentCount = tasks
              .where((t) => !t.isCompleted && t.priority == TaskPriority.urgent)
              .length;

          final todaysTasks = tasks
              .where((t) => DateTimeUtils.isSameDay(t.dueDateTime, now))
              .toList()
            ..sort((a, b) {
              if (a.isCompleted != b.isCompleted) {
                return a.isCompleted ? 1 : -1;
              }
              return a.dueDateTime.compareTo(b.dueDateTime);
            });

          final upcomingTasks = tasks
              .where((t) => !t.isCompleted && !t.dueDateTime.isBefore(now))
              .toList()
            ..sort((a, b) => a.dueDateTime.compareTo(b.dueDateTime));

          return SingleChildScrollView(
            child: ResponsiveContainer(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Greeting Banner
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          AppColors.primary.withValues(alpha: 0.22),
                          colors.surface,
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${DateTimeUtils.greetingForHour(now.hour)}, ${settings.displayName}',
                          style: theme.textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          DateTimeUtils.formatDashboardDate(now),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 5 Summary Stat Cards (Responsive Grid)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth >= 560;
                      final cards = [
                        DashboardStatCard(
                          label: 'Total Tasks',
                          count: totalCount,
                          icon: Icons.layers_outlined,
                          accentColor: AppColors.primary,
                          onTap: () => _openTasksWithFilter(
                            ref,
                            filter: TaskFilterTab.all,
                          ),
                        ),
                        DashboardStatCard(
                          label: 'Pending',
                          count: pendingCount,
                          icon: Icons.pending_actions_rounded,
                          accentColor: AppColors.info,
                          onTap: () => _openTasksWithFilter(
                            ref,
                            filter: TaskFilterTab.pending,
                          ),
                        ),
                        DashboardStatCard(
                          label: 'Completed',
                          count: completedCount,
                          icon: Icons.check_circle_outline_rounded,
                          accentColor: colors.success,
                          onTap: () => _openTasksWithFilter(
                            ref,
                            filter: TaskFilterTab.completed,
                          ),
                        ),
                        DashboardStatCard(
                          label: 'Overdue',
                          count: overdueTasks.length,
                          icon: Icons.error_outline_rounded,
                          accentColor: colors.danger,
                          onTap: () => _openTasksWithFilter(
                            ref,
                            filter: TaskFilterTab.overdue,
                          ),
                        ),
                        DashboardStatCard(
                          label: 'Urgent',
                          count: urgentCount,
                          icon: Icons.bolt_rounded,
                          accentColor: colors.warning,
                          onTap: () => _openTasksWithFilter(
                            ref,
                            filter: TaskFilterTab.upcoming,
                            priority: TaskPriority.urgent,
                          ),
                        ),
                      ];

                      if (isWide) {
                        return Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            for (final card in cards)
                              SizedBox(
                                width: (constraints.maxWidth - 20) / 3,
                                child: card,
                              ),
                          ],
                        );
                      }

                      return Column(
                        children: [
                          Row(
                            children: [
                              Expanded(child: cards[0]),
                              const SizedBox(width: 10),
                              Expanded(child: cards[1]),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(child: cards[2]),
                              const SizedBox(width: 10),
                              Expanded(child: cards[3]),
                              const SizedBox(width: 10),
                              Expanded(child: cards[4]),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 22),

                  if (tasks.isEmpty)
                    EmptyStateView(
                      icon: Icons.rocket_launch_outlined,
                      title: 'Welcome to TaskMate',
                      message:
                          'Add your first task with a priority and deadline to unlock live countdowns and smart reminder schedules.',
                      actionLabel: 'Add Your First Task',
                      onAction: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const AddEditTaskScreen(),
                          ),
                        );
                      },
                    )
                  else ...[
                    if (overdueTasks.isNotEmpty) ...[
                      SectionHeader(
                        title: 'Overdue (${overdueTasks.length})',
                        trailingLabel: 'View All',
                        onTrailingTap: () => _openTasksWithFilter(
                          ref,
                          filter: TaskFilterTab.overdue,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _TaskListSection(
                        tasks: overdueTasks.take(3).toList(),
                        ref: ref,
                      ),
                      const SizedBox(height: 20),
                    ],

                    SectionHeader(
                      title: "Today's Tasks (${todaysTasks.length})",
                      trailingLabel: 'See Today',
                      onTrailingTap: () => _openTasksWithFilter(
                        ref,
                        filter: TaskFilterTab.today,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (todaysTasks.isEmpty)
                      EmptyStateView(
                        icon: Icons.today_rounded,
                        title: 'Nothing due today',
                        message:
                            'You have no deadlines scheduled for today. Check upcoming deadlines or add a new task.',
                        actionLabel: 'Add Task',
                        onAction: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => AddEditTaskScreen(
                                initialDate: now,
                              ),
                            ),
                          );
                        },
                      )
                    else
                      _TaskListSection(
                        tasks: todaysTasks.take(4).toList(),
                        ref: ref,
                      ),
                    const SizedBox(height: 22),

                    SectionHeader(
                      title: 'Upcoming Deadlines (${upcomingTasks.length})',
                      trailingLabel: 'All Upcoming',
                      onTrailingTap: () => _openTasksWithFilter(
                        ref,
                        filter: TaskFilterTab.upcoming,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (upcomingTasks.isEmpty)
                      const EmptyStateView(
                        icon: Icons.event_available_rounded,
                        title: 'No upcoming deadlines',
                        message:
                            'All active future tasks are clear. Enjoy your progress!',
                      )
                    else
                      _TaskListSection(
                        tasks: upcomingTasks.take(5).toList(),
                        ref: ref,
                      ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TaskListSection extends StatelessWidget {
  const _TaskListSection({
    required this.tasks,
    required this.ref,
  });

  final List<TaskItem> tasks;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < tasks.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          TaskCard(
            task: tasks[i],
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => TaskDetailsScreen(taskId: tasks[i].id),
                ),
              );
            },
            onToggleComplete: () {
              ref.read(tasksProvider.notifier).toggleCompleted(tasks[i].id);
            },
            onEdit: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AddEditTaskScreen(existingTask: tasks[i]),
                ),
              );
            },
            onDelete: () async {
              final ok = await showConfirmDialog(
                context,
                title: 'Delete Task',
                message: 'Delete "${tasks[i].title}"?',
              );
              if (ok) {
                await ref.read(tasksProvider.notifier).deleteTask(tasks[i].id);
              }
            },
          ),
        ],
      ],
    );
  }
}
