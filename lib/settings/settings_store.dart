import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SettingsStore extends ChangeNotifier {
  SettingsStore(this._preferences);

  static const _themeKey = 'theme';
  static const _automaticUpdatesKey = 'automaticUpdates';
  static const _lastUpdateCheckKey = 'lastUpdateCheck';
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

  /// When the app last got an answer about updates.
  DateTime? get lastUpdateCheck => switch (_preferences.getInt(_lastUpdateCheckKey)) {
    final time? => DateTime.fromMillisecondsSinceEpoch(time),
    null => null,
  };

  Future<void> setLastUpdateCheck(DateTime time) =>
      _preferences.setInt(_lastUpdateCheckKey, time.millisecondsSinceEpoch);
}
