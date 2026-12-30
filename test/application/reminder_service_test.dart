import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reminder/application/reminder_service.dart';
import 'package:reminder/application/settings_service.dart';
import 'package:reminder/data/database.dart';
import 'package:reminder/data/reminder_repository.dart';
import 'package:reminder/domain/recurrence_calculator.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:timezone/timezone.dart' as tz;

import '../support/test_doubles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late ReminderRepository repo;
  late FakeReminderScheduler scheduler;
  late FakeNotificationGateway gateway;
  late DateTime nowUtc;
  late AppSettings settings;

  setUp(() async {
    final data = await rootBundle.load('assets/timezone_data.tzf');
    tz.initializeDatabase(data.buffer.asUint8List());

    db = AppDatabase.memory();
    repo = ReminderRepository(db);
    scheduler = FakeReminderScheduler();
    gateway = FakeNotificationGateway(enabled: true);
    settings = const AppSettings();
    nowUtc = DateTime.utc(2027, 3, 1, 0, 0); // 2027-03-01 08:00 Asia/Shanghai
  });

  tearDown(() async {
    await db.close();
  });

  ReminderService buildService({tz.Location? location}) {
    return ReminderService(
      repository: repo,
      scheduler: scheduler,
      notificationPermissions: gateway,
      location: location ?? tz.getLocation('Asia/Shanghai'),
      settingsProvider: () => settings,
      now: () => nowUtc,
    );
  }

  test('创建提醒：校验、计算、入库后先取消旧闹钟再注册，且只保留一个计划', () async {
    final service = buildService();
    final outcome = await service.saveReminder(
      title: '  喝水  ',
      note: ' 每天一杯 ',
      startLocal: wallDateTime(2027, 3, 1, 9),
      rule: RecurrenceRule.daily(interval: 2),
    );

    expect(outcome.warning, isNull);
    expect(outcome.reminder.id, greaterThan(0));
    expect(outcome.reminder.title, '喝水');
    expect(outcome.reminder.note, '每天一杯');
    expect(outcome.reminder.nextTriggerUtc, isNotNull);

    final calls = scheduler.operations
        .where((op) => op.startsWith('cancel:') || op.startsWith('schedule:'))
        .toList();
    expect(calls.first, startsWith('cancel:'));
    expect(calls.last, startsWith('schedule:'));
    expect(scheduler.scheduled, hasLength(1));

    final plan = scheduler.scheduled.values.single.triggerInstantsUtc;
    expect(plan.length, ReminderService.horizonCount);
    expect(plan.first.toUtc(), outcome.reminder.nextTriggerUtc!.toUtc());
    expect(plan[1].difference(plan[0]).inHours, 48);
  });

  test('更新提醒后旧配置不再存在于系统闹钟表', () async {
    final service = buildService();
    final created = await service.saveReminder(
      title: '健身',
      startLocal: wallDateTime(2027, 3, 1, 10),
      rule: RecurrenceRule.daily(),
    );
    final id = created.reminder.id;
    scheduler.operations.clear();

    final updated = await service.saveReminder(
      reminderId: id,
      title: '晨跑',
      startLocal: wallDateTime(2027, 3, 1, 7),
      rule: RecurrenceRule.weekly(weekdays: <int>[1, 3, 5]),
    );
    expect(updated.reminder.title, '晨跑');
    expect(updated.reminder.rule.type, RecurrenceType.weekly);
    expect(scheduler.operations.first, 'cancel:$id');
    expect(scheduler.scheduled.keys, <int>[id]);
    expect(scheduler.scheduled.values.single.title, '晨跑');
  });

  test('停用取消系统闹钟但保留规则，重新启用从当前时间之后计算不补发', () async {
    final service = buildService();
    final created = await service.saveReminder(
      title: '每两小时喝水',
      startLocal: wallDateTime(2027, 3, 1, 1),
      rule: RecurrenceRule.daily(),
    );
    final id = created.reminder.id;

    await service.setEnabled(created.reminder, false);
    var loaded = await repo.getById(id);
    expect(loaded!.enabled, isFalse);
    expect(loaded.nextTriggerUtc, isNull);
    expect(loaded.rule.type, RecurrenceType.daily);
    expect(scheduler.scheduled, isEmpty);

    // 时间推进 10 天后再启用：锚点不变，第一次触发严格晚于当前时刻。
    nowUtc = nowUtc.add(const Duration(days: 10));
    await service.setEnabled(loaded, true);
    loaded = await repo.getById(id);
    expect(loaded!.enabled, isTrue);
    expect(loaded.nextTriggerUtc, isNotNull);
    expect(loaded.nextTriggerUtc!.isAfter(nowUtc), isTrue);
    expect(loaded.nextTriggerUtc!.difference(nowUtc).inHours <= 24, isTrue);
    final plan = scheduler.scheduled.values.single.triggerInstantsUtc;
    expect(plan[1].difference(plan[0]).inHours, 24);
  });

  test('删除提醒同时取消闹钟和通知并删除数据', () async {
    final service = buildService();
    final created = await service.saveReminder(
      title: '临时提醒',
      startLocal: wallDateTime(2027, 3, 1, 12),
      rule: RecurrenceRule.once(),
    );
    final id = created.reminder.id;

    await service.deleteReminder(id);
    expect(await repo.getById(id), isNull);
    expect(scheduler.scheduled, isEmpty);
    expect(scheduler.cancelledNotifications, contains(id));
  });

  test('调度失败保留提醒并记录错误，重试成功后清除错误', () async {
    final service = buildService();
    scheduler.failSchedule = true;

    final outcome = await service.saveReminder(
      title: '失败重试提醒',
      startLocal: wallDateTime(2027, 3, 1, 15),
      rule: RecurrenceRule.weekly(weekdays: <int>[2]),
    );
    expect(outcome.warning, contains('开启提醒失败'));
    expect(outcome.reminder.lastError, isNotNull);

    final inDb = await repo.getById(outcome.reminder.id);
    expect(inDb, isNotNull);
    expect(inDb!.lastError, isNotNull);

    scheduler.failSchedule = false;
    final retried = await service.retrySchedule(inDb.id);
    expect(retried.warning, isNull);
    expect(retried.reminder.lastError, isNull);
    expect(scheduler.scheduled, hasLength(1));
  });

  test('通知权限拒绝后允许保存并给出明确警告', () async {
    final service = buildService();
    gateway.enabled = false;

    final outcome = await service.saveReminder(
      title: '无通知权限也能保存',
      startLocal: wallDateTime(2027, 3, 1, 14),
      rule: RecurrenceRule.once(),
    );
    expect(outcome.warning, contains('通知权限未开启'));
    expect(outcome.reminder.lastError, isNull);
    expect(scheduler.scheduled, hasLength(1));
  });

  test('非法输入不写数据库也不注册系统闹钟', () async {
    final service = buildService();
    final badCases = <Future<SaveReminderOutcome> Function()>[
      () => service.saveReminder(
        title: '   ',
        startLocal: wallDateTime(2027, 3, 1, 15),
        rule: RecurrenceRule.once(),
      ),
      () => service.saveReminder(
        title: '过去的一次性',
        startLocal: wallDateTime(2027, 3, 1, 7, 59),
        rule: RecurrenceRule.once(),
      ),
      () => service.saveReminder(
        title: '空星期',
        startLocal: wallDateTime(2027, 3, 1, 15),
        rule: RecurrenceRule.weekly(weekdays: const <int>[]),
      ),
    ];
    for (final run in badCases) {
      await expectLater(run, throwsA(isA<ReminderValidationException>()));
    }
    expect(await repo.getAll(), isEmpty);
    expect(scheduler.scheduled, isEmpty);
  });

  test('未授权精确闹钟时自动降级为非精确调度并提示可能延迟', () async {
    final service = buildService();
    scheduler.canExact = false;
    settings = const AppSettings(exactEnabled: true);

    final outcome = await service.saveReminder(
      title: '非精确降级',
      startLocal: wallDateTime(2027, 3, 2, 8),
      rule: RecurrenceRule.daily(),
    );
    expect(outcome.warning, contains('可能延迟'));
    expect(scheduler.scheduled.values.single.exact, isFalse);
  });

  test('快速连续操作通过互斥队列串行执行且不残留旧闹钟', () async {
    final service = buildService();
    final created = await service.saveReminder(
      title: '并发测试',
      startLocal: wallDateTime(2027, 3, 1, 9),
      rule: RecurrenceRule.daily(),
    );
    final r = (await repo.getById(created.reminder.id))!;

    await Future.wait(<Future<void>>[
      service.setEnabled(r, false),
      service
          .saveReminder(
            reminderId: r.id,
            title: '并发更新后删除',
            startLocal: wallDateTime(2027, 3, 2, 10),
            rule: RecurrenceRule.weekly(weekdays: <int>[2, 4]),
          )
          .then((_) {}),
      service.deleteReminder(r.id),
    ]);

    expect(await repo.getById(r.id), isNull);
    expect(scheduler.scheduled, isEmpty);
  });

  test('重复校准幂等，时区变化后按新时区重新计算本地时间', () async {
    final service = buildService(location: tz.getLocation('Asia/Shanghai'));
    final created = await service.saveReminder(
      title: '每天八点',
      startLocal: wallDateTime(2027, 3, 2, 8),
      rule: RecurrenceRule.daily(),
    );
    final before = (await repo.getById(created.reminder.id))!.nextTriggerUtc!;

    await service.synchronizeAll();
    await service.synchronizeAll();
    expect(scheduler.scheduled, hasLength(1));
    final afterSync = (await repo.getById(created.reminder.id))!
        .nextTriggerUtc!;
    expect(afterSync, before);

    service.location = tz.getLocation('America/New_York');
    await service.synchronizeAll();
    final afterTz = (await repo.getById(created.reminder.id))!.nextTriggerUtc!;
    // 纽约 08:00 与北京时间 08:00 相差 12 或 13 小时（取决于各自偏移）。
    expect(
      afterTz.difference(before).abs().inHours,
      anyOf(11, 12, 13, 14, 23, 24, 25),
    );
  });

  test('后台同步遇到已自动结束的提醒只取消闹钟，绝不清除用户未读通知', () async {
    final id = await repo.insert(
      Reminder(
        title: '已触发未读的一次性',
        startLocal: wallDateTime(2027, 3, 1, 8, 30),
        rule: RecurrenceRule.once(),
        enabled: false,
        createdAt: nowUtc,
        updatedAt: nowUtc,
      ),
    );

    await buildService().synchronizeAll();
    expect(scheduler.operations, contains('cancel:$id'));
    expect(scheduler.cancelledNotifications, isNot(contains(id)));

    // 用户显式停用时仍应清除该提醒的旧通知。
    await repo.updateSchedule(id, enabled: true);
    final enabledReminder = (await repo.getById(id))!;
    await buildService().setEnabled(enabledReminder, false);
    expect(scheduler.cancelledNotifications, contains(id));
  });

  test('损坏 JSON 数据行在同步中不调度并停用', () async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final id = await db
        .into(db.reminders)
        .insert(
          RemindersCompanion.insert(
            title: '损坏',
            startLocal: '2027-03-01T10:00:00',
            ruleJson: 'bad',
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
    await repo.getAll();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final service = buildService();
    await service.synchronizeAll();
    expect(scheduler.scheduled.containsKey(id), isFalse);
  });
}
