import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reminder/application/schedule_planner.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  late tz.Location location;

  setUpAll(() {
    final data = File('assets/timezone_data.tzf').readAsBytesSync();
    tz.initializeDatabase(data);
    location = tz.getLocation('Asia/Shanghai');
  });

  Reminder onceAt(DateTime startWall) {
    final now = DateTime.now().toUtc();
    return Reminder(
      title: '边界测试',
      startLocal: startWall,
      rule: RecurrenceRule.once(),
      createdAt: now,
      updatedAt: now,
    );
  }

  test('一次性提醒未来时间正常计划，超过 30 秒的旧时间不补', () {
    final nowUtc = DateTime.utc(2026, 12, 29, 2, 0, 0);
    // 上海 10:05 = UTC 02:05。
    final future = computeSchedulePlan(
      onceAt(DateTime.utc(2026, 12, 29, 10, 5)),
      nowUtc,
      location,
    );
    expect(future.instantsUtc, hasLength(1));
    expect(future.instantsUtc.single, DateTime.utc(2026, 12, 29, 2, 5, 0));

    final tooOld = computeSchedulePlan(
      onceAt(DateTime.utc(2026, 12, 29, 9, 59, 0)),
      nowUtc,
      location,
    );
    expect(tooOld.instantsUtc, isEmpty);
  });

  test('一次性提醒刚过去 5 秒处于立即投递宽限期时仍返回该触发计划而非取消', () {
    final nowUtc = DateTime.utc(2026, 12, 29, 2, 0, 5);
    final plan = computeSchedulePlan(
      onceAt(DateTime.utc(2026, 12, 29, 10, 0, 0)),
      nowUtc,
      location,
    );
    expect(plan.instantsUtc, <DateTime>[DateTime.utc(2026, 12, 29, 2, 0, 0)]);
    expect(plan.exhaustive, isTrue);
  });

  test('周期规则不受一次性宽限影响，始终返回下一次未来时间', () {
    final nowUtc = DateTime.utc(2026, 12, 29, 2, 0, 5);
    final daily = Reminder(
      title: '每日',
      startLocal: DateTime.utc(2026, 12, 29, 10, 0, 0),
      rule: RecurrenceRule.daily(),
      createdAt: nowUtc,
      updatedAt: nowUtc,
    );
    final plan = computeSchedulePlan(daily, nowUtc, location);
    expect(plan.instantsUtc.first, DateTime.utc(2026, 12, 30, 2, 0, 0));
  });
}
