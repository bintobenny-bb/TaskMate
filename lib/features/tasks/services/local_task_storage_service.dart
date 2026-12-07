import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/app_constants.dart';
import '../models/task_model.dart';
import 'task_storage_service.dart';

/// SharedPreferences-backed local storage implementation for tasks.
class LocalTaskStorageService implements TaskStorageService {
  LocalTaskStorageService(this._prefs);

  final SharedPreferences _prefs;

  @override
  Future<List<TaskItem>> loadTasks() async {
    try {
      final raw = _prefs.getString(AppConstants.tasksStorageKey);
      if (raw == null || raw.isEmpty) return [];
      return TaskItem.decodeList(raw);
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> saveTasks(List<TaskItem> tasks) async {
    final encoded = TaskItem.encodeList(tasks);
    await _prefs.setString(AppConstants.tasksStorageKey, encoded);
  }

  @override
  Future<void> clearTasks() async {
    await _prefs.remove(AppConstants.tasksStorageKey);
  }
}
