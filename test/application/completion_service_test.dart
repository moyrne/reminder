import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reminder/application/native_schedule_sync.dart';
import 'package:reminder/application/reminder_service.dart';
import 'package:reminder/application/settings_service.dart';
import 'package:reminder/data/completion_repository.dart';
import 'package:reminder/data/database.dart';
import 'package:reminder/data/reminder_repository.dart';
import 'package:reminder/domain/completion_record.dart';
import 'package:reminder/domain/cycle_state.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:timezone/timezone.dart' as tz;

import '../support/test_doubles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late tz.Location location;
  setUpAll(() {
    final data = File('assets/timezone_data.tzf').readAsBytesSync();
    tz.initializeDatabase(data);
    location = tz.getLocation('Asia/Shanghai');
  });

  late AppDatabase db;
  late ReminderService service;
  late FakeReminderScheduler scheduler;
  late DateTime currentNowUtc;

  setUp(() {
    // 上海本地时间 2026-12-29（周二）08:00。
    currentNowUtc = DateTime.utc(2026, 12, 29, 0, 0);
    db = AppDatabase.memory();
    scheduler = FakeReminderScheduler(canExact: true);
    service = ReminderService(
      repository: ReminderRepository(db),
      completionRepository: CompletionRepository(db),
      scheduler: scheduler,
      notificationPermissions: FakeNotificationGateway(),
      location: location,
      settingsProvider: () => const AppSettings(),
      now: () => currentNowUtc,
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('周期提醒当前周期未开始：勾选后跳过本次通知，前台与后台同步都不加回，取消勾选恢复', () async {
    final created = await service.saveReminder(
      title: '每日喝水',
      startLocal: DateTime.utc(2026, 12, 29, 10, 0),
      rule: RecurrenceRule.daily(),
    );
    final r = created.reminder;
    final id = r.id;
    expect(r.nextTriggerUtc, DateTime.utc(2026, 12, 29, 2, 0));

    final msg = await service.setCurrentCycleCompleted(r, true);
    expect(msg, isNotNull);
    expect(msg, contains('已取消本次通知'));

    final after = (await service.repository.getById(id))!;
    expect(after.enabled, isTrue, reason: '周期提醒当前周期完成后仍保持启用状态');
    expect(
      after.nextTriggerUtc,
      DateTime.utc(2026, 12, 30, 2, 0),
      reason: '下一次触发为固定网格上的明天 10:00',
    );
    final firstNative = scheduler.scheduled[id]!.triggerInstantsUtc.first;
    expect(firstNative, DateTime.utc(2026, 12, 30, 2, 0));
    expect(
      scheduler.scheduled[id]!.triggerInstantsUtc.every((t) {
        final z = tz.TZDateTime.from(t, location);
        return formatLocalDateKey(DateTime.utc(z.year, z.month, z.day)) !=
            '2026-12-29';
      }),
      isTrue,
      reason: '未来队列里不再包含今天 2026-12-29 的任何触发',
    );

    // 记录生成且同日重复勾选幂等。
    await service.setCurrentCycleCompleted(after, true);
    final completions = await service.completionRepository
        .getCompletionsForDate('2026-12-29');
    expect(completions, hasLength(1));
    expect(completions.single.titleSnapshot, '每日喝水');

    // 前台全量同步与后台纯镜像同步都不得把今天闹钟加回。
    await service.synchronizeAll();
    expect(
      (await service.repository.getById(id))!.nextTriggerUtc,
      DateTime.utc(2026, 12, 30, 2, 0),
    );
    await synchronizeNativeSchedulesFromMirror(
      scheduler: scheduler,
      location: location,
      settings: const AppSettings(),
      now: () => currentNowUtc,
    );
    expect(
      scheduler.scheduled[id]!.triggerInstantsUtc.first,
      DateTime.utc(2026, 12, 30, 2, 0),
      reason: '后台镜像同步也必须排除今天已完成的日期',
    );
    expect(
      (scheduler.rulesMirror[id]!['excludedLocalDates'] as List).cast<String>(),
      contains('2026-12-29'),
    );

    // 取消勾选恢复本次 10:00 触发。
    await service.setCurrentCycleCompleted(after, false);
    expect(
      (await service.repository.getById(id))!.nextTriggerUtc,
      DateTime.utc(2026, 12, 29, 2, 0),
    );
    expect(
      await service.completionRepository.getCompletionsForDate('2026-12-29'),
      isEmpty,
    );
  });

  test('一次性提醒勾选后取消本次闹钟但保留启用标记，取消勾选在时间未过时恢复、已过时提示', () async {
    final created = await service.saveReminder(
      title: '吃VC',
      startLocal: DateTime.utc(2026, 12, 29, 12, 30),
      rule: RecurrenceRule.once(),
    );
    final id = created.reminder.id;

    await service.setCurrentCycleCompleted(created.reminder, true);
    final after = (await service.repository.getById(id))!;
    expect(after.enabled, isTrue, reason: '勾选完成与手动停用分开，保留 enabled 以便无损恢复');
    expect(after.nextTriggerUtc, isNull);
    expect(
      scheduler.scheduled[id]?.triggerInstantsUtc ?? const <DateTime>[],
      isEmpty,
    );

    // 原时间 12:30 仍未到（当前 08:00），取消勾选恢复启用。
    await service.setCurrentCycleCompleted(after, false);
    expect((await service.repository.getById(id))!.enabled, isTrue);
    expect(
      (await service.repository.getById(id))!.nextTriggerUtc,
      DateTime.utc(2026, 12, 29, 4, 30),
    );

    // 重新勾选并推进时间超过原时间与宽限窗口后取消勾选：不自动重开已过期一次性提醒。
    await service.setCurrentCycleCompleted(after, true);
    currentNowUtc = DateTime.utc(2026, 12, 29, 6, 0); // 上海 14:00
    final message = await service.setCurrentCycleCompleted(after, false);
    expect(message, isNotNull);
    expect(message, contains('原提醒时间已过'));
    expect((await service.repository.getById(id))!.enabled, isFalse);
    expect(
      await service.completionRepository.getCompletionsForDate('2026-12-29'),
      isEmpty,
    );
  });

  test('删除提醒后历史完成记录保留，日历撤销可恢复仍存在的提醒并删除记录', () async {
    final created = await service.saveReminder(
      title: '读书',
      startLocal: DateTime.utc(2026, 12, 29, 20, 0),
      rule: RecurrenceRule.daily(),
    );
    final id = created.reminder.id;
    final cRepo = service.completionRepository;

    // 补写昨天与今天两条完成记录（含快照）。
    await cRepo.markCompleted(
      reminder: created.reminder,
      localDate: '2026-12-28',
      completedAtUtc: DateTime.utc(2026, 12, 28, 12, 0),
    );
    await service.setCurrentCycleCompleted(created.reminder, true);

    // 原提醒删除后历史记录仍在。
    await service.deleteReminder(id);
    expect(await service.repository.getById(id), isNull);
    await Future<void>.delayed(Duration.zero);
    final monthRecords = await cRepo.watchCompletionsForMonth(2026, 12).first;
    expect(monthRecords, hasLength(2));
    expect(monthRecords.map((m) => m.titleSnapshot).toSet(), {'读书'});

    // 另建提醒，勾选后通过撤销恢复排程。
    final again = await service.saveReminder(
      title: '跑步',
      startLocal: DateTime.utc(2026, 12, 29, 19, 0),
      rule: RecurrenceRule.daily(),
    );
    await service.setCurrentCycleCompleted(again.reminder, true);
    final recList = await cRepo.getCompletionsForDate('2026-12-29');
    final rec = recList.singleWhere((r) => r.reminderId == again.reminder.id);

    await service.undoCompletionRecord(rec);
    expect(await service.repository.getById(again.reminder.id), isNotNull);
    final afterUndo = await cRepo.getCompletionsForDate('2026-12-29');
    expect(afterUndo.where((r) => r.reminderId == again.reminder.id), isEmpty);
    expect(
      (await service.repository.getById(again.reminder.id))!.nextTriggerUtc,
      DateTime.utc(2026, 12, 29, 11, 0),
    );
  });

  test('每 2 天一次触发日 09:00 勾选：跳过今天 10:00，下一次在原网格 +2 天的 10:00，取消勾选恢复', () async {
    // 上海 2026-12-29 09:00。
    currentNowUtc = DateTime.utc(2026, 12, 29, 1, 0);
    final created = await service.saveReminder(
      title: '隔天吃药',
      startLocal: DateTime.utc(2026, 12, 29, 10, 0),
      rule: RecurrenceRule.daily(interval: 2),
    );
    final r = created.reminder;
    expect(r.nextTriggerUtc, DateTime.utc(2026, 12, 29, 2, 0));

    final msg = await service.setCurrentCycleCompleted(r, true);
    expect(msg, contains('已取消本次通知'));
    final after = (await service.repository.getById(r.id))!;
    expect(after.nextTriggerUtc, DateTime.utc(2026, 12, 31, 2, 0));
    expect(
      scheduler.scheduled[r.id]!.triggerInstantsUtc.first,
      DateTime.utc(2026, 12, 31, 2, 0),
    );
    expect(
      scheduler.scheduled[r.id]!.triggerInstantsUtc.every(
        (t) => t != DateTime.utc(2026, 12, 30, 2, 0),
      ),
      isTrue,
      reason: '非周期网格日不会被额外插入提醒',
    );

    await service.synchronizeAll();
    expect(
      (await service.repository.getById(r.id))!.nextTriggerUtc,
      DateTime.utc(2026, 12, 31, 2, 0),
    );

    await service.setCurrentCycleCompleted(after, false);
    expect(
      (await service.repository.getById(r.id))!.nextTriggerUtc,
      DateTime.utc(2026, 12, 29, 2, 0),
    );
  });

  test('跨零点确认昨晚 23:00 实例：完成记录记在实例日期，今晚 23:00 通知不受影响', () async {
    // 上海 2026-12-29 22:00 创建每天 23:00 提醒。
    currentNowUtc = DateTime.utc(2026, 12, 29, 14, 0);
    final created = await service.saveReminder(
      title: '晚间复盘',
      startLocal: DateTime.utc(2026, 12, 28, 23, 0),
      rule: RecurrenceRule.daily(),
    );
    final id = created.reminder.id;

    // 推进到 12-30 00:30（上海），昨晚 23:00 已触发未确认。
    currentNowUtc = DateTime.utc(2026, 12, 29, 16, 30);
    final beforeCheck = (await service.repository.getById(id))!;
    await service.setCurrentCycleCompleted(beforeCheck, true);

    final records = await service.completionRepository.getCompletionsForDate(
      '2026-12-29',
    );
    expect(records, hasLength(1), reason: '完成记录归属昨晚实例日期而非操作日期 12-30');
    expect(
      await service.completionRepository.getCompletionsForDate('2026-12-30'),
      isEmpty,
    );

    final after = (await service.repository.getById(id))!;
    expect(
      after.nextTriggerUtc,
      DateTime.utc(2026, 12, 30, 15, 0),
      reason: '下一次仍是今晚（12-30）23:00，不被昨晚实例的勾选取消',
    );
    expect(
      scheduler.scheduled[id]!.triggerInstantsUtc.first,
      DateTime.utc(2026, 12, 30, 15, 0),
    );

    // 确认后当前实例仍停留在刚完成的昨晚实例上，保持已勾选（不立刻换成下一实例）。
    final currentCycle = computeCycleState(
      after,
      currentNowUtc,
      location,
      const {'2026-12-29'},
    );
    expect(currentCycle.instanceDateKey, '2026-12-29');
    expect(currentCycle.isChecked, isTrue);

    // 直接取消当前勾选：仍是同一实例回到未勾选，昨晚记录删除且今晚通知不变。
    await service.setCurrentCycleCompleted(after, false);
    expect(
      await service.completionRepository.getCompletionsForDate('2026-12-29'),
      isEmpty,
    );
    expect(
      (await service.repository.getById(id))!.nextTriggerUtc,
      DateTime.utc(2026, 12, 30, 15, 0),
    );
  });

  test('已提醒后勾选当前实例：只写完成记录，下一周期通知时间不变', () async {
    final created = await service.saveReminder(
      title: '晨间阅读',
      startLocal: DateTime.utc(2026, 12, 29, 10, 0),
      rule: RecurrenceRule.daily(),
    );
    final id = created.reminder.id;
    // 上海 10:30，10:00 已响过。
    currentNowUtc = DateTime.utc(2026, 12, 29, 2, 30);

    final msg = await service.setCurrentCycleCompleted(created.reminder, true);
    expect(msg, contains('已确认'));
    final after = (await service.repository.getById(id))!;
    expect(after.nextTriggerUtc, DateTime.utc(2026, 12, 30, 2, 0));
    expect(
      await service.completionRepository.getCompletionsForDate('2026-12-29'),
      hasLength(1),
    );
  });
}
