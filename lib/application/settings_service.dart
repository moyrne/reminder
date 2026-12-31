import 'package:reminder/domain/cycle_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppSettings {
  const AppSettings({
    this.exactEnabled = true,
    this.soundEnabled = true,
    this.vibrationEnabled = true,
    this.notificationPromptShown = false,
    this.refreshMinutes = kDefaultRefreshMinutes,
  });

  final bool exactEnabled;
  final bool soundEnabled;
  final bool vibrationEnabled;
  final bool notificationPromptShown;
  final int refreshMinutes;

  AppSettings copyWith({
    bool? exactEnabled,
    bool? soundEnabled,
    bool? vibrationEnabled,
    bool? notificationPromptShown,
    int? refreshMinutes,
  }) {
    return AppSettings(
      exactEnabled: exactEnabled ?? this.exactEnabled,
      soundEnabled: soundEnabled ?? this.soundEnabled,
      vibrationEnabled: vibrationEnabled ?? this.vibrationEnabled,
      notificationPromptShown:
          notificationPromptShown ?? this.notificationPromptShown,
      refreshMinutes: refreshMinutes ?? this.refreshMinutes,
    );
  }
}

class SettingsService {
  SettingsService(this._prefs);

  final SharedPreferences _prefs;

  static const String _exactKey = 'settings_exact_enabled';
  static const String _soundKey = 'settings_sound_enabled';
  static const String _vibrateKey = 'settings_vibration_enabled';
  static const String _promptKey = 'settings_notification_prompt_shown';
  static const String _refreshKey = 'settings_refresh_minutes';

  static AppSettings load(SharedPreferences prefs) {
    final rawRefresh = prefs.getInt(_refreshKey) ?? kDefaultRefreshMinutes;
    return AppSettings(
      exactEnabled: prefs.getBool(_exactKey) ?? true,
      soundEnabled: prefs.getBool(_soundKey) ?? true,
      vibrationEnabled: prefs.getBool(_vibrateKey) ?? true,
      notificationPromptShown: prefs.getBool(_promptKey) ?? false,
      refreshMinutes: rawRefresh >= 0 && rawRefresh < 24 * 60
          ? rawRefresh
          : kDefaultRefreshMinutes,
    );
  }

  AppSettings read() => load(_prefs);

  Future<void> save(AppSettings value) async {
    await Future.wait(<Future<bool>>[
      _prefs.setBool(_exactKey, value.exactEnabled),
      _prefs.setBool(_soundKey, value.soundEnabled),
      _prefs.setBool(_vibrateKey, value.vibrationEnabled),
      _prefs.setBool(_promptKey, value.notificationPromptShown),
      _prefs.setInt(_refreshKey, value.refreshMinutes),
    ]);
  }
}
