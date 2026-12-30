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
    test('未开始实例提前勾选后保持已跳过状态直到窗口中点再切换到下一实例', () {
      final r = reminderAt(
        DateTime.utc(2026, 12, 29, 10),
        RecurrenceRule.daily(),
        nextTriggerUtc: DateTime.utc(2026, 12, 29, 10),
      );
      final initial = computeCycleState(
        r,
        DateTime.utc(2026, 12, 29, 1),
        location,
        const {},
      );
      expect(initial.status, CycleStatus.upcoming);
      expect(initial.isChecked, isFalse);

      final afterCheck = computeCycleState(
        r.copyWith(nextTriggerUtc: DateTime.utc(2026, 12, 30, 10)),
        DateTime.utc(2026, 12, 29, 1),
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

      // 相邻网格点 10:00 与次日 10:00 的中点是 22:00，到达后才推进窗口。
      final afterWindowBoundary = computeCycleState(
        r.copyWith(nextTriggerUtc: DateTime.utc(2026, 12, 30, 10)),
        DateTime.utc(2026, 12, 29, 22),
        location,
        {'2026-12-29'},
      );
      expect(afterWindowBoundary.status, CycleStatus.upcoming);
      expect(afterWindowBoundary.isChecked, isFalse);
      expect(afterWindowBoundary.scheduledUtc, DateTime.utc(2026, 12, 30, 10));
    });

    test('跨零点确认后保持当前实例与已完成勾选，过窗口中点再推进，未确认也自动翻篇', () {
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

      // 窗口中点（次日 11:00）之后推进到下一实例；旧实例未确认也自动翻篇。
      final nextCycleStarted = computeCycleState(
        r,
        DateTime.utc(2026, 12, 30, 12),
        location,
        const {},
      );
      expect(nextCycleStarted.status, CycleStatus.upcoming);
      expect(nextCycleStarted.instanceDateKey, '2026-12-30');
      expect(nextCycleStarted.isChecked, isFalse);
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
