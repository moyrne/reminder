import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reminder/domain/recurrence_calculator.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:reminder/domain/schedule_time_converter.dart';
import 'package:timezone/timezone.dart' as tz;

Reminder _reminder(RecurrenceRule rule, DateTime startLocal) {
  return Reminder(
    title: '时区测试',
    startLocal: startLocal,
    rule: rule,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );
}

void main() {
  late tz.Location newYork;

  setUpAll(() {
    // 与其他测试一致使用项目内置时区资产，不依赖 pub 缓存路径或具体包版本目录。
    final bytes = File('assets/timezone_data.tzf').readAsBytesSync();
    tz.initializeDatabase(bytes);
    newYork = tz.getLocation('America/New_York');
  });

  group('toZonedTime', () {
    test('普通时间按 location 挂钟构造并对应正确 UTC instant', () {
      final zoned = toZonedTime(wallDateTime(2026, 1, 15, 9, 30), newYork);
      expect(zoned.year, 2026);
      expect(zoned.month, 1);
      expect(zoned.day, 15);
      expect(zoned.hour, 9);
      expect(zoned.minute, 30);
      expect(zoned.timeZone.offset, const Duration(hours: -5));
      expect(
        zoned.millisecondsSinceEpoch,
        DateTime.utc(2026, 1, 15, 14, 30).millisecondsSinceEpoch,
      );
    });

    test('春季 DST 空洞 02:30 顺延到第一个有效时刻 03:00', () {
      final zoned = toZonedTime(wallDateTime(2026, 3, 8, 2, 30), newYork);
      expect(zoned.year, 2026);
      expect(zoned.month, 3);
      expect(zoned.day, 8);
      expect(zoned.hour, 3);
      expect(zoned.minute, 0);
      expect(zoned.timeZone.offset, const Duration(hours: -4));
      expect(
        zoned.millisecondsSinceEpoch,
        DateTime.utc(2026, 3, 8, 7, 0).millisecondsSinceEpoch,
      );

      final lateInGap = toZonedTime(wallDateTime(2026, 3, 8, 2, 59), newYork);
      expect(lateInGap.hour, 3);
      expect(lateInGap.minute, 0);
      expect(toZonedTime(wallDateTime(2026, 3, 8, 1, 30), newYork).hour, 1);
      expect(toZonedTime(wallDateTime(2026, 3, 8, 3, 15), newYork).minute, 15);
    });

    test('秋季 DST 重复时刻 01:30 自然只返回第一次', () {
      final zoned = toZonedTime(wallDateTime(2026, 11, 1, 1, 30), newYork);
      expect(zoned.hour, 1);
      expect(zoned.minute, 30);
      expect(zoned.day, 1);
      expect(zoned.timeZone.offset, const Duration(hours: -4));
      expect(
        zoned.millisecondsSinceEpoch,
        DateTime.utc(2026, 11, 1, 5, 30).millisecondsSinceEpoch,
      );
    });
  });

  group('nextTriggerAfter / nextTriggers', () {
    test('春季 DST 空洞顺延一次后，下一次回到原挂钟锚点 02:30', () {
      final reminder = _reminder(
        RecurrenceRule.daily(),
        wallDateTime(2026, 3, 7, 2, 30),
      );
      final results = nextTriggers(
        reminder,
        DateTime.utc(2026, 3, 7, 0, 0),
        newYork,
        4,
      );
      expect(results, hasLength(4));
      expect(results[0].day, 7);
      expect(results[0].hour, 2);
      expect(results[0].minute, 30);

      expect(results[1].day, 8);
      expect(results[1].hour, 3);
      expect(results[1].minute, 0);
      expect(
        results[1].millisecondsSinceEpoch,
        DateTime.utc(2026, 3, 8, 7, 0).millisecondsSinceEpoch,
      );

      expect(results[2].day, 9);
      expect(results[2].hour, 2);
      expect(results[2].minute, 30);
      expect(results[3].day, 10);
      expect(results[3].hour, 2);
      for (var i = 1; i < results.length; i++) {
        expect(results[i].isAfter(results[i - 1]), isTrue);
      }
    });

    test('春季 DST 顺延后的候选仍按原日历日期判断 endLocalDate', () {
      final reminder = _reminder(
        RecurrenceRule.daily(endLocalDate: wallDateTime(2026, 3, 8)),
        wallDateTime(2026, 3, 7, 2, 30),
      );
      final reference = tz.TZDateTime(newYork, 2026, 3, 7, 12, 0);
      final lastOne = nextTriggerAfter(reminder, reference, newYork);
      expect(lastOne, isNotNull);
      expect(lastOne!.day, 8);
      expect(lastOne.hour, 3);
      expect(lastOne.minute, 0);
      expect(nextTriggerAfter(reminder, lastOne, newYork), isNull);
    });

    test('秋季重复 01:30 只提醒一次，从第一次后查询不会同日再触发', () {
      final reminder = _reminder(
        RecurrenceRule.daily(),
        wallDateTime(2026, 10, 31, 1, 30),
      );
      final results = nextTriggers(
        reminder,
        DateTime.utc(2026, 10, 31, 0, 0),
        newYork,
        4,
      );
      expect(results, hasLength(4));
      expect(results[0].day, 31);
      expect(results[1].day, 1);
      expect(results[1].month, 11);
      expect(results[1].hour, 1);
      expect(results[1].minute, 30);
      expect(results[1].timeZone.offset, const Duration(hours: -4));
      expect(
        results[1].millisecondsSinceEpoch,
        DateTime.utc(2026, 11, 1, 5, 30).millisecondsSinceEpoch,
      );

      expect(results[2].day, 2);
      expect(results[2].hour, 1);
      expect(results[2].minute, 30);
      expect(results[2].timeZone.offset, const Duration(hours: -5));
      expect(results[2].difference(results[1]).inHours, 25);

      final fromFirstAgain = nextTriggerAfter(reminder, results[1], newYork);
      expect(fromFirstAgain, isNotNull);
      expect(fromFirstAgain, results[2]);

      // 即使参考时刻处于第二次重复区间（01:15 EST）内，也不重复触发同日 01:30。
      final secondPassReference = tz.TZDateTime.from(
        DateTime.utc(2026, 11, 1, 6, 15),
        newYork,
      );
      expect(secondPassReference.hour, 1);
      expect(secondPassReference.timeZone.offset, const Duration(hours: -5));
      final afterSecondPass = nextTriggerAfter(
        reminder,
        secondPassReference,
        newYork,
      );
      expect(afterSecondPass, isNotNull);
      expect(afterSecondPass!.day, 2);
      expect(afterSecondPass.hour, 1);
      expect(afterSecondPass.minute, 30);
    });

    test('严格晚于 reference 且 count<=0 或有限结束返回相应数量', () {
      final reminder = _reminder(
        RecurrenceRule.daily(endLocalDate: wallDateTime(2026, 6, 12)),
        wallDateTime(2026, 6, 10, 9, 0),
      );
      expect(nextTriggers(reminder, DateTime.utc(2026), newYork, 0), isEmpty);
      expect(nextTriggers(reminder, DateTime.utc(2026), newYork, -2), isEmpty);

      final results = nextTriggers(
        reminder,
        DateTime.utc(2026, 6, 9),
        newYork,
        10,
      );
      expect(results, hasLength(3)); // 6/10、6/11、6/12，含结束日期当天
      expect(results.last.day, 12);
      expect(nextTriggerAfter(reminder, results.last, newYork), isNull);
    });

    test('nextLocalOccurrences 对带负时区偏移的 reference 仍按挂钟字段推进', () {
      const calculator = RecurrenceCalculator();
      final reminder = _reminder(
        RecurrenceRule.daily(),
        wallDateTime(2026, 1, 5, 10, 0),
      );
      final reference = tz.TZDateTime(newYork, 2026, 1, 5, 9, 50);
      final occurrences = calculator.nextLocalOccurrences(
        reminder,
        reference,
        2,
      );
      expect(occurrences, <DateTime>[
        wallDateTime(2026, 1, 5, 10, 0),
        wallDateTime(2026, 1, 6, 10, 0),
      ]);
    });
  });
}
