import 'package:flutter/services.dart';

abstract interface class ReminderScheduler {
  Future<void> initialize();

  Future<bool> scheduleReminder({
    required int id,
    required String title,
    String? note,
    required List<DateTime> triggerInstantsUtc,
    required bool exhaustive,
    required bool exact,
    required bool sound,
    required bool vibrate,
  });

  Future<void> cancelReminder(int id);

  Future<void> cancelNotification(int id);

  Future<bool> canScheduleExactAlarms();

  Future<bool> isIgnoringBatteryOptimizations();

  Future<String> getLocalTimezoneName();

  Future<String> getDatabasePath();

  Future<void> openExactAlarmSettings();

  Future<void> openNotificationSettings();

  Future<void> openBatteryOptimizationSettings();

  Future<void> openAppDetailsSettings();

  /// 尝试直接跳转厂商自启动管理页；返回 `'autostart'`（已跳转）或 `'unsupported'`（需手动指引）。
  Future<String> openAutoStartSettings();

  /// 安排一条 N 秒后的测试通知（不写入提醒数据库与排程快照，点击通知只回首页）。
  Future<void> scheduleTestAlarm({int delaySeconds = 10});

  Future<List<Map<String, Object?>>> getScheduledReminders();

  /// SharedPreferences 规则镜像接口：供不打开数据库的无头后台同步读取。
  Future<List<Map<String, Object?>>> getReminderRules();

  Future<void> replaceReminderRules(List<Map<String, Object?>> rules);

  Future<void> upsertReminderRule(Map<String, Object?> rule);

  Future<void> removeReminderRule(int id);

  Future<void> saveSyncCallbackHandle(int handle);

  Future<void> scheduleMaintenanceSync({int delayMs = 1000});

  Future<int?> consumeLaunchReminderId();
}

class MethodChannelReminderScheduler implements ReminderScheduler {
  MethodChannelReminderScheduler({MethodChannel? channel})
    : _channel =
          channel ?? const MethodChannel('com.moyrn.reminder/native_scheduler');

  final MethodChannel _channel;

  @override
  Future<void> initialize() async {
    await _channel.invokeMethod<bool>('initialize');
  }

  @override
  Future<bool> scheduleReminder({
    required int id,
    required String title,
    String? note,
    required List<DateTime> triggerInstantsUtc,
    required bool exhaustive,
    required bool exact,
    required bool sound,
    required bool vibrate,
  }) async {
    final result = await _channel.invokeMethod<bool>(
      'scheduleReminder',
      <String, Object?>{
        'id': id,
        'title': title,
        'note': note ?? '',
        'timestamps': triggerInstantsUtc
            .map((t) => t.toUtc().millisecondsSinceEpoch)
            .toList(growable: false),
        'exhaustive': exhaustive,
        'exact': exact,
        'sound': sound,
        'vibrate': vibrate,
      },
    );
    return result ?? false;
  }

  @override
  Future<void> cancelReminder(int id) =>
      _channel.invokeMethod<void>('cancelReminder', id);

  @override
  Future<void> cancelNotification(int id) =>
      _channel.invokeMethod<void>('cancelNotification', id);

  @override
  Future<bool> canScheduleExactAlarms() async =>
      await _channel.invokeMethod<bool>('canScheduleExactAlarms') ?? false;

  @override
  Future<bool> isIgnoringBatteryOptimizations() async =>
      await _channel.invokeMethod<bool>('isIgnoringBatteryOptimizations') ??
      false;

  @override
  Future<String> getLocalTimezoneName() async =>
      await _channel.invokeMethod<String>('getLocalTimezone') ?? 'UTC';

  @override
  Future<String> getDatabasePath() async {
    final value = await _channel.invokeMethod<String>('getDatabasePath');
    if (value == null || value.isEmpty) {
      throw StateError('无法获取提醒数据库路径');
    }
    return value;
  }

  @override
  Future<void> openExactAlarmSettings() =>
      _channel.invokeMethod<void>('openExactAlarmSettings');

  @override
  Future<void> openNotificationSettings() =>
      _channel.invokeMethod<void>('openNotificationSettings');

  @override
  Future<void> openBatteryOptimizationSettings() =>
      _channel.invokeMethod<void>('openBatteryOptimizationSettings');

  @override
  Future<void> openAppDetailsSettings() =>
      _channel.invokeMethod<void>('openAppDetailsSettings');

  @override
  Future<String> openAutoStartSettings() async =>
      await _channel.invokeMethod<String>('openAutoStartSettings') ??
      'unsupported';

  @override
  Future<void> scheduleTestAlarm({int delaySeconds = 10}) =>
      _channel.invokeMethod<void>('scheduleTestAlarm', <String, Object?>{
        'delaySeconds': delaySeconds,
      });

  @override
  Future<List<Map<String, Object?>>> getScheduledReminders() async {
    return _invokeMapList('getScheduledReminders');
  }

  Future<List<Map<String, Object?>>> _invokeMapList(String method) async {
    final list = await _channel.invokeListMethod<Object>(method);
    if (list == null) return const <Map<String, Object?>>[];
    return list
        .whereType<Map<Object?, Object?>>()
        .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
        .toList(growable: false);
  }

  @override
  Future<List<Map<String, Object?>>> getReminderRules() =>
      _invokeMapList('getReminderRules');

  @override
  Future<void> replaceReminderRules(List<Map<String, Object?>> rules) =>
      _channel.invokeMethod<void>('replaceReminderRules', rules);

  @override
  Future<void> upsertReminderRule(Map<String, Object?> rule) =>
      _channel.invokeMethod<void>('upsertReminderRule', rule);

  @override
  Future<void> removeReminderRule(int id) =>
      _channel.invokeMethod<void>('removeReminderRule', id);

  @override
  Future<void> saveSyncCallbackHandle(int handle) =>
      _channel.invokeMethod<void>('saveSyncCallbackHandle', handle);

  @override
  Future<void> scheduleMaintenanceSync({int delayMs = 1000}) =>
      _channel.invokeMethod<void>('scheduleMaintenanceSync', <String, Object?>{
        'delayMs': delayMs,
      });

  @override
  Future<int?> consumeLaunchReminderId() =>
      _channel.invokeMethod<int>('consumeLaunchReminderId');
}
