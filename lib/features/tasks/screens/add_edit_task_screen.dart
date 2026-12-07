import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../shared/widgets/responsive_container.dart';
import '../../notifications/models/reminder_rule.dart';
import '../../notifications/providers/notification_providers.dart';
import '../../profile/providers/settings_providers.dart';
import '../models/task_enums.dart';
import '../models/task_model.dart';
import '../providers/task_providers.dart';

/// Screen for creating a new task or editing an existing task.
class AddEditTaskScreen extends ConsumerStatefulWidget {
  const AddEditTaskScreen({
    super.key,
    this.existingTask,
    this.initialDate,
  });

  final TaskItem? existingTask;
  final DateTime? initialDate;

  @override
  ConsumerState<AddEditTaskScreen> createState() => _AddEditTaskScreenState();
}

class _AddEditTaskScreenState extends ConsumerState<AddEditTaskScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _customCategoryController;

  late String _selectedCategory;
  late bool _isCustomCategory;
  late TaskPriority _priority;
  late TaskStatus _status;
  late ReminderMode _reminderMode;
  late DateTime _selectedDate;
  late TimeOfDay _selectedTime;
  late List<int> _customReminderMinutes;
  late List<DateTime> _customReminderTimes;
  String? _deadlineError;
  bool _isSaving = false;

  bool get _isEditing => widget.existingTask != null;

  static const List<({int minutes, String label})> _presetOffsets = [
    (minutes: 15, label: '15 min'),
    (minutes: 30, label: '30 min'),
    (minutes: 60, label: '1 hr'),
    (minutes: 120, label: '2 hr'),
    (minutes: 360, label: '6 hr'),
    (minutes: 1440, label: '1 day'),
    (minutes: 2880, label: '2 days'),
  ];

  @override
  void initState() {
    super.initState();
    final existing = widget.existingTask;
    final settings = ref.read(settingsProvider);

    _titleController = TextEditingController(text: existing?.title ?? '');
    _descriptionController =
        TextEditingController(text: existing?.description ?? '');

    final existingCategory = existing?.category ?? 'Work';
    final inDefaults = AppConstants.defaultCategories.contains(existingCategory);
    _isCustomCategory = !inDefaults;
    _selectedCategory = inDefaults ? existingCategory : 'Custom';
    _customCategoryController = TextEditingController(
      text: inDefaults ? '' : existingCategory,
    );

    _priority = existing?.priority ?? settings.defaultPriority;
    _status = existing?.status ?? TaskStatus.pending;
    if (_status == TaskStatus.overdue) {
      _status = TaskStatus.pending;
    }
    _reminderMode = existing?.reminderMode ?? settings.defaultReminderMode;
    _customReminderMinutes =
        List<int>.from(existing?.customReminderMinutes ?? const [60]);
    _customReminderTimes =
        List<DateTime>.from(existing?.customReminderTimes ?? const []);

    final defaultDue = _computeDefaultDue(existing, widget.initialDate);
    _selectedDate = DateTime(defaultDue.year, defaultDue.month, defaultDue.day);
    _selectedTime = TimeOfDay(hour: defaultDue.hour, minute: defaultDue.minute);
  }

  DateTime _computeDefaultDue(TaskItem? existing, DateTime? initialDate) {
    if (existing != null) return existing.dueDateTime;
    final now = DateTime.now();
    if (initialDate != null) {
      final candidate = DateTime(
        initialDate.year,
        initialDate.month,
        initialDate.day,
        17,
        0,
      );
      if (candidate.isAfter(now)) return candidate;
    }
    final fallback = now.add(const Duration(hours: 3));
    return DateTime(
      fallback.year,
      fallback.month,
      fallback.day,
      fallback.hour,
      (fallback.minute ~/ 15) * 15,
    );
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _customCategoryController.dispose();
    super.dispose();
  }

  DateTime get _combinedDueDateTime => DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day,
        _selectedTime.hour,
        _selectedTime.minute,
      );

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final firstDate = DateTime(now.year - 1, 1, 1);
    final lastDate = DateTime(now.year + 10, 12, 31);
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isBefore(firstDate) ? now : _selectedDate,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        _deadlineError = null;
      });
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTime,
    );
    if (picked != null) {
      setState(() {
        _selectedTime = picked;
        _deadlineError = null;
      });
    }
  }

  Future<void> _addOrEditCustomOffsetDialog({int? existingMinutes}) async {
    final initialUnit = existingMinutes == null
        ? 'minutes'
        : (existingMinutes % 1440 == 0
              ? 'days'
              : (existingMinutes % 60 == 0 ? 'hours' : 'minutes'));
    final initialValue = existingMinutes == null
        ? ''
        : (initialUnit == 'days'
              ? '${existingMinutes ~/ 1440}'
              : (initialUnit == 'hours'
                    ? '${existingMinutes ~/ 60}'
                    : '$existingMinutes'));

    final controller = TextEditingController(text: initialValue);
    var unit = initialUnit;

    final minutes = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        String? error;
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(
              existingMinutes == null
                  ? 'Add Custom Offset'
                  : 'Edit Custom Offset',
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'minutes', label: Text('Min')),
                    ButtonSegment(value: 'hours', label: Text('Hours')),
                    ButtonSegment(value: 'days', label: Text('Days')),
                  ],
                  selected: {unit},
                  onSelectionChanged: (sel) {
                    setDialogState(() {
                      unit = sel.first;
                      error = null;
                    });
                  },
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: controller,
                  keyboardType: TextInputType.number,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Before deadline ($unit)',
                    hintText: unit == 'days'
                        ? 'e.g. 3'
                        : (unit == 'hours' ? 'e.g. 4' : 'e.g. 45'),
                    errorText: error,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final parsed = int.tryParse(controller.text.trim());
                  if (parsed == null || parsed <= 0) {
                    setDialogState(() {
                      error = 'Enter a positive number.';
                    });
                    return;
                  }
                  final totalMinutes = switch (unit) {
                    'days' => parsed * 1440,
                    'hours' => parsed * 60,
                    _ => parsed,
                  };
                  if (totalMinutes > 60 * 24 * 60) {
                    setDialogState(() {
                      error = 'Maximum lead time is 60 days.';
                    });
                    return;
                  }
                  Navigator.of(dialogContext).pop(totalMinutes);
                },
                child: Text(existingMinutes == null ? 'Add' : 'Update'),
              ),
            ],
          ),
        );
      },
    );
    controller.dispose();

    if (minutes == null) return;
    setState(() {
      final updated = List<int>.from(_customReminderMinutes);
      if (existingMinutes != null) {
        updated.remove(existingMinutes);
      }
      if (!updated.contains(minutes)) {
        updated.add(minutes);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('That reminder offset already exists (deduplicated).'),
          ),
        );
      }
      updated.sort();
      _customReminderMinutes = updated;
    });
  }

  Future<void> _addOrEditExactReminder({DateTime? existingExact}) async {
    final now = DateTime.now();
    final initialBase = existingExact ??
        (_combinedDueDateTime.isAfter(now.add(const Duration(hours: 2)))
            ? _combinedDueDateTime.subtract(const Duration(hours: 1))
            : now.add(const Duration(minutes: 30)));

    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initialBase.isBefore(now) ? now : initialBase,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 10, 12, 31),
    );
    if (pickedDate == null || !mounted) return;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initialBase.hour, minute: initialBase.minute),
    );
    if (pickedTime == null || !mounted) return;

    final exact = DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );

    if (!exact.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Exact reminder time must be in the future.'),
        ),
      );
      return;
    }

    if (exact.isAfter(_combinedDueDateTime)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Exact reminder time cannot be after the deadline.'),
        ),
      );
      return;
    }

    setState(() {
      final updated = List<DateTime>.from(_customReminderTimes);
      if (existingExact != null) {
        updated.removeWhere(
          (t) =>
              t.millisecondsSinceEpoch ~/ 60000 ==
              existingExact.millisecondsSinceEpoch ~/ 60000,
        );
      }
      final key = exact.millisecondsSinceEpoch ~/ 60000;
      final already = updated.any(
        (t) => t.millisecondsSinceEpoch ~/ 60000 == key,
      );
      if (!already) {
        updated.add(exact);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Duplicate exact reminder timestamp skipped.'),
          ),
        );
      }
      updated.sort();
      _customReminderTimes = updated;
    });
  }

  Future<void> _saveTask() async {
    final isFormValid = _formKey.currentState?.validate() ?? false;
    final due = _combinedDueDateTime;
    final now = DateTime.now();

    if (_status != TaskStatus.completed && !due.isAfter(now)) {
      setState(() {
        _deadlineError =
            'Deadline must be in the future. Pick a later date or time.';
      });
      return;
    }

    if (!isFormValid) return;

    setState(() {
      _isSaving = true;
      _deadlineError = null;
    });

    try {
      final resolvedCategory = _isCustomCategory
          ? (_customCategoryController.text.trim().isEmpty
              ? 'Personal'
              : _customCategoryController.text.trim())
          : _selectedCategory;

      final notifier = ref.read(tasksProvider.notifier);

      if (_isEditing) {
        final existing = widget.existingTask!;
        final updated = existing.copyWith(
          title: _titleController.text.trim(),
          description: _descriptionController.text.trim(),
          category: resolvedCategory,
          priority: _priority,
          dueDateTime: due,
          status: _status,
          reminderMode: _reminderMode,
          customReminderMinutes: _customReminderMinutes,
          customReminderTimes: _customReminderTimes,
          completedAt: _status == TaskStatus.completed
              ? (existing.completedAt ?? now)
              : null,
          clearCompletedAt: _status != TaskStatus.completed,
        );
        await notifier.updateTask(updated);
      } else {
        await notifier.addTask(
          title: _titleController.text.trim(),
          description: _descriptionController.text.trim(),
          category: resolvedCategory,
          priority: _priority,
          dueDateTime: due,
          reminderMode: _reminderMode,
          customReminderMinutes: _customReminderMinutes,
          customReminderTimes: _customReminderTimes,
          status: _status,
        );
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isEditing ? 'Task updated successfully.' : 'Task created.',
            ),
          ),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save task: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final theme = Theme.of(context);
    final engine = ref.watch(reminderEngineProvider);
    final settings = ref.watch(settingsProvider);
    final previewDue = _combinedDueDateTime;
    final previewTask = TaskItem(
      id: 'preview',
      title: _titleController.text,
      category: _selectedCategory,
      priority: _priority,
      dueDateTime: previewDue,
      status: _status,
      reminderMode: _reminderMode,
      customReminderMinutes: _customReminderMinutes,
      customReminderTimes: _customReminderTimes,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    final previewOccurrences = engine.planOccurrencesForTask(
      previewTask,
      now: DateTime.now(),
      config: settings.effectiveSchedule,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit Task' : 'New Task'),
      ),
      body: SingleChildScrollView(
        child: ResponsiveContainer(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _titleController,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Task Title *',
                    hintText: 'e.g. Apply Leave',
                    prefixIcon: Icon(Icons.task_alt_rounded),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter a task title.';
                    }
                    if (value.trim().length < 2) {
                      return 'Title must be at least 2 characters.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _descriptionController,
                  maxLines: 3,
                  minLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Description (Optional)',
                    hintText: 'Add notes, links, or checklist details...',
                    alignLabelWithHint: true,
                    prefixIcon: Icon(Icons.notes_rounded),
                  ),
                ),
                const SizedBox(height: 20),
                Text('Category', style: theme.textTheme.titleSmall),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final category in AppConstants.defaultCategories)
                      ChoiceChip(
                        label: Text(category),
                        selected:
                            !_isCustomCategory && _selectedCategory == category,
                        onSelected: (_) {
                          setState(() {
                            _isCustomCategory = false;
                            _selectedCategory = category;
                          });
                        },
                      ),
                    ChoiceChip(
                      label: const Text('Custom'),
                      selected: _isCustomCategory,
                      onSelected: (_) {
                        setState(() {
                          _isCustomCategory = true;
                          _selectedCategory = 'Custom';
                        });
                      },
                    ),
                  ],
                ),
                if (_isCustomCategory) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _customCategoryController,
                    decoration: const InputDecoration(
                      labelText: 'Custom Category Name',
                      hintText: 'e.g. Travel',
                      prefixIcon: Icon(Icons.label_outline_rounded),
                    ),
                    validator: (value) {
                      if (_isCustomCategory &&
                          (value == null || value.trim().isEmpty)) {
                        return 'Enter a category name or pick a preset.';
                      }
                      return null;
                    },
                  ),
                ],
                const SizedBox(height: 22),
                Text('Priority Level', style: theme.textTheme.titleSmall),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (var i = 0; i < TaskPriority.values.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: _PriorityOptionCard(
                          priority: TaskPriority.values[i],
                          selected: _priority == TaskPriority.values[i],
                          onTap: () {
                            setState(() => _priority = TaskPriority.values[i]);
                          },
                        ),
                      ),
                    ],
                  ],
                ),
                if (_isEditing) ...[
                  const SizedBox(height: 22),
                  Text('Status', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final status in const [
                        TaskStatus.pending,
                        TaskStatus.inProgress,
                        TaskStatus.completed,
                      ])
                        ChoiceChip(
                          label: Text(status.label),
                          selected: _status == status,
                          onSelected: (_) {
                            setState(() {
                              _status = status;
                              if (status == TaskStatus.completed) {
                                _deadlineError = null;
                              }
                            });
                          },
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 22),
                Text('Final Deadline', style: theme.textTheme.titleSmall),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _PickerTile(
                        icon: Icons.calendar_today_rounded,
                        label: 'Deadline Date',
                        value: DateTimeUtils.formatDate(_selectedDate),
                        onTap: _pickDate,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _PickerTile(
                        icon: Icons.access_time_rounded,
                        label: 'Deadline Time',
                        value: DateTimeUtils.formatTime(previewDue),
                        onTap: _pickTime,
                      ),
                    ),
                  ],
                ),
                if (_deadlineError != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.danger.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: colors.danger.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          color: colors.danger,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _deadlineError!,
                            style: TextStyle(
                              color: colors.danger,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                Text('Reminder Mode', style: theme.textTheme.titleSmall),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final mode in ReminderMode.values)
                      ChoiceChip(
                        label: Text(mode.label),
                        selected: _reminderMode == mode,
                        onSelected: (_) {
                          setState(() => _reminderMode = mode);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _reminderMode.description,
                  style: theme.textTheme.bodySmall,
                ),
                if (_reminderMode == ReminderMode.custom ||
                    _reminderMode == ReminderMode.both) ...[
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Custom Reminders',
                        style: theme.textTheme.titleSmall,
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton.icon(
                            onPressed: () => _addOrEditCustomOffsetDialog(),
                            icon: const Icon(Icons.timer_outlined, size: 17),
                            label: const Text('Offset'),
                          ),
                          TextButton.icon(
                            onPressed: () => _addOrEditExactReminder(),
                            icon: const Icon(Icons.event_outlined, size: 17),
                            label: const Text('Exact Time'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final preset in _presetOffsets)
                        FilterChip(
                          label: Text(preset.label),
                          selected:
                              _customReminderMinutes.contains(preset.minutes),
                          onSelected: (selected) {
                            setState(() {
                              if (selected) {
                                _customReminderMinutes = [
                                  ..._customReminderMinutes,
                                  preset.minutes,
                                ]..sort();
                              } else {
                                _customReminderMinutes = _customReminderMinutes
                                    .where((m) => m != preset.minutes)
                                    .toList();
                              }
                            });
                          },
                        ),
                      for (final extra in _customReminderMinutes.where(
                        (m) => !_presetOffsets.any((p) => p.minutes == m),
                      ))
                        InputChip(
                          label: Text(
                            formatLeadDuration(Duration(minutes: extra)),
                          ),
                          selected: true,
                          onPressed: () => _addOrEditCustomOffsetDialog(
                            existingMinutes: extra,
                          ),
                          onDeleted: () {
                            setState(() {
                              _customReminderMinutes = _customReminderMinutes
                                  .where((m) => m != extra)
                                  .toList();
                            });
                          },
                        ),
                    ],
                  ),
                  if (_customReminderTimes.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Exact Scheduled Times (tap to edit)',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final exact in _customReminderTimes)
                          InputChip(
                            avatar: const Icon(
                              Icons.schedule_rounded,
                              size: 16,
                            ),
                            label: Text(DateTimeUtils.formatDateTime(exact)),
                            selected: true,
                            onPressed: () => _addOrEditExactReminder(
                              existingExact: exact,
                            ),
                            onDeleted: () {
                              setState(() {
                                _customReminderTimes = _customReminderTimes
                                    .where((t) => t != exact)
                                    .toList();
                              });
                            },
                          ),
                      ],
                    ),
                  ],
                ],
                const SizedBox(height: 18),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: colors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.notifications_active_outlined,
                            size: 18,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Calculated Reminder Preview (${previewOccurrences.length})',
                            style: theme.textTheme.titleSmall,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (previewOccurrences.isEmpty)
                        Text(
                          _reminderMode == ReminderMode.none
                              ? 'Reminders disabled for this task.'
                              : 'No future reminders fit before the selected deadline.',
                          style: theme.textTheme.bodySmall,
                        )
                      else
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final item in previewOccurrences.take(5))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  '• ${DateTimeUtils.formatDateTime(item.timestamp)} — ${item.reason} [${item.alertLevel.label}]',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                            if (previewOccurrences.length > 5)
                              Text(
                                '+ ${previewOccurrences.length - 5} more scheduled reminder(s)',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border(top: BorderSide(color: colors.border)),
          ),
          child: ResponsiveContainer(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _isSaving ? null : _saveTask,
                icon: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.save_rounded),
                label: Text(_isEditing ? 'Save Changes' : 'Save Task'),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PriorityOptionCard extends StatelessWidget {
  const _PriorityOptionCard({
    required this.priority,
    required this.selected,
    required this.onTap,
  });

  final TaskPriority priority;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final color = priority.color;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.16) : colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? color : colors.border,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Column(
          children: [
            Icon(
              priority.icon,
              size: 18,
              color: selected ? color : colors.textSecondary,
            ),
            const SizedBox(height: 5),
            Text(
              priority.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? color : colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PickerTile extends StatelessWidget {
  const _PickerTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.border),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: theme.textTheme.bodySmall),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
