import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';

void main() {
  group('RecurrenceRule.validate', () {
    test('默认与命名工厂构造出合法规则', () {
      expect(
        const RecurrenceRule(type: RecurrenceType.once).validate(),
        isEmpty,
      );
      expect(RecurrenceRule.once().validate(), isEmpty);
      expect(RecurrenceRule.daily().validate(), isEmpty);
      expect(RecurrenceRule.weekly().validate(), isEmpty);
      expect(RecurrenceRule.weekly().weekdays, <int>[1]);
      expect(RecurrenceRule.monthly().validate(), isEmpty);
      expect(RecurrenceRule.monthly().monthDay, 1);
    });

    test('once 也校验 interval 和结束日期', () {
      expect(RecurrenceRule.daily(interval: 0).validate(), isNotEmpty);
      expect(
        RecurrenceRule(type: RecurrenceType.once, interval: 0).validate(),
        isNotEmpty,
      );
      final errors = RecurrenceRule.once(
        endLocalDate: DateTime(2026, 5, 9, 23, 59),
      ).validate(startLocal: DateTime(2026, 5, 10, 0, 1));
      expect(errors, contains('结束日期不能早于首次提醒日期'));
    });

    test('weekly 至少一天且值必须在 1..7', () {
      expect(
        RecurrenceRule.weekly(weekdays: const <int>[]).validate(),
        isNotEmpty,
      );
      expect(
        RecurrenceRule.weekly(weekdays: const <int>[0]).validate(),
        isNotEmpty,
      );
      expect(
        RecurrenceRule.weekly(weekdays: const <int>[8]).validate(),
        isNotEmpty,
      );
      expect(
        RecurrenceRule.weekly(weekdays: const <int>[1, 7]).validate(),
        isEmpty,
      );
    });

    test('monthly 非 lastDayOfMonth 时 monthDay 必须 1..31', () {
      for (final day in <int?>[null, 0, -1, 32]) {
        expect(
          RecurrenceRule.monthly(monthDay: day).validate(),
          isNotEmpty,
          reason: 'monthDay=$day 应报错',
        );
      }
      expect(RecurrenceRule.monthly(monthDay: 1).validate(), isEmpty);
      expect(RecurrenceRule.monthly(monthDay: 31).validate(), isEmpty);
      expect(
        RecurrenceRule.monthly(monthDay: null, lastDayOfMonth: true).validate(),
        isEmpty,
      );
    });

    test('结束日期与开始日期按年月日比较，同日有效', () {
      final rule = RecurrenceRule.daily(endLocalDate: DateTime(2026, 5, 10));
      expect(rule.validate(startLocal: DateTime(2026, 5, 10, 23, 30)), isEmpty);
      expect(rule.validate(startLocal: DateTime.utc(2026, 5, 11)), isNotEmpty);
    });
  });

  group('RecurrenceRule JSON / copyWith / describe / equality', () {
    test('四种类型 JSON 往返保持相等且键完整', () {
      final rules = <RecurrenceRule>[
        RecurrenceRule.once(endLocalDate: DateTime(2026, 12, 31, 22, 15)),
        RecurrenceRule.daily(
          interval: 3,
          endLocalDate: DateTime.utc(2027, 1, 2),
        ),
        RecurrenceRule.weekly(
          interval: 2,
          weekdays: const <int>[5, 1, 3],
          endLocalDate: DateTime(2028, 2, 29, 12),
        ),
        RecurrenceRule.monthly(interval: 2, monthDay: 31, lastDayOfMonth: true),
        const RecurrenceRule(type: RecurrenceType.monthly, monthDay: null),
      ];

      for (final rule in rules) {
        final map = rule.toJson();
        expect(map.keys.toSet(), <String>{
          'type',
          'interval',
          'weekdays',
          'monthDay',
          'lastDayOfMonth',
          'endLocalDate',
        });
        expect(RecurrenceRule.fromJson(map), equals(rule));
        expect(
          RecurrenceRule.fromJsonString(rule.toJsonString()),
          equals(rule),
        );
        expect(jsonDecode(rule.toJsonString()), isA<Map<String, dynamic>>());
      }

      expect(
        RecurrenceRule.once(endLocalDate: DateTime(2026, 12, 31, 23))
            .toJson()['endLocalDate'],
        '2026-12-31',
      );
      expect(RecurrenceRule.daily().toJson()['type'], 'daily');
      expect(RecurrenceRule.weekly().toJson()['type'], 'weekly');
      expect(RecurrenceRule.monthly().toJson()['type'], 'monthly');
    });

    test('fromJson 对缺省可选字段提供默认值', () {
      final rule = RecurrenceRule.fromJson(<String, dynamic>{'type': 'daily'});
      expect(rule.interval, 1);
      expect(rule.weekdays, isEmpty);
      expect(rule.monthDay, isNull);
      expect(rule.lastDayOfMonth, isFalse);
      expect(rule.endLocalDate, isNull);

      final weekly = RecurrenceRule.fromJson(<String, dynamic>{
        'type': 'weekly',
      });
      expect(weekly.weekdays, <int>[1]);
      expect(weekly.validate(), isEmpty);

      final monthly = RecurrenceRule.fromJson(<String, dynamic>{
        'type': 'monthly',
      });
      expect(monthly.monthDay, 1);
      expect(monthly.validate(), isEmpty);
    });

    test('损坏 JSON、非法枚举、非法字段类型均抛 FormatException', () {
      final badSources = <String>[
        '{not json',
        '',
        '[]',
        'null',
        '123',
        '"daily"',
        '{}',
        '{"type":"yearly"}',
        '{"type":"DAILY"}',
        '{"type":1}',
        '{"type":"daily","interval":"1"}',
        '{"type":"daily","interval":1.5}',
        '{"type":"weekly","weekdays":"1,2"}',
        '{"type":"weekly","weekdays":[1,"2"]}',
        '{"type":"monthly","monthDay":1.5}',
        '{"type":"monthly","lastDayOfMonth":"false"}',
        '{"type":"daily","endLocalDate":123}',
        '{"type":"daily","endLocalDate":"not-a-date"}',
        '{"type":"daily","endLocalDate":"2026-02-30"}',
        '{"type":"daily","endLocalDate":"2026-1-1"}',
      ];
      for (final source in badSources) {
        expect(
          () => RecurrenceRule.fromJsonString(source),
          throwsA(isA<FormatException>()),
          reason: source,
        );
      }
    });

    test('copyWith 清除 monthDay 和 endLocalDate', () {
      final original = RecurrenceRule.monthly(
        monthDay: 15,
        endLocalDate: DateTime.utc(2026, 6, 1),
      );
      final changed = original.copyWith(
        interval: 2,
        clearMonthDay: true,
        clearEndDate: true,
      );
      expect(changed.monthDay, isNull);
      expect(changed.endLocalDate, isNull);
      expect(changed.interval, 2);
      expect(original.monthDay, 15);
      expect(original.endLocalDate, isNotNull);
    });

    test('describe 返回约定中文文案', () {
      expect(RecurrenceRule.once().describe(), '仅一次');
      expect(
        RecurrenceRule.once(endLocalDate: DateTime(2026, 10, 1, 8)).describe(),
        '仅一次（至 2026-10-01）',
      );
      expect(RecurrenceRule.daily().describe(), '每天');
      expect(RecurrenceRule.daily(interval: 2).describe(), '每 2 天');
      expect(
        RecurrenceRule.weekly(weekdays: const <int>[5, 1, 3]).describe(),
        '每周一、三、五',
      );
      expect(
        RecurrenceRule.weekly(
          interval: 2,
          weekdays: const <int>[5, 1],
        ).describe(),
        '每 2 周（周一、周五）',
      );
      expect(RecurrenceRule.monthly(monthDay: 15).describe(), '每月 15 日');
      expect(RecurrenceRule.monthly(lastDayOfMonth: true).describe(), '每月最后一天');
      expect(
        RecurrenceRule.monthly(interval: 2, monthDay: 10).describe(),
        '每 2 月 10 日',
      );
    });

    test('operator == 与 hashCode 按字段内容比较', () {
      final a = RecurrenceRule.weekly(
        interval: 2,
        weekdays: const <int>[1, 3],
        endLocalDate: DateTime(2026, 5, 1, 8),
      );
      final b = RecurrenceRule.weekly(
        interval: 2,
        weekdays: const <int>[1, 3],
        endLocalDate: DateTime.utc(2026, 5, 1, 23),
      );
      final c = b.copyWith(weekdays: const <int>[1, 4]);
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(equals(c)));
    });
  });

  group('Reminder', () {
    test('默认 id=0、enabled=true，copyWith 可清除所有可空字段', () {
      final now = DateTime.utc(2026, 1, 1, 12);
      final reminder = Reminder(
        title: '吃药',
        note: '饭后',
        startLocal: DateTime.utc(2026, 1, 1, 8, 30),
        rule: RecurrenceRule.daily(),
        nextTriggerUtc: now.add(const Duration(hours: 1)),
        lastTriggerUtc: now.subtract(const Duration(hours: 23)),
        lastError: '旧错误',
        createdAt: now,
        updatedAt: now,
      );
      expect(reminder.id, 0);
      expect(reminder.enabled, isTrue);

      final updated = reminder.copyWith(
        title: '新标题',
        enabled: false,
        clearNote: true,
        clearNextTrigger: true,
        clearLastTrigger: true,
        clearLastError: true,
      );
      expect(updated.title, '新标题');
      expect(updated.enabled, isFalse);
      expect(updated.note, isNull);
      expect(updated.nextTriggerUtc, isNull);
      expect(updated.lastTriggerUtc, isNull);
      expect(updated.lastError, isNull);
      expect(updated.startLocal, reminder.startLocal);
      expect(updated.createdAt, now);

      final overwrittenByClear = reminder.copyWith(
        note: '新备注',
        clearNote: true,
      );
      expect(overwrittenByClear.note, isNull);

      final replaced = reminder.copyWith(note: '替换备注', id: 42);
      expect(replaced.note, '替换备注');
      expect(replaced.id, 42);
      expect(replaced.lastError, '旧错误');
    });
  });
}
