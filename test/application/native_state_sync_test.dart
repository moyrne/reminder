import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reminder/application/native_schedule_sync.dart';
import 'package:reminder/application/reminder_service.dart';
import 'package:reminder/application/settings_service.dart';
import 'package:reminder/data/database.dart';
import 'package:reminder/data/database_opener.dart';
import 'package:reminder/data/reminder_repository.dart';
import 'package:reminder/domain/recurrence_calculator.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:timezone/timezone.dart' as tz;

import '../support/test_doubles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late tz.Location location;

  setUpAll(() async {
    // timezone 数据由其他测试初始化过或自行加载；使用内置测试资产初始化一次。
    final data = await File('assets/timezone_data.tzf').readAsBytes();
    tz.initializeDatabase(data);
    location = tz.getLocation('Asia/Shanghai');
  });

  test('原生离线触发的完成状态合入唯一数据库，且不清除未读通知', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final repo = ReminderRepository(db);
    final scheduler = FakeReminderScheduler();
    final nowUtc = DateTime.now().toUtc();

    final service = ReminderService(
      repository: repo,
      scheduler: scheduler,
      notificationPermissions: FakeNotificationGateway(),
      location: location,
      settingsProvider: () => const AppSettings(),
      now: () => nowUtc,
    );

    final created = await service.saveReminder(
      title: '一次性喝水',
      startLocal: wallDateTime(2027, 1, 1, 10),
      rule: RecurrenceRule.once(),
    );
    final id = created.reminder.id;

    // 模拟用户在 App 未打开时原生触发并结束，只写了快照。
    final firedMs = nowUtc.add(const Duration(hours: 1)).millisecondsSinceEpoch;
    scheduler.snapshotExtras[id] = <String, Object?>{
      'nextTriggerMillis': 0,
      'lastTriggerMillis': firedMs,
      'autoDisabled': true,
    };
    scheduler.operations.clear();
    scheduler.cancelledNotifications.clear();

    await service.syncFromNativeSnapshots();

    final after = await repo.getById(id);
    expect(after!.enabled, isFalse);
    expect(after.nextTriggerUtc, isNull);
    expect(after.lastTriggerUtc?.millisecondsSinceEpoch, firedMs);
    expect(scheduler.cancelledNotifications, isNot(contains(id)));

    // 规则镜像已同步为停用，后台纯原生同步不会再拉起它。
    expect(scheduler.rulesMirror[id]!['enabled'], isFalse);
  });

  test('后台纯镜像原生同步不依赖任何 SQLite 数据库即可完成排程', () async {
    final scheduler = FakeReminderScheduler(canExact: true);
    await scheduler.upsertReminderRule(<String, Object?>{
      'id': 42,
      'title': '镜像每日提醒',
      'note': '无 DB 同步',
      'startLocal': '2026-12-30T08:00:00',
      'ruleJson': RecurrenceRule.daily(interval: 2).toJsonString(),
      'enabled': true,
    });
    await scheduler.upsertReminderRule(<String, Object?>{
      'id': 43,
      'title': '已停用提醒',
      'startLocal': '2026-12-30T08:00:00',
      'ruleJson': RecurrenceRule.daily().toJsonString(),
      'enabled': false,
    });

    final now = DateTime.parse('2026-12-29T00:00:00Z');
    await synchronizeNativeSchedulesFromMirror(
      scheduler: scheduler,
      location: location,
      settings: const AppSettings(),
      now: () => now,
    );

    expect(scheduler.scheduled.containsKey(42), isTrue);
    expect(scheduler.scheduled[42]!.triggerInstantsUtc, isNotEmpty);
    expect(
      scheduler.scheduled[42]!.triggerInstantsUtc.first.isAfter(now),
      isTrue,
    );
    expect(scheduler.scheduled.containsKey(43), isFalse);
  });

  test('文件型单连接数据库在并发增删改启停与原生回写压力下 integrity_check 通过', () async {
    final dir = await Directory.systemTemp.createTemp(
      'reminder_concurrent_test_',
    );
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/reminder.sqlite';

    final db = await openHealthyAppDatabase(path);
    addTearDown(db.close);
    final repo = ReminderRepository(db);
    final scheduler = FakeReminderScheduler();
    final service = ReminderService(
      repository: repo,
      scheduler: scheduler,
      notificationPermissions: FakeNotificationGateway(),
      location: location,
      settingsProvider: () => const AppSettings(),
    );

    final ids = <int>[];
    for (var i = 0; i < 10; i++) {
      final o = await service.saveReminder(
        title: '初始 $i',
        startLocal: DateTime.now().add(Duration(hours: i + 2)),
        rule: RecurrenceRule.daily(),
      );
      ids.add(o.reminder.id);
    }

    // 模拟并发交错：保存/编辑、启停、删除、原生快照合入同时进行。
    for (var round = 0; round < 20; round++) {
      final targetId = ids[round % ids.length];
      final tasks = <Future<void>>[
        service
            .saveReminder(
              title: '吃VC-$round',
              startLocal: DateTime.now().add(Duration(hours: round + 2)),
              rule: RecurrenceRule.weekly(weekdays: <int>[1, 3, 5]),
            )
            .then((_) {}),
        () async {
          final current = await repo.getById(targetId);
          if (current != null) {
            await service.setEnabled(current, round.isEven);
          }
        }(),
        service.syncFromNativeSnapshots(),
      ];
      if (round % 3 == 0) {
        tasks.add(service.deleteReminder(targetId).then((_) {}));
      }
      await Future.wait(tasks);
    }

    final rows = await db.customSelect('PRAGMA integrity_check').get();
    expect(rows.map((r) => r.data.values.first).toList(), <String>['ok']);

    final finalSave = await service.saveReminder(
      title: '压测后仍能保存吃VC',
      startLocal: DateTime.now().add(const Duration(hours: 3)),
      rule: RecurrenceRule.daily(),
    );
    expect(finalSave.reminder.id, greaterThan(0));
  });
}
