import 'package:shared_preferences/shared_preferences.dart';

class AppSettings {
  const AppSettings({
    this.exactEnabled = true,
    this.soundEnabled = true,
    this.vibrationEnabled = true,
    this.notificationPromptShown = false,
  });

  final bool exactEnabled;
  final bool soundEnabled;
  final bool vibrationEnabled;
  final bool notificationPromptShown;

  AppSettings copyWith({
    bool? exactEnabled,
    bool? soundEnabled,
    bool? vibrationEnabled,
    bool? notificationPromptShown,
  }) {
    return AppSettings(
      exactEnabled: exactEnabled ?? this.exactEnabled,
      soundEnabled: soundEnabled ?? this.soundEnabled,
      vibrationEnabled: vibrationEnabled ?? this.vibrationEnabled,
      notificationPromptShown:
          notificationPromptShown ?? this.notificationPromptShown,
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

  static AppSettings load(SharedPreferences prefs) {
    return AppSettings(
      exactEnabled: prefs.getBool(_exactKey) ?? true,
      soundEnabled: prefs.getBool(_soundKey) ?? true,
      vibrationEnabled: prefs.getBool(_vibrateKey) ?? true,
      notificationPromptShown: prefs.getBool(_promptKey) ?? false,
    );
  }

  AppSettings read() => load(_prefs);

  Future<void> save(AppSettings value) async {
    await Future.wait(<Future<bool>>[
      _prefs.setBool(_exactKey, value.exactEnabled),
      _prefs.setBool(_soundKey, value.soundEnabled),
      _prefs.setBool(_vibrateKey, value.vibrationEnabled),
      _prefs.setBool(_promptKey, value.notificationPromptShown),
    ]);
  }
}
