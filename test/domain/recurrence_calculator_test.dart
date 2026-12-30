import 'package:flutter_test/flutter_test.dart';
import 'package:reminder/domain/recurrence_calculator.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';

Reminder _reminder(
  RecurrenceRule rule, {
  DateTime? start,
  String title = '测试提醒',
}) {
  final startLocal = start ?? wallDateTime(2026, 1, 5, 8, 0);
  return Reminder(
    title: title,
    startLocal: startLocal,
    rule: rule,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );
}

void main() {
  const calculator = RecurrenceCalculator();

  group('挂钟辅助函数与参考时间语义', () {
    test('wallDateTime 与 asWallDate 只保留分钟精度挂钟字段', () {
      expect(wallDateTime(2026, 3, 8, 2, 30), DateTime.utc(2026, 3, 8, 2, 30));
      expect(
        asWallDate(DateTime.utc(2026, 3, 8, 10, 20, 59, 999)),
        DateTime.utc(2026, 3, 8, 10, 20),
      );
      expect(
        asWallDate(DateTime(2026, 3, 8, 6, 7, 30)),
        DateTime.utc(2026, 3, 8, 6, 7),
      );
    });

    test('reference 为 UTC 或 local 都直接取年月日时分，不做时区转换', () {
      final reminder = _reminder(
        RecurrenceRule.daily(),
        start: wallDateTime(2026, 1, 1, 8, 0),
      );
      final fromUtc = calculator.nextLocalAfter(
        reminder,
        DateTime.utc(2026, 1, 1, 7, 0),
      );
      final fromLocal = calculator.nextLocalAfter(
        reminder,
        DateTime(2026, 1, 1, 7, 0),
      );
      expect(fromUtc, wallDateTime(2026, 1, 1, 8, 0));
      expect(fromLocal, fromUtc);
      expect(fromUtc!.isUtc, isTrue);
    });

    test('reference 恰等于触发时间或带秒数都不返回当前分钟', () {
      final reminder = _reminder(
        RecurrenceRule.daily(),
        start: wallDateTime(2026, 1, 1, 10, 0),
      );
      expect(
        calculator.nextLocalAfter(reminder, wallDateTime(2026, 1, 1, 10, 0)),
        wallDateTime(2026, 1, 2, 10, 0),
      );
      expect(
        calculator.nextLocalAfter(
          reminder,
          DateTime.utc(2026, 1, 1, 10, 0, 0, 1),
        ),
        wallDateTime(2026, 1, 2, 10, 0),
      );
      expect(
        calculator.nextLocalAfter(
          reminder,
          DateTime.utc(2026, 1, 1, 9, 59, 30),
        ),
        wallDateTime(2026, 1, 1, 10, 0),
      );

      final sameMinuteWeekly = _reminder(
        RecurrenceRule.weekly(weekdays: const <int>[1, 2]),
        start: wallDateTime(2026, 1, 5, 10, 0), // 周一
      );
      expect(
        calculator.nextLocalAfter(
          sameMinuteWeekly,
          DateTime.utc(2026, 1, 5, 10, 0, 30),
        ),
        wallDateTime(2026, 1, 6, 10, 0), // 周二，而不是周一 10:00
      );
    });
  });

  group('once', () {
    test('未来、当前、过去参考时间', () {
      final reminder = _reminder(
        RecurrenceRule.once(),
        start: wallDateTime(2026, 6, 10, 15, 30),
      );
      expect(
        calculator.nextLocalAfter(reminder, wallDateTime(2026, 6, 1, 0, 0)),
        wallDateTime(2026, 6, 10, 15, 30),
      );
      expect(
        calculator.nextLocalAfter(reminder, wallDateTime(2026, 6, 10, 15, 30)),
        isNull,
      );
      expect(
        calculator.nextLocalAfter(
          reminder,
          DateTime.utc(2026, 6, 10, 15, 30, 1),
        ),
        isNull,
      );
      expect(
        calculator.nextLocalAfter(reminder, wallDateTime(2026, 6, 10, 15, 31)),
        isNull,
      );
      expect(
        calculator.nextLocalAfter(reminder, wallDateTime(2026, 6, 11, 0, 0)),
        isNull,
      );
    });

    test('结束日期早于开始日期时无效', () {
      final reminder = _reminder(
        RecurrenceRule.once(endLocalDate: wallDateTime(2026, 6, 9)),
        start: wallDateTime(2026, 6, 10, 15, 30),
      );
      expect(
        calculator.nextLocalAfter(reminder, wallDateTime(2026, 1, 1)),
        isNull,
      );
    });
  });

  group('daily', () {
    test('每天与每 2 天以 startLocal 为锚点', () {
      final daily = _reminder(
        RecurrenceRule.daily(),
        start: wallDateTime(2026, 1, 1, 8, 30),
      );
      expect(
        calculator.nextLocalAfter(daily, wallDateTime(2026, 1, 10, 12, 0)),
        wallDateTime(2026, 1, 11, 8, 30),
      );

      final everyTwoDays = _reminder(
        RecurrenceRule.daily(interval: 2),
        start: wallDateTime(2026, 1, 1, 8, 30),
      );
      expect(
        calculator.nextLocalAfter(everyTwoDays, wallDateTime(2026, 1, 2, 7, 0)),
        wallDateTime(2026, 1, 3, 8, 30),
      );
      expect(
        calculator.nextLocalAfter(
          everyTwoDays,
          wallDateTime(2026, 1, 3, 8, 30),
        ),
        wallDateTime(2026, 1, 5, 8, 30),
      );
    });

    test('跨月且上次延迟触发后仍按 startLocal 锚点不漂移', () {
      final reminder = _reminder(
        RecurrenceRule.daily(interval: 2),
        start: wallDateTime(2026, 1, 30, 7, 15), // 奇数日锚点
      );
      // 2 月 2 日实际延迟到 12:30 才处理，下一次仍应是锚点序列中的 2 月 3 日 07:15。
      expect(
        calculator.nextLocalAfter(reminder, wallDateTime(2026, 2, 2, 12, 30)),
        wallDateTime(2026, 2, 3, 7, 15),
      );
      final occurrences = calculator.nextLocalOccurrences(
        reminder,
        wallDateTime(2026, 2, 2, 12, 30),
        4,
      );
      expect(occurrences, <DateTime>[
        wallDateTime(2026, 2, 3, 7, 15),
        wallDateTime(2026, 2, 5, 7, 15),
        wallDateTime(2026, 2, 7, 7, 15),
        wallDateTime(2026, 2, 9, 7, 15),
      ]);
    });
  });

  group('weekly', () {
    test('单天与多天，结果严格递增且 weekday 匹配', () {
      final mondayOnly = _reminder(
        RecurrenceRule.weekly(weekdays: const <int>[1]),
        start: wallDateTime(2026, 1, 5, 9, 0), // 周一
      );
      expect(
        calculator.nextLocalAfter(mondayOnly, wallDateTime(2026, 1, 5, 8, 0)),
        wallDateTime(2026, 1, 5, 9, 0),
      );
      expect(
        calculator.nextLocalAfter(mondayOnly, wallDateTime(2026, 1, 5, 9, 0)),
        wallDateTime(2026, 1, 12, 9, 0),
      );

      final mwf = _reminder(
        RecurrenceRule.weekly(weekdays: const <int>[5, 3, 1, 3]),
        start: wallDateTime(2026, 1, 5, 7, 45),
      );
      final occurrences = calculator.nextLocalOccurrences(
        mwf,
        wallDateTime(2026, 1, 5, 7, 45),
        6,
      );
      expect(occurrences, <DateTime>[
        wallDateTime(2026, 1, 7, 7, 45),
        wallDateTime(2026, 1, 9, 7, 45),
        wallDateTime(2026, 1, 12, 7, 45),
        wallDateTime(2026, 1, 14, 7, 45),
        wallDateTime(2026, 1, 16, 7, 45),
        wallDateTime(2026, 1, 19, 7, 45),
      ]);
      for (final date in occurrences) {
        expect(<int>{1, 3, 5}, contains(date.weekday));
      }
    });

    test('每 2 周以周一自然周为锚点，跨月与跨 1 月 1 日', () {
      // 2025-12-26 是周五，所在周周一为 2025-12-22；有效周偏移 0、2、4...
      final crossYear = _reminder(
        RecurrenceRule.weekly(interval: 2, weekdays: const <int>[1, 5]),
        start: wallDateTime(2025, 12, 26, 10, 0),
      );
      final acrossYearList = calculator.nextLocalOccurrences(
        crossYear,
        wallDateTime(2025, 12, 26, 10, 0),
        5,
      );
      expect(acrossYearList, <DateTime>[
        wallDateTime(2026, 1, 5, 10, 0), // 偏移第 2 周周一（跳过第 1 周）
        wallDateTime(2026, 1, 9, 10, 0),
        wallDateTime(2026, 1, 19, 10, 0), // 偏移第 4 周
        wallDateTime(2026, 1, 23, 10, 0),
        wallDateTime(2026, 2, 2, 10, 0), // 偏移第 6 周，跨月
      ]);

      final crossMonth = _reminder(
        RecurrenceRule.weekly(interval: 2, weekdays: const <int>[1, 5]),
        start: wallDateTime(2026, 1, 30, 10, 0), // 周五，锚点周一 1 月 26 日
      );
      expect(
        calculator.nextLocalOccurrences(
          crossMonth,
          wallDateTime(2026, 1, 30, 10, 0),
          3,
        ),
        <DateTime>[
          wallDateTime(2026, 2, 9, 10, 0),
          wallDateTime(2026, 2, 13, 10, 0),
          wallDateTime(2026, 2, 23, 10, 0),
        ],
      );
    });

    test('startLocal 在周五选周一时锚点周过去周一不触发', () {
      final weekly1 = _reminder(
        RecurrenceRule.weekly(weekdays: const <int>[1]),
        start: wallDateTime(2026, 1, 9, 9, 0), // 周五
      );
      expect(
        calculator.nextLocalAfter(weekly1, wallDateTime(2026, 1, 8, 0, 0)),
        wallDateTime(2026, 1, 12, 9, 0), // 下一周周一，而非 1 月 5 日
      );

      final weekly2 = _reminder(
        RecurrenceRule.weekly(interval: 2, weekdays: const <int>[1]),
        start: wallDateTime(2026, 1, 9, 9, 0),
      );
      expect(
        calculator.nextLocalAfter(weekly2, wallDateTime(2026, 1, 8, 0, 0)),
        wallDateTime(2026, 1, 19, 9, 0), // 周偏移 % 2 == 0 的第 2 周
      );
    });

    test('weekdays 为空或全非法时不返回结果', () {
      final empty = _reminder(RecurrenceRule.weekly(weekdays: const <int>[]));
      expect(
        calculator.nextLocalAfter(empty, wallDateTime(2026, 1, 1)),
        isNull,
      );
      final invalid = _reminder(
        RecurrenceRule.weekly(weekdays: const <int>[0, 8]),
      );
      expect(
        calculator.nextLocalAfter(invalid, wallDateTime(2026, 1, 1)),
        isNull,
      );
    });
  });

  group('monthly', () {
    test('31 日遇到 30 天月和 2 月跳过且不顺延', () {
      final reminder = _reminder(
        RecurrenceRule.monthly(monthDay: 31),
        start: wallDateTime(2026, 1, 31, 8, 0),
      );
      expect(
        calculator.nextLocalOccurrences(
          reminder,
          wallDateTime(2026, 1, 31, 8, 0),
          6,
        ),
        <DateTime>[
          wallDateTime(2026, 3, 31, 8, 0),
          wallDateTime(2026, 5, 31, 8, 0),
          wallDateTime(2026, 7, 31, 8, 0),
          wallDateTime(2026, 8, 31, 8, 0),
          wallDateTime(2026, 10, 31, 8, 0),
          wallDateTime(2026, 12, 31, 8, 0),
        ],
      );
      final febOccurrence = calculator.nextLocalAfter(
        reminder,
        wallDateTime(2026, 2, 1, 0, 0),
      );
      expect(febOccurrence, wallDateTime(2026, 3, 31, 8, 0));
    });

    test('每月最后一天适配大小月和闰年 2 月', () {
      final nonLeap = _reminder(
        RecurrenceRule.monthly(monthDay: 10, lastDayOfMonth: true),
        start: wallDateTime(2026, 1, 31, 22, 0),
      );
      expect(
        calculator.nextLocalOccurrences(
          nonLeap,
          wallDateTime(2026, 1, 31, 22, 0),
          4,
        ),
        <DateTime>[
          wallDateTime(2026, 2, 28, 22, 0),
          wallDateTime(2026, 3, 31, 22, 0),
          wallDateTime(2026, 4, 30, 22, 0),
          wallDateTime(2026, 5, 31, 22, 0),
        ],
      );

      final leap = _reminder(
        RecurrenceRule.monthly(lastDayOfMonth: true),
        start: wallDateTime(2028, 1, 31, 0, 15),
      );
      expect(
        calculator.nextLocalAfter(leap, wallDateTime(2028, 1, 31, 0, 15)),
        wallDateTime(2028, 2, 29, 0, 15),
      );
    });

    test('每 2 月保持月份奇偶锚点，跳过目标日不存在的月份', () {
      final reminder = _reminder(
        RecurrenceRule.monthly(interval: 2, monthDay: 31),
        start: wallDateTime(2026, 1, 31, 6, 0),
      );
      expect(
        calculator.nextLocalOccurrences(
          reminder,
          wallDateTime(2026, 1, 1, 0, 0),
          5,
        ),
        <DateTime>[
          wallDateTime(2026, 1, 31, 6, 0),
          wallDateTime(2026, 3, 31, 6, 0),
          wallDateTime(2026, 5, 31, 6, 0),
          wallDateTime(2026, 7, 31, 6, 0),
          wallDateTime(2027, 1, 31, 6, 0),
        ],
      );
    });

    test('候选月内日期早于 startLocal 时不触发该月', () {
      final reminder = _reminder(
        RecurrenceRule.monthly(monthDay: 10),
        start: wallDateTime(2026, 1, 20, 10, 0),
      );
      expect(
        calculator.nextLocalAfter(reminder, wallDateTime(2026, 1, 1, 0, 0)),
        wallDateTime(2026, 2, 10, 10, 0),
      );
      expect(
        calculator.nextLocalAfter(reminder, wallDateTime(2026, 2, 10, 10, 0)),
        wallDateTime(2026, 3, 10, 10, 0),
      );
    });

    test('非法 interval 或 monthDay 不返回结果', () {
      expect(
        calculator.nextLocalAfter(
          _reminder(RecurrenceRule.daily(interval: 0)),
          wallDateTime(2026, 1, 1),
        ),
        isNull,
      );
      expect(
        calculator.nextLocalAfter(
          _reminder(RecurrenceRule.monthly(monthDay: 32)),
          wallDateTime(2026, 1, 1),
        ),
        isNull,
      );
      expect(
        calculator.nextLocalAfter(
          _reminder(RecurrenceRule.monthly(monthDay: null)),
          wallDateTime(2026, 1, 1),
        ),
        isNull,
      );
    });
  });

  group('结束日期与连续计算', () {
    test('结束日期当天仍有效，次日无效', () {
      final reminder = _reminder(
        RecurrenceRule.daily(endLocalDate: DateTime(2026, 1, 10, 0, 1)),
        start: wallDateTime(2026, 1, 5, 9, 0),
      );
      expect(
        calculator.nextLocalAfter(reminder, wallDateTime(2026, 1, 9, 9, 0)),
        wallDateTime(2026, 1, 10, 9, 0),
      );
      expect(
        calculator.nextLocalAfter(reminder, wallDateTime(2026, 1, 10, 9, 0)),
        isNull,
      );
      expect(
        calculator.nextLocalOccurrences(
          reminder,
          wallDateTime(2026, 1, 4, 0, 0),
          100,
        ),
        hasLength(6),
      );
      expect(
        calculator.nextLocalOccurrences(
          reminder,
          wallDateTime(2026, 1, 11, 0, 0),
          100,
        ),
        isEmpty,
      );
    });

    test('无限周期连续计算 100 次严格递增、无重复、无漂移', () {
      final daily = _reminder(
        RecurrenceRule.daily(interval: 3),
        start: wallDateTime(2026, 1, 1, 7, 45),
      );
      final dailyList = calculator.nextLocalOccurrences(
        daily,
        wallDateTime(2025, 12, 31, 23, 59),
        100,
      );
      expect(dailyList, hasLength(100));
      for (var i = 0; i < 100; i++) {
        expect(
          dailyList[i],
          wallDateTime(2026, 1, 1, 7, 45).add(Duration(days: 3 * i)),
        );
        if (i > 0) {
          expect(dailyList[i].isAfter(dailyList[i - 1]), isTrue);
        }
      }

      final weekly = _reminder(
        RecurrenceRule.weekly(interval: 2, weekdays: const <int>[2, 4, 6]),
        start: wallDateTime(2025, 12, 30, 12, 10),
      );
      final weeklyList = calculator.nextLocalOccurrences(
        weekly,
        wallDateTime(2025, 12, 1, 0, 0),
        100,
      );
      expect(weeklyList, hasLength(100));
      final anchorMonday = wallDateTime(2025, 12, 29); // 2025-12-30 所在周周一
      expect(weeklyList.toSet(), hasLength(100));
      for (var i = 0; i < weeklyList.length; i++) {
        final item = weeklyList[i];
        expect(<int>[2, 4, 6], contains(item.weekday));
        expect(item.hour, 12);
        expect(item.minute, 10);
        final mondayOfItem = DateTime.utc(
          item.year,
          item.month,
          item.day,
        ).subtract(Duration(days: item.weekday - 1));
        final weekIndex = mondayOfItem.difference(anchorMonday).inDays ~/ 7;
        expect(weekIndex, greaterThanOrEqualTo(0));
        expect(weekIndex % 2, 0);
        if (i > 0) {
          expect(item.isAfter(weeklyList[i - 1]), isTrue);
        }
      }

      final monthly = _reminder(
        RecurrenceRule.monthly(monthDay: 31),
        start: wallDateTime(2026, 1, 31, 18, 20),
      );
      final monthlyList = calculator.nextLocalOccurrences(
        monthly,
        wallDateTime(2026, 1, 1),
        100,
      );
      expect(monthlyList, hasLength(100));
      for (var i = 0; i < monthlyList.length; i++) {
        expect(monthlyList[i].day, 31);
        expect(monthlyList[i].hour, 18);
        expect(monthlyList[i].minute, 20);
        if (i > 0) {
          expect(monthlyList[i].isAfter(monthlyList[i - 1]), isTrue);
        }
      }
    });

    test('有限结束不足 100 次时及时返回，不死循环', () {
      final weekly = _reminder(
        RecurrenceRule.weekly(endLocalDate: wallDateTime(2026, 2, 1)),
        start: wallDateTime(2026, 1, 5, 9, 0),
      );
      final result = calculator.nextLocalOccurrences(
        weekly,
        wallDateTime(2026, 1, 1),
        100,
      );
      expect(result, <DateTime>[
        wallDateTime(2026, 1, 5, 9, 0),
        wallDateTime(2026, 1, 12, 9, 0),
        wallDateTime(2026, 1, 19, 9, 0),
        wallDateTime(2026, 1, 26, 9, 0),
      ]);

      final hugeInterval = _reminder(
        RecurrenceRule.daily(interval: 1000000),
        start: wallDateTime(2026, 1, 5, 8, 0),
      );
      final sw = Stopwatch()..start();
      expect(
        calculator.nextLocalAfter(hugeInterval, wallDateTime(2026, 2, 1)),
        isNull,
      );
      expect(sw.elapsedMilliseconds, lessThan(1000));
    });

    test('reference 晚于 startLocal 数十年时直接从 reference 附近推算', () {
      final reminder = _reminder(
        RecurrenceRule.monthly(monthDay: 15),
        start: wallDateTime(2000, 1, 15, 8, 0),
      );
      expect(
        calculator.nextLocalAfter(reminder, wallDateTime(2126, 7, 20, 9, 0)),
        wallDateTime(2126, 8, 15, 8, 0),
      );
    });
  });

  group('RecurrenceCalculator.validate', () {
    test('标题空白报错指定中文文案', () {
      final reminder = _reminder(
        RecurrenceRule.daily(),
        start: wallDateTime(2026, 1, 2, 8, 0),
        title: '   ',
      );
      final errors = calculator.validate(
        reminder,
        wallDateTime(2026, 1, 1, 8, 0),
      );
      expect(errors, contains('标题不能为空'));
    });

    test('一次性提醒必须严格晚于 nowLocal', () {
      final future = _reminder(
        RecurrenceRule.once(),
        start: wallDateTime(2026, 1, 1, 8, 1),
      );
      expect(
        calculator.validate(future, wallDateTime(2026, 1, 1, 8, 0)),
        isEmpty,
      );

      final current = _reminder(
        RecurrenceRule.once(),
        start: wallDateTime(2026, 1, 1, 8, 0),
      );
      expect(
        calculator.validate(current, wallDateTime(2026, 1, 1, 8, 0)),
        contains('一次性提醒时间必须晚于当前时间'),
      );

      final past = _reminder(
        RecurrenceRule.once(),
        start: wallDateTime(2026, 1, 1, 7, 59),
      );
      expect(
        calculator.validate(past, wallDateTime(2026, 1, 1, 8, 0)),
        contains('一次性提醒时间必须晚于当前时间'),
      );
    });

    test('周期配置在结束条件内无法产生未来提醒时报指定文案', () {
      final ended = _reminder(
        RecurrenceRule.daily(endLocalDate: wallDateTime(2026, 1, 1)),
        start: wallDateTime(2026, 1, 1, 8, 0),
      );
      expect(
        calculator.validate(ended, wallDateTime(2026, 1, 2, 8, 0)),
        contains('未来没有可提醒的时间'),
      );

      final combined = _reminder(
        RecurrenceRule.weekly(
          interval: 0,
          weekdays: const <int>[],
          endLocalDate: wallDateTime(2025, 12, 31),
        ),
        start: wallDateTime(2026, 1, 1, 8, 0),
        title: ' ',
      );
      final errors = calculator.validate(
        combined,
        wallDateTime(2026, 1, 2, 8, 0),
      );
      expect(errors, contains('标题不能为空'));
      expect(errors, contains('未来没有可提醒的时间'));
      expect(errors.length, greaterThanOrEqualTo(3));
    });
  });
}
