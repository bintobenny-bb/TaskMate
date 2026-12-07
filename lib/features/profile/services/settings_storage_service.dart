import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/app_constants.dart';
import '../models/user_settings.dart';

/// Persists [UserSettings] locally using SharedPreferences.
class SettingsStorageService {
  SettingsStorageService(this._prefs);

  final SharedPreferences _prefs;

  UserSettings loadSettings() {
    final raw = _prefs.getString(AppConstants.settingsStorageKey);
    if (raw == null || raw.isEmpty) return const UserSettings();
    return UserSettings.decode(raw);
  }

  Future<void> saveSettings(UserSettings settings) async {
    await _prefs.setString(
      AppConstants.settingsStorageKey,
      settings.encode(),
    );
  }
}
