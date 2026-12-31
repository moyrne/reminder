import 'package:flutter_test/flutter_test.dart';
import 'package:reminder/domain/cycle_state.dart';
import 'package:reminder/domain/recurrence_calculator.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  const calculator = RecurrenceCalculator();
  final location = tz.UTC;

  Reminder reminderAt(
    DateTime startWall,
    RecurrenceRule rule, {
    DateTime? nextTriggerUtc,
    bool enabled = true,
    int id = 1,
  }) {
    return Reminder(
      id: id,
      title: '测试',
      startLocal: startWall,
      rule: rule,
      enabled: enabled,
      nextTriggerUtc: nextTriggerUtc,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
  }

  group('previousLocalAtOrBefore', () {
    test('daily interval=2 按锚点网格回看，同一日期未到点回退上一周期', () {
      final r = reminderAt(
        DateTime.utc(2026, 12, 25, 10),
        RecurrenceRule.daily(interval: 2),
      );
      expect(
        calculator.previousLocalAtOrBefore(
          r,
          DateTime.utc(2026, 12, 29, 9, 59),
        ),
        DateTime.utc(2026, 12, 27, 10),
      );
      expect(
        calculator.previousLocalAtOrBefore(
          r,
          DateTime.utc(2026, 12, 29, 10, 0),
        ),
        DateTime.utc(2026, 12, 29, 10),
      );
      expect(
        calculator.previousLocalAtOrBefore(
          r,
          DateTime.utc(2026, 12, 25, 9, 59),
        ),
        isNull,
      );
    });

    test('weekly 与 monthly 网格回看遵守起点下界与 endLocalDate 上界', () {
      final weekly = reminderAt(
        DateTime.utc(2026, 12, 28, 9), // 周一
        RecurrenceRule.weekly(weekdays: const <int>[1, 5]),
      );
      expect(
        calculator.previousLocalAtOrBefore(
          weekly,
          DateTime.utc(2026, 12, 30, 12),
        ),
        DateTime.utc(2026, 12, 28, 9),
      );
      expect(
        calculator.previousLocalAtOrBefore(
          weekly,
          DateTime.utc(2026, 12, 28, 8),
        ),
        isNull,
      );

      final m = reminderAt(
        DateTime.utc(2026, 11, 30, 8),
        RecurrenceRule.monthly(monthDay: 30),
      );
      expect(
        calculator.previousLocalAtOrBefore(
          m,
          DateTime.utc(2026, 12, 30, 7, 59),
        ),
        DateTime.utc(2026, 11, 30, 8),
      );

      final ended = reminderAt(
        DateTime.utc(2026, 12, 1, 8),
        RecurrenceRule.daily(endLocalDate: DateTime.utc(2026, 12, 10)),
      );
      expect(
        calculator.previousLocalAtOrBefore(
          ended,
          DateTime.utc(2026, 12, 20, 9),
        ),
        DateTime.utc(2026, 12, 10, 8),
      );
    });
  });

  group('computeCycleState', () {
    test('未开始实例提前勾选后保持已跳过状态直到默认刷新时刻 04:00 再切换', () {
      final r = reminderAt(
        DateTime.utc(2026, 12, 28, 10),
        RecurrenceRule.daily(),
        nextTriggerUtc: DateTime.utc(2026, 12, 29, 10),
      );
      final initial = computeCycleState(
        r,
        DateTime.utc(2026, 12, 29, 6),
        location,
        const {},
      );
      expect(initial.status, CycleStatus.upcoming);
      expect(initial.isChecked, isFalse);
      expect(initial.scheduledUtc, DateTime.utc(2026, 12, 29, 10));

      final afterCheck = computeCycleState(
        r.copyWith(nextTriggerUtc: DateTime.utc(2026, 12, 30, 10)),
        DateTime.utc(2026, 12, 29, 6),
        location,
        {'2026-12-29'},
      );
      expect(afterCheck.status, CycleStatus.skippedUpcoming);
      expect(afterCheck.isChecked, isTrue);
      expect(afterCheck.scheduledUtc, DateTime.utc(2026, 12, 29, 10));
      expect(afterCheck.nextNotifyUtc, DateTime.utc(2026, 12, 30, 10));

      final afterTimePassed = computeCycleState(
        r.copyWith(nextTriggerUtc: DateTime.utc(2026, 12, 30, 10)),
        DateTime.utc(2026, 12, 29, 10),
        location,
        {'2026-12-29'},
      );
      expect(afterTimePassed.status, CycleStatus.completed);
      expect(afterTimePassed.isChecked, isTrue);
      expect(afterTimePassed.scheduledUtc, DateTime.utc(2026, 12, 29, 10));

      // 刷新前一分钟（次日 03:59）仍停留在当天 10:00 实例，到 04:00 才推进。
      final beforeRefresh = computeCycleState(
        r.copyWith(nextTriggerUtc: DateTime.utc(2026, 12, 30, 10)),
        DateTime.utc(2026, 12, 30, 3, 59),
        location,
        {'2026-12-29'},
      );
      expect(beforeRefresh.status, CycleStatus.completed);
      expect(beforeRefresh.scheduledUtc, DateTime.utc(2026, 12, 29, 10));

      final atRefresh = computeCycleState(
        r.copyWith(nextTriggerUtc: DateTime.utc(2026, 12, 30, 10)),
        DateTime.utc(2026, 12, 30, 4),
        location,
        {'2026-12-29'},
      );
      expect(atRefresh.status, CycleStatus.upcoming);
      expect(atRefresh.isChecked, isFalse);
      expect(atRefresh.scheduledUtc, DateTime.utc(2026, 12, 30, 10));
    });

    test('跨零点确认后保持当前实例与已完成勾选，过 04:00 再推进，未确认也自动翻篇', () {
      final r = reminderAt(
        DateTime.utc(2026, 12, 28, 23),
        RecurrenceRule.daily(),
      );
      final unconfirmed = computeCycleState(
        r,
        DateTime.utc(2026, 12, 30, 0, 30),
        location,
        const {},
      );
      expect(unconfirmed.status, CycleStatus.firedUnconfirmed);
      expect(unconfirmed.instanceDateKey, '2026-12-29');

      final confirmed = computeCycleState(
        r,
        DateTime.utc(2026, 12, 30, 0, 30),
        location,
        {'2026-12-29'},
      );
      expect(confirmed.status, CycleStatus.completed);
      expect(confirmed.instanceDateKey, '2026-12-29');
      expect(confirmed.isChecked, isTrue);
      expect(confirmed.scheduledUtc, unconfirmed.scheduledUtc);

      final stillBeforeRefresh = computeCycleState(
        r,
        DateTime.utc(2026, 12, 30, 3, 59),
        location,
        {'2026-12-29'},
      );
      expect(stillBeforeRefresh.instanceDateKey, '2026-12-29');
      expect(stillBeforeRefresh.isChecked, isTrue);

      final nextCycleStarted = computeCycleState(
        r,
        DateTime.utc(2026, 12, 30, 4),
        location,
        const {},
      );
      expect(nextCycleStarted.status, CycleStatus.upcoming);
      expect(nextCycleStarted.instanceDateKey, '2026-12-30');
      expect(nextCycleStarted.isChecked, isFalse);
    });

    test('上午 09:40 已完成实例在晚间 22:09 不提前翻篇，并支持自定义刷新时刻', () {
      final r = reminderAt(
        DateTime.utc(2026, 12, 29, 9, 40),
        RecurrenceRule.daily(),
      );
      final evening = computeCycleState(
        r,
        DateTime.utc(2026, 12, 30, 22, 9),
        location,
        {'2026-12-30'},
      );
      expect(evening.instanceDateKey, '2026-12-30');
      expect(evening.status, CycleStatus.completed);
      expect(evening.isChecked, isTrue);

      final midnightBefore = computeCycleState(
        r,
        DateTime.utc(2026, 12, 30, 23, 59),
        location,
        {'2026-12-30'},
        refreshMinutes: 0,
      );
      expect(midnightBefore.instanceDateKey, '2026-12-30');
      final midnightAt = computeCycleState(
        r,
        DateTime.utc(2026, 12, 31, 0),
        location,
        {'2026-12-30'},
        refreshMinutes: 0,
      );
      expect(midnightAt.instanceDateKey, '2026-12-31');
      expect(midnightAt.isChecked, isFalse);

      final customBefore = computeCycleState(
        r,
        DateTime.utc(2026, 12, 31, 5, 59),
        location,
        {'2026-12-30'},
        refreshMinutes: 6 * 60,
      );
      expect(customBefore.instanceDateKey, '2026-12-30');
      final customAt = computeCycleState(
        r,
        DateTime.utc(2026, 12, 31, 6),
        location,
        {'2026-12-30'},
        refreshMinutes: 6 * 60,
      );
      expect(customAt.instanceDateKey, '2026-12-31');
    });

    test('早于刷新时刻的提醒（02:00 配 04:00 刷新）触发后保留到刷新时刻', () {
      final r = reminderAt(
        DateTime.utc(2026, 12, 28, 2),
        RecurrenceRule.daily(),
      );
      final afterFire = computeCycleState(
        r,
        DateTime.utc(2026, 12, 30, 3),
        location,
        {'2026-12-30'},
      );
      expect(afterFire.instanceDateKey, '2026-12-30');
      expect(afterFire.status, CycleStatus.completed);

      final atRefresh = computeCycleState(
        r,
        DateTime.utc(2026, 12, 30, 4),
        location,
        {'2026-12-30'},
      );
      expect(atRefresh.instanceDateKey, '2026-12-31');
      expect(atRefresh.status, CycleStatus.upcoming);
    });
  });

  test('sortCycleItems 四组顺序与各组时间键正确', () {
    final now = DateTime.utc(2026, 12, 29, 12); // 12:00
    // 已提醒未确认两条：11:00 与 10:00（未勾）。
    final firedLate = reminderAt(
      DateTime.utc(2026, 12, 29, 11),
      RecurrenceRule.daily(),
      nextTriggerUtc: DateTime.utc(2026, 12, 30, 11),
      id: 1,
    );
    final firedEarly = reminderAt(
      DateTime.utc(2026, 12, 29, 10),
      RecurrenceRule.daily(),
      nextTriggerUtc: DateTime.utc(2026, 12, 30, 10),
      id: 2,
    );
    // 未开始两条：13:00 与 15:00。
    final upcomingLate = reminderAt(
      DateTime.utc(2026, 12, 29, 15),
      RecurrenceRule.daily(),
      nextTriggerUtc: DateTime.utc(2026, 12, 29, 15),
      id: 3,
    );
    final upcomingEarly = reminderAt(
      DateTime.utc(2026, 12, 29, 13),
      RecurrenceRule.daily(),
      nextTriggerUtc: DateTime.utc(2026, 12, 29, 13),
      id: 4,
    );
    // 已勾选跳过 12:30 实例（保持已勾），下一次通知在明天 12:30。
    final skipped = reminderAt(
      DateTime.utc(2026, 12, 29, 12, 30),
      RecurrenceRule.daily(),
      nextTriggerUtc: DateTime.utc(2026, 12, 30, 12, 30),
      id: 5,
    );
    final disabled = reminderAt(
      DateTime.utc(2026, 12, 28, 8),
      RecurrenceRule.daily(),
      enabled: false,
      id: 6,
    );

    final sorted = sortCycleItems(
      [disabled, skipped, upcomingLate, upcomingEarly, firedLate, firedEarly],
      {
        5: {'2026-12-29'},
      },
      nowUtc: now,
      location: location,
    );

    expect(sorted.map((e) => e.reminder.id).toList(), [2, 1, 4, 3, 5, 6]);
    expect(sorted[4].cycle.status, CycleStatus.skippedUpcoming);
    expect(sorted[5].cycle.status, CycleStatus.disabled);
  });
}
