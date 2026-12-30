import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:reminder/app.dart';
import 'package:reminder/application/reminder_service.dart';
import 'package:reminder/application/settings_service.dart';
import 'package:reminder/application/providers.dart';
import 'package:reminder/platform/background_sync.dart';
import 'package:reminder/platform/maintenance_alarm.dart';
import 'package:reminder/platform/notification_service.dart';
import 'package:reminder/platform/reminder_scheduler.dart';
import 'package:reminder/platform/timezone_service.dart';
import 'package:reminder/data/database_opener.dart';
import 'package:reminder/data/reminder_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final scheduler = MethodChannelReminderScheduler();
  try {
    await scheduler.initialize();
  } on Object catch (error) {
    developer.log('原生通知渠道初始化失败', error: error);
  }

  await ensureTimeZoneDatabaseLoaded();
  tz.Location location;
  try {
    location = await loadDeviceTimeZone(scheduler.getLocalTimezoneName);
  } on Object {
    location = tz.UTC;
  }

  final prefs = await SharedPreferences.getInstance();

  String dbPath;
  try {
    dbPath = await scheduler.getDatabasePath();
  } on Object {
    final dir = await getApplicationDocumentsDirectory();
    dbPath = p.join(dir.path, 'reminder.sqlite');
  }
  await Directory(dbPath).parent.create(recursive: true);
  // 全应用唯一的 AppDatabase 实例只在这里打开一次（主 Dart 引擎）。
  final database = await openHealthyAppDatabase(
    dbPath,
    onRecoveredCorrupt: (message) =>
        developer.log(message, name: 'reminder.db.recovery'),
  );

  final notificationService = LocalNotificationPermissionService();
  try {
    await notificationService.initialize();
  } on Object catch (error) {
    developer.log('通知插件初始化失败', error: error);
  }

  // 首帧前完成一次单连接同步：合入离线原生触发记录、刷新规则镜像并校准闹钟。
  try {
    final startupService = ReminderService(
      repository: ReminderRepository(database),
      scheduler: scheduler,
      notificationPermissions: notificationService,
      location: location,
      settingsProvider: () => SettingsService.load(prefs),
    );
    await startupService.synchronizeAll();
  } on Object catch (error) {
    developer.log('启动数据库/闹钟同步失败（首页将继续尝试）', error: error);
  }

  final handle = ui.PluginUtilities.getCallbackHandle(reminderSyncEntrypoint)
      ?.toRawHandle();
  if (handle != null) {
    try {
      await scheduler.saveSyncCallbackHandle(handle);
    } on Object catch (error) {
      developer.log('保存后台同步回调句柄失败', error: error);
    }
  }

  unawaited(initializePeriodicMaintenance());

  runApp(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        sharedPreferencesProvider.overrideWithValue(prefs),
        locationProvider.overrideWithValue(location),
      ],
      child: const ReminderApp(),
    ),
  );
}
