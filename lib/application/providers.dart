import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reminder/application/reminder_service.dart';
import 'package:reminder/application/settings_service.dart';
import 'package:reminder/data/database.dart';
import 'package:reminder/data/completion_repository.dart';
import 'package:reminder/data/reminder_repository.dart';
import 'package:reminder/platform/notification_service.dart';
import 'package:reminder/platform/reminder_scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw StateError('sharedPreferencesProvider 必须在启动时 override');
});

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  throw StateError('appDatabaseProvider 必须在启动时 override');
});

final locationProvider = Provider<tz.Location>((ref) => tz.UTC);

final notificationGatewayProvider = Provider<NotificationPermissionGateway>(
  (ref) => LocalNotificationPermissionService(),
);

final reminderSchedulerProvider = Provider<ReminderScheduler>(
  (ref) => MethodChannelReminderScheduler(),
);

final settingsControllerProvider =
    NotifierProvider<SettingsController, AppSettings>(SettingsController.new);

class SettingsController extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    return SettingsService.load(ref.watch(sharedPreferencesProvider));
  }

  Future<void> setExactEnabled(bool value) =>
      _update(state.copyWith(exactEnabled: value), reschedule: true);

  Future<void> setSoundEnabled(bool value) =>
      _update(state.copyWith(soundEnabled: value), reschedule: true);

  Future<void> setVibrationEnabled(bool value) =>
      _update(state.copyWith(vibrationEnabled: value), reschedule: true);

  Future<void> markNotificationPromptShown() =>
      _update(state.copyWith(notificationPromptShown: true), reschedule: false);

  Future<void> _update(AppSettings next, {required bool reschedule}) async {
    state = next;
    final prefs = ref.read(sharedPreferencesProvider);
    try {
      await SettingsService(prefs).save(next);
    } on Object catch (error) {
      developer.log('保存设置失败', error: error);
    }

    if (reschedule) {
      try {
        await ref.read(reminderServiceProvider).synchronizeAll();
      } on Object catch (error) {
        developer.log('设置变更后重新同步提醒失败', error: error);
      }
    }
  }
}

final reminderRepositoryProvider = Provider<ReminderRepository>(
  (ref) => ReminderRepository(ref.watch(appDatabaseProvider)),
);

final completionRepositoryProvider = Provider<CompletionRepository>(
  (ref) => CompletionRepository(ref.watch(appDatabaseProvider)),
);

final reminderServiceProvider = Provider<ReminderService>((ref) {
  return ReminderService(
    repository: ref.watch(reminderRepositoryProvider),
    completionRepository: ref.watch(completionRepositoryProvider),
    scheduler: ref.watch(reminderSchedulerProvider),
    notificationPermissions: ref.watch(notificationGatewayProvider),
    location: ref.watch(locationProvider),
    settingsProvider: () => ref.read(settingsControllerProvider),
  );
});

final notificationPermissionProvider = FutureProvider<bool>(
  (ref) => ref.watch(notificationGatewayProvider).areNotificationsEnabled(),
);

final exactAlarmPermissionProvider = FutureProvider<bool>(
  (ref) => ref.watch(reminderSchedulerProvider).canScheduleExactAlarms(),
);

final batteryOptimizationIgnoredProvider = FutureProvider<bool>(
  (ref) =>
      ref.watch(reminderSchedulerProvider).isIgnoringBatteryOptimizations(),
);
