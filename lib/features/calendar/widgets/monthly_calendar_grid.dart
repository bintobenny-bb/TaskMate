import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../tasks/models/task_model.dart';

/// Monthly calendar grid highlighting dates with scheduled tasks and priority dots.
class MonthlyCalendarGrid extends StatelessWidget {
  const MonthlyCalendarGrid({
    super.key,
    required this.focusedMonth,
    required this.selectedDate,
    required this.tasks,
    required this.onSelectDate,
    required this.onPreviousMonth,
    required this.onNextMonth,
    required this.onJumpToday,
  });

  final DateTime focusedMonth;
  final DateTime selectedDate;
  final List<TaskItem> tasks;
  final ValueChanged<DateTime> onSelectDate;
  final VoidCallback onPreviousMonth;
  final VoidCallback onNextMonth;
  final VoidCallback onJumpToday;

  static const List<String> _weekdays = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final theme = Theme.of(context);
    final now = DateTime.now();

    final firstOfMonth = DateTime(focusedMonth.year, focusedMonth.month, 1);
    final daysInMonth =
        DateTime(focusedMonth.year, focusedMonth.month + 1, 0).day;
    final leadingEmpty = firstOfMonth.weekday - 1; // Monday = 1 -> 0 empty

    final tasksByDay = <int, List<TaskItem>>{};
    for (final task in tasks) {
      if (task.dueDateTime.year == focusedMonth.year &&
          task.dueDateTime.month == focusedMonth.month) {
        tasksByDay.putIfAbsent(task.dueDateTime.day, () => []).add(task);
      }
    }

    final totalCells = ((leadingEmpty + daysInMonth + 6) ~/ 7) * 7;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous month',
                  onPressed: onPreviousMonth,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      DateTimeUtils.formatMonthYear(focusedMonth),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: onJumpToday,
                  child: const Text('Today'),
                ),
                IconButton(
                  tooltip: 'Next month',
                  onPressed: onNextMonth,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final label in _weekdays)
                  Expanded(
                    child: Center(
                      child: Text(
                        label,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: totalCells,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                childAspectRatio: 0.95,
              ),
              itemBuilder: (context, index) {
                final dayNumber = index - leadingEmpty + 1;
                if (dayNumber < 1 || dayNumber > daysInMonth) {
                  return const SizedBox.shrink();
                }

                final date = DateTime(
                  focusedMonth.year,
                  focusedMonth.month,
                  dayNumber,
                );
                final isSelected = DateTimeUtils.isSameDay(date, selectedDate);
                final isToday = DateTimeUtils.isSameDay(date, now);
                final dayTasks = tasksByDay[dayNumber] ?? const <TaskItem>[];

                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onSelectDate(date),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppColors.primary
                          : isToday
                              ? AppColors.primary.withValues(alpha: 0.14)
                              : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSelected
                            ? AppColors.primary
                            : isToday
                                ? AppColors.primary.withValues(alpha: 0.5)
                                : dayTasks.isNotEmpty
                                    ? colors.border
                                    : Colors.transparent,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '$dayNumber',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: isSelected || isToday
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: isSelected
                                ? Colors.white
                                : colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (dayTasks.isNotEmpty)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (final task in dayTasks.take(3))
                                Container(
                                  width: 5.5,
                                  height: 5.5,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: isSelected
                                        ? Colors.white
                                        : task.isCompleted
                                            ? colors.success
                                            : task.priority.color,
                                  ),
                                ),
                            ],
                          )
                        else
                          const SizedBox(height: 5.5),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
