import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reminder/platform/reminder_scheduler.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.moyrn.reminder/native_scheduler');
  final calls = <MethodCall>[];
  late MethodChannelReminderScheduler scheduler;

  setUp(() {
    calls.clear();
    scheduler = MethodChannelReminderScheduler(channel: channel);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          switch (call.method) {
            case 'initialize':
            case 'cancelReminder':
            case 'cancelNotification':
            case 'openExactAlarmSettings':
            case 'openNotificationSettings':
            case 'openBatteryOptimizationSettings':
            case 'openAppDetailsSettings':
            case 'saveSyncCallbackHandle':
            case 'scheduleMaintenanceSync':
            case 'scheduleTestAlarm':
              return true;
            case 'openAutoStartSettings':
              return 'unsupported';
            case 'scheduleReminder':
              return true;
            case 'canScheduleExactAlarms':
            case 'isIgnoringBatteryOptimizations':
              return true;
            case 'getLocalTimezone':
              return 'Asia/Shanghai';
            case 'getDatabasePath':
              return '/data/data/com.moyrn.reminder/databases/reminder.sqlite';
            case 'consumeLaunchReminderId':
              return 42;
            case 'getScheduledReminders':
              return <Map<Object?, Object?>>[
                <Object?, Object?>{'id': 7, 'nextTriggerMillis': 1000},
              ];
            case 'getReminderRules':
              return <Map<Object?, Object?>>[
                <Object?, Object?>{'id': 7, 'title': '规则镜像'},
              ];
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('scheduleReminder 序列化所有字段并将 UTC 时间转换为毫秒', () async {
    final t1 = DateTime.parse('2027-01-01T00:00:00Z');
    final t2 = DateTime.parse('2027-01-02T00:00:00Z');
    final ok = await scheduler.scheduleReminder(
      id: 7,
      title: '标题',
      note: '备注',
      triggerInstantsUtc: <DateTime>[t1, t2],
      exhaustive: false,
      exact: true,
      sound: false,
      vibrate: true,
    );
    expect(ok, isTrue);
    expect(calls, hasLength(1));
    final args = Map<String, Object?>.from(calls.single.arguments as Map);
    expect(args['id'], 7);
    expect(args['title'], '标题');
    expect(args['note'], '备注');
    expect(args['timestamps'], <int>[
      t1.millisecondsSinceEpoch,
      t2.millisecondsSinceEpoch,
    ]);
    expect(args['exhaustive'], isFalse);
    expect(args['exact'], isTrue);
    expect(args['sound'], isFalse);
    expect(args['vibrate'], isTrue);
  });

  test('取消、权限、设置页与同步接口参数符合原生约定', () async {
    await scheduler.cancelReminder(9);
    expect(calls.last.method, 'cancelReminder');
    expect(calls.last.arguments, 9);

    await scheduler.cancelNotification(10);
    expect(calls.last.arguments, 10);

    expect(await scheduler.canScheduleExactAlarms(), isTrue);
    expect(await scheduler.isIgnoringBatteryOptimizations(), isTrue);
    expect(await scheduler.getLocalTimezoneName(), 'Asia/Shanghai');
    expect(
      await scheduler.getDatabasePath(),
      '/data/data/com.moyrn.reminder/databases/reminder.sqlite',
    );

    final snapshots = await scheduler.getScheduledReminders();
    expect(snapshots.single['id'], 7);

    await scheduler.saveSyncCallbackHandle(1234567890123);
    expect(calls.last.arguments, 1234567890123);

    await scheduler.scheduleMaintenanceSync(delayMs: 250);
    expect(
      Map<Object?, Object?>.from(calls.last.arguments as Map)['delayMs'],
      250,
    );

    expect(await scheduler.consumeLaunchReminderId(), 42);
    await scheduler.openExactAlarmSettings();
    await scheduler.openNotificationSettings();
    await scheduler.openBatteryOptimizationSettings();
    await scheduler.openAppDetailsSettings();
  });

  test('自启动跳转与测试提醒通道契约正确', () async {
    final r = await scheduler.openAutoStartSettings();
    expect(r, 'unsupported');
    expect(calls.last.method, 'openAutoStartSettings');
    expect(calls.last.arguments, isNull);

    await scheduler.scheduleTestAlarm(delaySeconds: 10);
    expect(calls.last.method, 'scheduleTestAlarm');
    expect(
      Map<String, Object?>.from(calls.last.arguments as Map)['delaySeconds'],
      10,
    );
  });

  test('规则镜像接口的通道方法名与参数序列化符合原生契约', () async {
    final rules = <Map<String, Object?>>[
      <String, Object?>{'id': 7, 'title': '镜像', 'enabled': true},
    ];
    await scheduler.replaceReminderRules(rules);
    expect(calls.last.method, 'replaceReminderRules');
    expect(calls.last.arguments, rules);

    await scheduler.upsertReminderRule(rules.first);
    expect(calls.last.method, 'upsertReminderRule');
    expect(calls.last.arguments, rules.first);

    await scheduler.removeReminderRule(7);
    expect(calls.last.method, 'removeReminderRule');
    expect(calls.last.arguments, 7);

    final got = await scheduler.getReminderRules();
    expect(got.single['title'], '规则镜像');
  });
}
