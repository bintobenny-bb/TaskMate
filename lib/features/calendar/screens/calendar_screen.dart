import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/date_time_utils.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/section_header.dart';
import '../../../shared/widgets/responsive_container.dart';
import '../../tasks/providers/task_providers.dart';
import '../../tasks/screens/add_edit_task_screen.dart';
import '../../tasks/screens/task_details_screen.dart';
import '../../tasks/widgets/task_card.dart';
import '../widgets/monthly_calendar_grid.dart';

/// Monthly calendar view for inspecting tasks by date and upcoming deadlines.
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  late DateTime _focusedMonth;
  late DateTime _selectedDate;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _focusedMonth = DateTime(now.year, now.month);
    _selectedDate = DateTime(now.year, now.month, now.day);
  }

  void _shiftMonth(int delta) {
    setState(() {
      _focusedMonth = DateTime(
        _focusedMonth.year,
        _focusedMonth.month + delta,
      );
    });
  }

  void _jumpToday() {
    final now = DateTime.now();
    setState(() {
      _focusedMonth = DateTime(now.year, now.month);
      _selectedDate = DateTime(now.year, now.month, now.day);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tasksAsync = ref.watch(tasksProvider);
    final now = ref.watch(currentTimeProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Calendar'),
        actions: [
          IconButton(
            tooltip: 'Add task on selected date',
            icon: const Icon(Icons.add_circle_outline_rounded),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      AddEditTaskScreen(initialDate: _selectedDate),
                ),
              );
            },
          ),
        ],
      ),
      body: tasksAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error loading calendar: $err')),
        data: (tasks) {
          final selectedDayTasks = tasks
              .where((t) => DateTimeUtils.isSameDay(t.dueDateTime, _selectedDate))
              .toList()
            ..sort((a, b) => a.dueDateTime.compareTo(b.dueDateTime));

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
                  MonthlyCalendarGrid(
                    focusedMonth: _focusedMonth,
                    selectedDate: _selectedDate,
                    tasks: tasks,
                    onSelectDate: (date) {
                      setState(() => _selectedDate = date);
                    },
                    onPreviousMonth: () => _shiftMonth(-1),
                    onNextMonth: () => _shiftMonth(1),
                    onJumpToday: _jumpToday,
                  ),
                  const SizedBox(height: 20),
                  SectionHeader(
                    title:
                        '${DateTimeUtils.formatRelativeDateLabel(_selectedDate, now)} (${selectedDayTasks.length})',
                    trailingLabel: '+ Add for Date',
                    onTrailingTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => AddEditTaskScreen(
                            initialDate: _selectedDate,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  if (selectedDayTasks.isEmpty)
                    EmptyStateView(
                      icon: Icons.event_note_rounded,
                      title: 'No tasks on ${DateTimeUtils.formatShortDate(_selectedDate)}',
                      message:
                          'Select another highlighted date or add a task with this deadline.',
                      actionLabel: 'Add Task for Date',
                      onAction: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => AddEditTaskScreen(
                              initialDate: _selectedDate,
                            ),
                          ),
                        );
                      },
                    )
                  else
                    Column(
                      children: [
                        for (var i = 0; i < selectedDayTasks.length; i++) ...[
                          if (i > 0) const SizedBox(height: 10),
                          TaskCard(
                            task: selectedDayTasks[i],
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => TaskDetailsScreen(
                                    taskId: selectedDayTasks[i].id,
                                  ),
                                ),
                              );
                            },
                            onToggleComplete: () {
                              ref
                                  .read(tasksProvider.notifier)
                                  .toggleCompleted(selectedDayTasks[i].id);
                            },
                            onEdit: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => AddEditTaskScreen(
                                    existingTask: selectedDayTasks[i],
                                  ),
                                ),
                              );
                            },
                            onDelete: () async {
                              final ok = await showConfirmDialog(
                                context,
                                title: 'Delete Task',
                                message:
                                    'Delete "${selectedDayTasks[i].title}"?',
                              );
                              if (ok) {
                                await ref
                                    .read(tasksProvider.notifier)
                                    .deleteTask(selectedDayTasks[i].id);
                              }
                            },
                          ),
                        ],
                      ],
                    ),
                  const SizedBox(height: 22),
                  SectionHeader(
                    title: 'Upcoming Deadlines (${upcomingTasks.length})',
                  ),
                  const SizedBox(height: 10),
                  if (upcomingTasks.isEmpty)
                    const EmptyStateView(
                      icon: Icons.done_all_rounded,
                      title: 'No upcoming deadlines',
                      message: 'Your upcoming schedule is clear.',
                    )
                  else
                    Column(
                      children: [
                        for (var i = 0;
                            i < upcomingTasks.take(4).length;
                            i++) ...[
                          if (i > 0) const SizedBox(height: 10),
                          TaskCard(
                            task: upcomingTasks[i],
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => TaskDetailsScreen(
                                    taskId: upcomingTasks[i].id,
                                  ),
                                ),
                              );
                            },
                            onToggleComplete: () {
                              ref
                                  .read(tasksProvider.notifier)
                                  .toggleCompleted(upcomingTasks[i].id);
                            },
                          ),
                        ],
                      ],
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
