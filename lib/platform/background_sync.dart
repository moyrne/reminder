import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:reminder/application/native_schedule_sync.dart';
import 'package:reminder/application/settings_service.dart';
import 'package:reminder/platform/reminder_scheduler.dart';
import 'package:reminder/platform/timezone_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Executed inside ReminderSyncJobService's headless FlutterEngine.
/// IMPORTANT: This isolate NEVER opens SQLite. It only reads the SharedPreferences
/// rule mirror and updates native alarms/snapshots. All SQLite access belongs to the
/// single AppDatabase instance owned by the main Dart engine.
/// The native job waits for `jobDone` or its safety timeout before finishing.
@pragma('vm:entry-point')
Future<void> reminderSyncEntrypoint() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();

  try {
    final scheduler = MethodChannelReminderScheduler();
    final location = await loadDeviceTimeZone(scheduler.getLocalTimezoneName);
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsService.load(prefs);
    await synchronizeNativeSchedulesFromMirror(
      scheduler: scheduler,
      location: location,
      settings: settings,
    );
    if (kDebugMode) {
      debugPrint('后台原生计划同步完成（未打开数据库，location=${location.name}）');
    }
  } on Object catch (error, stackTrace) {
    debugPrint('后台原生同步异常（原生队列继续兜底）：$error\n$stackTrace');
  } finally {
    await const MethodChannel('com.moyrn.reminder/sync_job_control')
        .invokeMethod<void>('jobDone');
  }
}
