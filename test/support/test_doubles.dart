import 'package:reminder/platform/notification_service.dart';
import 'package:reminder/platform/reminder_scheduler.dart';

class ScheduledCall {
  ScheduledCall({
    required this.id,
    required this.title,
    required this.note,
    required this.triggerInstantsUtc,
    required this.exhaustive,
    required this.exact,
    required this.sound,
    required this.vibrate,
  });

  final int id;
  final String title;
  final String? note;
  final List<DateTime> triggerInstantsUtc;
  final bool exhaustive;
  final bool exact;
  final bool sound;
  final bool vibrate;
}

class FakeReminderScheduler implements ReminderScheduler {
  FakeReminderScheduler({this.canExact = true});

  final Map<int, ScheduledCall> scheduled = <int, ScheduledCall>{};
  final List<String> operations = <String>[];
  final Set<int> cancelledNotifications = <int>{};
  final Map<int, Map<String, Object?>> rulesMirror =
      <int, Map<String, Object?>>{};
  final Map<int, Map<String, Object?>> snapshotExtras =
      <int, Map<String, Object?>>{};

  bool canExact = true;
  bool batteryIgnored = false;
  bool failSchedule = false;
  bool throwOnSchedule = false;
  bool failCancel = false;
  String timezoneName = 'Asia/Shanghai';
  String autoStartResult = 'unsupported';
  int initializeCalls = 0;
  int savedSyncHandle = 0;
  int maintenanceSyncCalls = 0;
  int? launchReminderId;
  List<int> openSettingsCalls = <int>[];

  @override
  Future<void> initialize() async {
    initializeCalls++;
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
    operations.add('schedule:$id');
    if (throwOnSchedule) throw StateError('模拟系统调度异常');
    if (failSchedule) return false;
    scheduled[id] = ScheduledCall(
      id: id,
      title: title,
      note: note,
      triggerInstantsUtc: List<DateTime>.of(triggerInstantsUtc),
      exhaustive: exhaustive,
      exact: exact,
      sound: sound,
      vibrate: vibrate,
    );
    return true;
  }

  @override
  Future<void> cancelReminder(int id) async {
    operations.add('cancel:$id');
    if (failCancel) throw StateError('模拟取消失败');
    scheduled.remove(id);
    snapshotExtras.remove(id);
  }

  @override
  Future<void> cancelNotification(int id) async {
    operations.add('cancelNotification:$id');
    cancelledNotifications.add(id);
  }

  @override
  Future<bool> canScheduleExactAlarms() async => canExact;

  @override
  Future<bool> isIgnoringBatteryOptimizations() async => batteryIgnored;

  @override
  Future<String> getLocalTimezoneName() async => timezoneName;

  @override
  Future<String> getDatabasePath() async => ':memory:';

  @override
  Future<void> openExactAlarmSettings() async {
    openSettingsCalls.add(1);
  }

  @override
  Future<void> openNotificationSettings() async {
    openSettingsCalls.add(2);
  }

  @override
  Future<void> openBatteryOptimizationSettings() async {
    openSettingsCalls.add(3);
  }

  @override
  Future<void> openAppDetailsSettings() async {
    openSettingsCalls.add(4);
  }

  @override
  Future<String> openAutoStartSettings() async {
    openSettingsCalls.add(5);
    return autoStartResult;
  }

  @override
  Future<void> scheduleTestAlarm({int delaySeconds = 10}) async {}

  @override
  Future<List<Map<String, Object?>>> getScheduledReminders() async =>
      scheduled.values.map((c) {
        final base = <String, Object?>{
          'id': c.id,
          'nextTriggerMillis': c.triggerInstantsUtc.isEmpty
              ? 0
              : c.triggerInstantsUtc.first.millisecondsSinceEpoch,
        };
        return <String, Object?>{...base, ...?snapshotExtras[c.id]};
      }).toList();

  @override
  Future<List<Map<String, Object?>>> getReminderRules() async =>
      rulesMirror.values.toList(growable: false);

  @override
  Future<void> replaceReminderRules(List<Map<String, Object?>> rules) async {
    rulesMirror.clear();
    for (final rule in rules) {
      final id = (rule['id'] as num?)?.toInt();
      if (id != null) rulesMirror[id] = Map<String, Object?>.of(rule);
    }
  }

  @override
  Future<void> upsertReminderRule(Map<String, Object?> rule) async {
    final id = (rule['id'] as num?)?.toInt();
    if (id != null) rulesMirror[id] = Map<String, Object?>.of(rule);
  }

  @override
  Future<void> removeReminderRule(int id) async {
    rulesMirror.remove(id);
  }

  @override
  Future<void> saveSyncCallbackHandle(int handle) async {
    savedSyncHandle = handle;
  }

  @override
  Future<void> scheduleMaintenanceSync({int delayMs = 1000}) async {
    maintenanceSyncCalls++;
  }

  @override
  Future<int?> consumeLaunchReminderId() async {
    final value = launchReminderId;
    launchReminderId = null;
    return value;
  }
}

class FakeNotificationGateway implements NotificationPermissionGateway {
  FakeNotificationGateway({this.enabled = true, this.grantOnRequest = true});

  bool enabled;
  bool grantOnRequest;
  int initializeCalls = 0;
  int requestCalls = 0;

  @override
  Future<void> initialize() async {
    initializeCalls++;
  }

  @override
  Future<bool> areNotificationsEnabled() async => enabled;

  @override
  Future<bool> requestNotificationsPermission() async {
    requestCalls++;
    if (grantOnRequest) enabled = true;
    return enabled;
  }
}
