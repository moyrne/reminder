import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:reminder/application/providers.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:reminder/main.dart' as app_main;
import 'package:reminder/presentation/home/home_page.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    '前台存活期间：多条真实一次性提醒到点齐发 + 高频编辑固定规模数据池与后台同步压测不损坏数据库',
    (tester) async {
      await tester.runAsync(() async {
        await app_main.main();
      });
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 3)));

      final context = tester.element(find.byType(HomePage));
      final container = ProviderScope.containerOf(context);
      final service = container.read(reminderServiceProvider);
      final repo = container.read(reminderRepositoryProvider);
      final db = container.read(appDatabaseProvider);
      final scheduler = container.read(reminderSchedulerProvider);
      final location = container.read(locationProvider);

      final result = await tester.runAsync(() async {
        // 清理旧测试数据与快照。
        final existing = await repo.getAll();
        for (final r in existing) {
          await service.deleteReminder(r.id);
        }

        final nowZoned = tz.TZDateTime.from(DateTime.now().toUtc(), location);
        final minuteFloor = DateTime.utc(
          nowZoned.year,
          nowZoned.month,
          nowZoned.day,
          nowZoned.hour,
          nowZoned.minute,
        );
        final fireLocal = minuteFloor.add(const Duration(minutes: 1));
        final fireInstantUtc = tz.TZDateTime(
          location,
          fireLocal.year,
          fireLocal.month,
          fireLocal.day,
          fireLocal.hour,
          fireLocal.minute,
        ).toUtc();

        final startEpochMs = DateTime.now().toUtc().millisecondsSinceEpoch;

        // 8 条目标一次性提醒到点齐发（走正常 service 排程，不篡改其原生队列）。
        final targetIds = <int>[];
        for (var i = 0; i < 8; i++) {
          final o = await service.saveReminder(
            title: 'ConcurrentOnce_$i',
            note: '到点齐发压力测试',
            startLocal: fireLocal,
            rule: RecurrenceRule.once(),
          );
          targetIds.add(o.reminder.id);
        }

        // 固定 12 条可编辑草稿池（模拟用户高频编辑现有提醒，而非无限新增垃圾行）。
        final scratchIds = <int>[];
        for (var i = 0; i < 12; i++) {
          final o = await service.saveReminder(
            title: '草稿初始_$i',
            startLocal: fireLocal.add(Duration(hours: i + 2)),
            rule: RecurrenceRule.daily(),
          );
          scratchIds.add(o.reminder.id);
        }

        final everFiredIds = <int>{};
        var dbOps = 0;
        var syncOps = 0;
        var headlessTriggers = 0;
        var round = 0;

        // 覆盖触发前的准备期 + 到点触发高峰 + 触发后 30 秒恢复期（真实墙钟）。
        final stopTime = fireInstantUtc.add(const Duration(seconds: 30));
        while (DateTime.now().toUtc().isBefore(stopTime)) {
          round++;
          final nowUtc = DateTime.now().toUtc();

          final scratchIndex = round % scratchIds.length;
          final scratchId = scratchIds[scratchIndex];

          final futures = <Future<void>>[
            service
                .saveReminder(
                  reminderId: scratchId,
                  title: '吃VC',
                  note: '并发编辑第 $round 次',
                  startLocal: nowUtc.add(const Duration(hours: 3)),
                  rule: round.isEven ? RecurrenceRule.daily() : RecurrenceRule.weekly(weekdays: const <int>[1, 3, 5]),
                )
                .then((_) => dbOps++),
            () async {
              final target = await repo.getById(scratchIds[(scratchIndex + 5) % scratchIds.length]);
              if (target != null) {
                await service.setEnabled(target, round % 6 >= 2);
                dbOps++;
              }
            }(),
            service.syncFromNativeSnapshots().then((_) => syncOps++),
          ];

          if (round % 8 == 0) {
            futures.add(service.synchronizeAll().then((_) => syncOps++));
            futures.add(
              scheduler.scheduleMaintenanceSync(delayMs: 0).then((_) => headlessTriggers++),
            );
          }

          await Future.wait(futures);

          // 采样原生快照，记录任何已经触发过的目标（即便后续自动清理快照也不漏记）。
          final snaps = await scheduler.getScheduledReminders();

          for (final s in snaps) {
            final id = (s['id'] as num?)?.toInt() ?? 0;
            final last = (s['lastTriggerMillis'] as num?)?.toInt() ?? 0;
            if (targetIds.contains(id) && last >= startEpochMs - 10000) {
              everFiredIds.add(id);
            }
          }

          await Future<void>.delayed(const Duration(milliseconds: 100));
        }

        // 合入剩余原生快照到数据库。
        await service.syncFromNativeSnapshots();

        final integrity = await db.customSelect('PRAGMA integrity_check').get();
        final quick = await db.customSelect('PRAGMA quick_check').get();

        var dbRecordedFires = 0;
        for (final id in targetIds) {
          final row = await repo.getById(id);
          if ((row?.lastTriggerUtc?.millisecondsSinceEpoch ?? 0) >= startEpochMs - 10000) {
            dbRecordedFires++;
          }
        }

        final after = await service.saveReminder(
          title: '吃VC_压测后保存成功',
          startLocal: fireLocal.add(const Duration(hours: 2)),
          rule: RecurrenceRule.daily(),
        );

        return <String, Object>{
          'integrity': integrity.map((r) => r.data.values.first.toString()).toList(),
          'quick': quick.map((r) => r.data.values.first.toString()).toList(),
          'firedCount': everFiredIds.length,
          'dbRecordedFires': dbRecordedFires,
          'dbOps': dbOps,
          'syncOps': syncOps,
          'headlessTriggers': headlessTriggers,
          'rounds': round,
          'afterId': after.reminder.id,
          'afterSavedTitle': (await repo.getById(after.reminder.id))?.title ?? '',
        };
      });

      final stats = result!;
      debugPrint('压测结果统计: $stats');

      expect(stats['integrity'], everyElement('ok'));
      expect(stats['quick'], everyElement('ok'));
      expect(stats['firedCount'], greaterThanOrEqualTo(6), reason: '原生触发次数不足，未形成真实碰撞');
      expect(stats['dbRecordedFires'], greaterThanOrEqualTo(4), reason: '原生触发结果未正确合入 SQLite 记录');
      expect(stats['dbOps'], greaterThan(200), reason: '并发数据库写操作次数不足');
      expect(stats['headlessTriggers'], greaterThan(10), reason: '后台同步 Job 触发次数不足');
      expect(stats['afterId'], greaterThan(0));
      expect(stats['afterSavedTitle'], '吃VC_压测后保存成功');

      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pump();
      expect(find.text('吃VC_压测后保存成功'), findsWidgets);

      await tester.runAsync(() async {
        final allAfter = await repo.getAll();
        for (final Reminder r in allAfter) {
          await service.deleteReminder(r.id);
        }
      });
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
