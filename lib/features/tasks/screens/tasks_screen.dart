import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../shared/widgets/responsive_container.dart';
import '../models/task_enums.dart';
import '../providers/task_providers.dart';
import '../widgets/task_card.dart';
import 'add_edit_task_screen.dart';
import 'task_details_screen.dart';

/// Full task management screen with search, status filters, priority filter, and sorting.
class TasksScreen extends ConsumerStatefulWidget {
  const TasksScreen({super.key});

  @override
  ConsumerState<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends ConsumerState<TasksScreen> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(taskSearchQueryProvider),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tasksAsync = ref.watch(tasksProvider);
    final filteredTasks = ref.watch(filteredSortedTasksProvider);
    final activeFilter = ref.watch(taskFilterProvider);
    final priorityFilter = ref.watch(taskPriorityFilterProvider);
    final sortOption = ref.watch(taskSortProvider);
    final query = ref.watch(taskSearchQueryProvider);
    final colors = context.appColors;
    final theme = Theme.of(context);

    if (_searchController.text != query) {
      _searchController.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('All Tasks'),
        actions: [
          PopupMenuButton<TaskSortOption>(
            tooltip: 'Sort tasks',
            icon: const Icon(Icons.sort_rounded),
            onSelected: (option) {
              ref.read(taskSortProvider.notifier).setSort(option);
            },
            itemBuilder: (context) => [
              for (final option in TaskSortOption.values)
                PopupMenuItem(
                  value: option,
                  child: Row(
                    children: [
                      Icon(
                        sortOption == option
                            ? Icons.check_rounded
                            : Icons.circle_outlined,
                        size: 16,
                        color: sortOption == option
                            ? AppColors.primary
                            : colors.textSecondary,
                      ),
                      const SizedBox(width: 10),
                      Text(option.label),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'tasks_fab',
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const AddEditTaskScreen()),
          );
        },
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add Task'),
      ),
      body: tasksAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error loading tasks: $err')),
        data: (allTasks) {
          return ResponsiveContainer(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _searchController,
                  onChanged: (val) {
                    ref.read(taskSearchQueryProvider.notifier).setQuery(val);
                  },
                  decoration: InputDecoration(
                    hintText: 'Search by title, description, or category...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: query.isNotEmpty
                        ? IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              _searchController.clear();
                              ref
                                  .read(taskSearchQueryProvider.notifier)
                                  .clear();
                            },
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: TaskFilterTab.values.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final tab = TaskFilterTab.values[index];
                      final selected = activeFilter == tab;
                      return ChoiceChip(
                        label: Text(tab.label),
                        selected: selected,
                        onSelected: (_) {
                          ref.read(taskFilterProvider.notifier).setFilter(tab);
                        },
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 34,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            FilterChip(
                              label: const Text('Any Priority'),
                              selected: priorityFilter == null,
                              onSelected: (_) {
                                ref
                                    .read(taskPriorityFilterProvider.notifier)
                                    .setPriority(null);
                              },
                            ),
                            const SizedBox(width: 6),
                            for (final p in TaskPriority.values) ...[
                              FilterChip(
                                label: Text(p.label),
                                selected: priorityFilter == p,
                                onSelected: (selected) {
                                  ref
                                      .read(taskPriorityFilterProvider.notifier)
                                      .setPriority(selected ? p : null);
                                },
                              ),
                              const SizedBox(width: 6),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${filteredTasks.length} ${filteredTasks.length == 1 ? 'task' : 'tasks'}',
                      style: theme.textTheme.bodySmall,
                    ),
                    Text(
                      'Sorted by: ${sortOption.label}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: filteredTasks.isEmpty
                      ? SingleChildScrollView(
                          child: EmptyStateView(
                            icon: allTasks.isEmpty
                                ? Icons.checklist_rounded
                                : Icons.filter_list_off_rounded,
                            title: allTasks.isEmpty
                                ? 'No tasks yet'
                                : 'No matching tasks',
                            message: allTasks.isEmpty
                                ? 'Create your first task with a priority and deadline to start tracking live countdowns.'
                                : 'Try clearing your search or switching task filters.',
                            actionLabel:
                                allTasks.isEmpty ? 'Create First Task' : 'Reset Filters',
                            onAction: () {
                              if (allTasks.isEmpty) {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const AddEditTaskScreen(),
                                  ),
                                );
                              } else {
                                _searchController.clear();
                                ref
                                    .read(taskSearchQueryProvider.notifier)
                                    .clear();
                                ref
                                    .read(taskFilterProvider.notifier)
                                    .setFilter(TaskFilterTab.all);
                                ref
                                    .read(taskPriorityFilterProvider.notifier)
                                    .setPriority(null);
                              }
                            },
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.only(bottom: 92),
                          itemCount: filteredTasks.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final task = filteredTasks[index];
                            return TaskCard(
                              task: task,
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        TaskDetailsScreen(taskId: task.id),
                                  ),
                                );
                              },
                              onToggleComplete: () {
                                ref
                                    .read(tasksProvider.notifier)
                                    .toggleCompleted(task.id);
                              },
                              onEdit: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        AddEditTaskScreen(existingTask: task),
                                  ),
                                );
                              },
                              onDelete: () async {
                                final ok = await showConfirmDialog(
                                  context,
                                  title: 'Delete Task',
                                  message:
                                      'Delete "${task.title}"? This action cannot be undone.',
                                );
                                if (ok) {
                                  await ref
                                      .read(tasksProvider.notifier)
                                      .deleteTask(task.id);
                                }
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
