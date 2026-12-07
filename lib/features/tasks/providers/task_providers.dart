import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/utils/date_time_utils.dart';
import '../../../core/utils/id_generator.dart';
import '../../notifications/providers/notification_providers.dart';
import '../../notifications/services/android_notification_service.dart';
import '../models/task_enums.dart';
import '../models/task_model.dart';
import '../services/local_task_storage_service.dart';
import '../services/task_storage_service.dart';

/// Must be overridden at app startup in ProviderScope.
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError(
    'sharedPreferencesProvider must be overridden in ProviderScope',
  );
});

final taskStorageServiceProvider = Provider<TaskStorageService>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return LocalTaskStorageService(prefs);
});

/// Emits the current local timestamp every second for live countdown displays.
final nowStreamProvider = StreamProvider<DateTime>((ref) {
  return Stream<DateTime>.multi((controller) {
    controller.add(DateTime.now());
    final timer = Timer.periodic(const Duration(seconds: 1), (_) {
      controller.add(DateTime.now());
    });
    controller.onCancel = timer.cancel;
  });
});

/// Convenience synchronous provider returning the latest ticked [DateTime].
final currentTimeProvider = Provider<DateTime>((ref) {
  return ref.watch(nowStreamProvider).asData?.value ?? DateTime.now();
});

class TasksNotifier extends AsyncNotifier<List<TaskItem>> {
  @override
  FutureOr<List<TaskItem>> build() async {
    final storage = ref.read(taskStorageServiceProvider);
    return storage.loadTasks();
  }

  Future<void> _persist(List<TaskItem> next) async {
    final storage = ref.read(taskStorageServiceProvider);
    await storage.saveTasks(next);
    state = AsyncData(next);
  }

  Future<TaskItem> addTask({
    required String title,
    String description = '',
    required String category,
    required TaskPriority priority,
    required DateTime dueDateTime,
    required ReminderMode reminderMode,
    List<int> customReminderMinutes = const [60],
    List<DateTime> customReminderTimes = const [],
    TaskStatus status = TaskStatus.pending,
  }) async {
    final current = state.asData?.value ?? await future;
    final now = DateTime.now();
    final task = TaskItem(
      id: IdGenerator.nextId('task'),
      title: title.trim(),
      description: description.trim(),
      category: category.trim().isEmpty ? 'Personal' : category.trim(),
      priority: priority,
      dueDateTime: dueDateTime,
      status: status,
      reminderMode: reminderMode,
      customReminderMinutes: customReminderMinutes,
      customReminderTimes: customReminderTimes,
      createdAt: now,
      updatedAt: now,
      completedAt: status == TaskStatus.completed ? now : null,
    );
    await _persist([task, ...current]);
    await ref.read(notificationServiceProvider).syncTaskReminders(task);
    return task;
  }

  Future<void> updateTask(TaskItem updated) async {
    final current = state.asData?.value ?? await future;
    final now = DateTime.now();
    final normalized = updated.copyWith(updatedAt: now);
    final next = [
      for (final task in current)
        if (task.id == normalized.id) normalized else task,
    ];
    await _persist(next);

    final notifService = ref.read(notificationServiceProvider);
    if (normalized.isCompleted) {
      await notifService.cancelTaskReminders(normalized.id);
      if (notifService is AndroidNotificationService) {
        final active = ref.read(activeAlarmProvider);
        if (active?.taskId == normalized.id) {
          await notifService.stopActiveAlarm();
          ref.read(activeAlarmProvider.notifier).clear();
        }
      }
    } else {
      await notifService.syncTaskReminders(normalized);
    }
  }

  Future<void> deleteTask(String id) async {
    final current = state.asData?.value ?? await future;
    final next = current.where((t) => t.id != id).toList();
    await _persist(next);

    final notifService = ref.read(notificationServiceProvider);
    await notifService.cancelTaskReminders(id);
    if (notifService is AndroidNotificationService) {
      final active = ref.read(activeAlarmProvider);
      if (active?.taskId == id) {
        await notifService.stopActiveAlarm();
        ref.read(activeAlarmProvider.notifier).clear();
      }
    }
  }

  Future<void> toggleCompleted(String id) async {
    final current = state.asData?.value ?? await future;
    final now = DateTime.now();
    TaskItem? target;
    final next = [
      for (final task in current)
        if (task.id == id)
          target = (task.isCompleted
              ? task.copyWith(
                  status: TaskStatus.pending,
                  updatedAt: now,
                  clearCompletedAt: true,
                )
              : task.copyWith(
                  status: TaskStatus.completed,
                  updatedAt: now,
                  completedAt: now,
                ))
        else
          task,
    ];
    await _persist(next);

    if (target != null) {
      final notifService = ref.read(notificationServiceProvider);
      if (target.isCompleted) {
        await notifService.cancelTaskReminders(target.id);
        if (notifService is AndroidNotificationService) {
          final active = ref.read(activeAlarmProvider);
          if (active?.taskId == target.id) {
            await notifService.stopActiveAlarm();
            ref.read(activeAlarmProvider.notifier).clear();
          }
        }
      } else {
        await notifService.syncTaskReminders(target);
      }
    }
  }

  Future<void> setTaskStatus(String id, TaskStatus status) async {
    final current = state.asData?.value ?? await future;
    final now = DateTime.now();
    TaskItem? target;
    final next = [
      for (final task in current)
        if (task.id == id)
          target = task.copyWith(
            status: status,
            updatedAt: now,
            completedAt: status == TaskStatus.completed ? now : null,
            clearCompletedAt: status != TaskStatus.completed,
          )
        else
          task,
    ];
    await _persist(next);

    if (target != null) {
      final notifService = ref.read(notificationServiceProvider);
      if (target.isCompleted) {
        await notifService.cancelTaskReminders(target.id);
        if (notifService is AndroidNotificationService) {
          final active = ref.read(activeAlarmProvider);
          if (active?.taskId == target.id) {
            await notifService.stopActiveAlarm();
            ref.read(activeAlarmProvider.notifier).clear();
          }
        }
      } else {
        await notifService.syncTaskReminders(target);
      }
    }
  }

  Future<void> clearAllTasks() async {
    final current = state.asData?.value ?? await future;
    final notifService = ref.read(notificationServiceProvider);
    for (final task in current) {
      await notifService.cancelTaskReminders(task.id);
    }
    if (notifService is AndroidNotificationService) {
      await notifService.stopActiveAlarm();
      ref.read(activeAlarmProvider.notifier).clear();
    }
    final storage = ref.read(taskStorageServiceProvider);
    await storage.clearTasks();
    state = const AsyncData([]);
  }

  /// Reconciles local schedules and native actions on startup, resume, or settings change.
  Future<void> reconcileReminders() async {
    final tasks = state.asData?.value ?? await future;
    final notifService = ref.read(notificationServiceProvider);
    if (notifService is! AndroidNotificationService) return;

    final pendingActions = await notifService.reconcileAllTasks(tasks);
    ref.read(deliveredHistoryProvider.notifier).refresh();

    for (final action in pendingActions) {
      if (action.action == 'complete' && action.taskId.isNotEmpty) {
        await setTaskStatus(action.taskId, TaskStatus.completed);
      }
    }

    final activeAlarm = await notifService.getActiveAlarm();
    if (activeAlarm != null) {
      ref.read(activeAlarmProvider.notifier).setAlarm(activeAlarm);
    }

    await ref.read(notificationPermissionsProvider.notifier).refresh();
  }
}

final tasksProvider = AsyncNotifierProvider<TasksNotifier, List<TaskItem>>(
  TasksNotifier.new,
);

class TaskSearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String value) => state = value;
  void clear() => state = '';
}

final taskSearchQueryProvider =
    NotifierProvider<TaskSearchQueryNotifier, String>(
  TaskSearchQueryNotifier.new,
);

class TaskFilterNotifier extends Notifier<TaskFilterTab> {
  @override
  TaskFilterTab build() => TaskFilterTab.all;

  void setFilter(TaskFilterTab filter) => state = filter;
}

final taskFilterProvider = NotifierProvider<TaskFilterNotifier, TaskFilterTab>(
  TaskFilterNotifier.new,
);

class TaskPriorityFilterNotifier extends Notifier<TaskPriority?> {
  @override
  TaskPriority? build() => null;

  void setPriority(TaskPriority? priority) => state = priority;
}

final taskPriorityFilterProvider =
    NotifierProvider<TaskPriorityFilterNotifier, TaskPriority?>(
  TaskPriorityFilterNotifier.new,
);

class TaskSortNotifier extends Notifier<TaskSortOption> {
  @override
  TaskSortOption build() => TaskSortOption.nearestDeadline;

  void setSort(TaskSortOption option) => state = option;
}

final taskSortProvider = NotifierProvider<TaskSortNotifier, TaskSortOption>(
  TaskSortNotifier.new,
);

/// Computes filtered and sorted tasks reactively.
final filteredSortedTasksProvider = Provider<List<TaskItem>>((ref) {
  final tasks = ref.watch(tasksProvider).asData?.value ?? const <TaskItem>[];
  final query = ref.watch(taskSearchQueryProvider).trim().toLowerCase();
  final filter = ref.watch(taskFilterProvider);
  final priorityFilter = ref.watch(taskPriorityFilterProvider);
  final sort = ref.watch(taskSortProvider);
  final now = ref.watch(currentTimeProvider);

  final filtered = tasks.where((task) {
    final effective = task.effectiveStatus(now);

    final matchesFilter = switch (filter) {
      TaskFilterTab.all => true,
      TaskFilterTab.today => DateTimeUtils.isSameDay(task.dueDateTime, now),
      TaskFilterTab.upcoming =>
        !task.isCompleted && !task.dueDateTime.isBefore(now),
      TaskFilterTab.pending => effective == TaskStatus.pending,
      TaskFilterTab.inProgress => effective == TaskStatus.inProgress,
      TaskFilterTab.completed => effective == TaskStatus.completed,
      TaskFilterTab.overdue => effective == TaskStatus.overdue,
    };
    if (!matchesFilter) return false;

    if (priorityFilter != null && task.priority != priorityFilter) {
      return false;
    }

    if (query.isEmpty) return true;
    return task.title.toLowerCase().contains(query) ||
        task.description.toLowerCase().contains(query) ||
        task.category.toLowerCase().contains(query);
  }).toList();

  filtered.sort((a, b) {
    switch (sort) {
      case TaskSortOption.nearestDeadline:
        if (a.isCompleted != b.isCompleted) {
          return a.isCompleted ? 1 : -1;
        }
        return a.dueDateTime.compareTo(b.dueDateTime);
      case TaskSortOption.highestPriority:
        final weightCmp = b.priority.sortWeight.compareTo(a.priority.sortWeight);
        if (weightCmp != 0) return weightCmp;
        return a.dueDateTime.compareTo(b.dueDateTime);
      case TaskSortOption.recentlyCreated:
        return b.createdAt.compareTo(a.createdAt);
    }
  });

  return filtered;
});

/// Helper provider to look up a single task by ID.
final taskByIdProvider = Provider.family<TaskItem?, String>((ref, id) {
  final tasks = ref.watch(tasksProvider).asData?.value ?? const <TaskItem>[];
  for (final task in tasks) {
    if (task.id == id) return task;
  }
  return null;
});
