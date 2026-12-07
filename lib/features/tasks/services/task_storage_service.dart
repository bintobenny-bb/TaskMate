import '../models/task_model.dart';

/// Persistence contract for tasks, allowing local storage in Phase 1
/// and seamless extension to Cloud Firestore in later phases.
abstract class TaskStorageService {
  Future<List<TaskItem>> loadTasks();
  Future<void> saveTasks(List<TaskItem> tasks);
  Future<void> clearTasks();
}
