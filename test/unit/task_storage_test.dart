import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:taskmate/features/tasks/models/task_enums.dart';
import 'package:taskmate/features/tasks/models/task_model.dart';
import 'package:taskmate/features/tasks/services/local_task_storage_service.dart';

void main() {
  group('LocalTaskStorageService', () {
    test('persists and reloads tasks cleanly via SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = LocalTaskStorageService(prefs);

      final now = DateTime(2026, 12, 3, 12, 0);
      final task = TaskItem(
        id: 'task_abc',
        title: 'Submit quarterly report',
        description: 'Include Q4 metrics',
        category: 'Work',
        priority: TaskPriority.urgent,
        dueDateTime: now.add(const Duration(days: 2)),
        status: TaskStatus.inProgress,
        reminderMode: ReminderMode.both,
        customReminderMinutes: const [45, 90],
        createdAt: now,
        updatedAt: now,
      );

      await storage.saveTasks([task]);
      final loaded = await storage.loadTasks();

      expect(loaded.length, 1);
      expect(loaded.first.id, 'task_abc');
      expect(loaded.first.title, 'Submit quarterly report');
      expect(loaded.first.priority, TaskPriority.urgent);
      expect(loaded.first.status, TaskStatus.inProgress);
      expect(loaded.first.reminderMode, ReminderMode.both);
      expect(loaded.first.customReminderMinutes, [45, 90]);
    });
  });
}
