import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SettingsStore extends ChangeNotifier {
  SettingsStore(this._preferences);

  static const _themeKey = 'theme';
  static const _automaticUpdatesKey = 'automaticUpdates';
  final SharedPreferences _preferences;

  ThemeMode get themeMode => ThemeMode.values.asNameMap()[_preferences.getString(_themeKey)] ?? ThemeMode.system;

  Future<void> setThemeMode(ThemeMode mode) async {
    await _preferences.setString(_themeKey, mode.name);
    notifyListeners();
  }

  bool get automaticUpdates => _preferences.getBool(_automaticUpdatesKey) ?? true;

  Future<void> setAutomaticUpdates(bool value) async {
    await _preferences.setBool(_automaticUpdatesKey, value);
    notifyListeners();
  }
}
