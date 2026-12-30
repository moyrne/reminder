import 'recurrence_rule.dart';
import 'reminder.dart';

/// 构造用于承载本地挂钟时间的 UTC 容器（秒与微秒为 0）。
DateTime wallDateTime(
  int year,
  int month,
  int day, [
  int hour = 0,
  int minute = 0,
]) {
  return DateTime.utc(year, month, day, hour, minute);
}

/// 取 [dateTime] 的年月日时分字段，忽略时区与秒，放入 UTC 容器。
DateTime asWallDate(DateTime dateTime) {
  return DateTime.utc(
    dateTime.year,
    dateTime.month,
    dateTime.day,
    dateTime.hour,
    dateTime.minute,
  );
}

/// 纯挂钟日历规则周期计算器；始终以 [Reminder.startLocal] 为锚点。
class RecurrenceCalculator {
  const RecurrenceCalculator();

  static const int _maxSearchDays = 366 * 101;
  static const int _maxSearchWeeks = 53 * 101;
  static const int _maxSearchMonths = 2400;

  DateTime? nextLocalAfter(Reminder reminder, DateTime referenceLocal) {
    final rule = reminder.rule;
    if (rule.interval < 1) {
      return null;
    }

    try {
      final start = asWallDate(reminder.startLocal);
      final startDay = _dateOnly(start);
      final end = rule.endLocalDate;
      final endDay = end == null ? null : _dateOnly(end);
      if (endDay != null && endDay.isBefore(startDay)) {
        return null;
      }

      // 候选只有分钟精度，因此严格晚于参考时刻等价于不早于“参考分钟 + 1 分钟”。
      final refMinute = asWallDate(referenceLocal);
      final minuteAfterRef = refMinute.add(const Duration(minutes: 1));
      final threshold = minuteAfterRef.isAfter(start) ? minuteAfterRef : start;

      switch (rule.type) {
        case RecurrenceType.once:
          return start.isBefore(threshold) ? null : start;

        case RecurrenceType.daily:
          return _nextDaily(start, startDay, endDay, threshold, rule.interval);

        case RecurrenceType.weekly:
          return _nextWeekly(
            start,
            startDay,
            endDay,
            threshold,
            rule.interval,
            rule.weekdays,
          );

        case RecurrenceType.monthly:
          return _nextMonthly(
            start,
            endDay,
            threshold,
            rule.interval,
            rule.monthDay,
            rule.lastDayOfMonth,
          );
      }
    } on ArgumentError {
      // 极端日期超出 DateTime 可表示范围时按无可用触发时间处理。
      return null;
    }
  }

  /// 网格上小于等于 [referenceLocal] 的最近本地挂钟触发时刻；早于起始时间或超出范围返回 null。
  DateTime? previousLocalAtOrBefore(
    Reminder reminder,
    DateTime referenceLocal,
  ) {
    final rule = reminder.rule;
    if (rule.interval < 1) {
      return null;
    }

    try {
      final start = asWallDate(reminder.startLocal);
      final startDay = _dateOnly(start);
      final ref = asWallDate(referenceLocal);
      final end = rule.endLocalDate;
      final endDay = end == null ? null : _dateOnly(end);
      if (ref.isBefore(start) || (endDay != null && startDay.isAfter(endDay))) {
        return null;
      }

      switch (rule.type) {
        case RecurrenceType.once:
          return start.isAfter(ref) ? null : start;

        case RecurrenceType.daily:
          final dayDiff = _dateOnly(ref).difference(startDay).inDays;
          final maxOffset = dayDiff - (dayDiff % rule.interval);
          for (var offset = maxOffset; offset >= 0; offset -= rule.interval) {
            final date = startDay.add(Duration(days: offset));
            if (endDay != null && date.isAfter(endDay)) continue;
            final candidate = DateTime.utc(
              date.year,
              date.month,
              date.day,
              start.hour,
              start.minute,
            );
            if (!candidate.isAfter(ref)) return candidate;
          }
          return null;

        case RecurrenceType.weekly:
          final validDays =
              rule.weekdays
                  .where((day) => day >= 1 && day <= 7)
                  .toSet()
                  .toList()
                ..sort();
          if (validDays.isEmpty) return null;
          final anchorMonday = startDay.subtract(
            Duration(days: startDay.weekday - 1),
          );
          final refMonday = _dateOnly(ref)
              .subtract(Duration(days: ref.weekday - 1));
          final weekDiff = refMonday.difference(anchorMonday).inDays ~/ 7;
          if (weekDiff < 0) return null;
          final maxWeek = weekDiff - (weekDiff % rule.interval);
          for (var week = maxWeek; week >= 0; week -= rule.interval) {
            for (final weekday in validDays.reversed) {
              final date = anchorMonday.add(
                Duration(days: week * 7 + weekday - 1),
              );
              if (endDay != null && date.isAfter(endDay)) continue;
              final candidate = DateTime.utc(
                date.year,
                date.month,
                date.day,
                start.hour,
                start.minute,
              );
              if (candidate.isBefore(start)) continue;
              if (!candidate.isAfter(ref)) return candidate;
            }
          }
          return null;

        case RecurrenceType.monthly:
          final monthDiff =
              (ref.year - start.year) * 12 + (ref.month - start.month);
          final maxMonth = monthDiff - (monthDiff % rule.interval);
          for (var offset = maxMonth; offset >= 0; offset -= rule.interval) {
            final monthIndex = start.month - 1 + offset;
            final year = start.year + monthIndex ~/ 12;
            final month = monthIndex % 12 + 1;
            final monthStart = DateTime.utc(year, month, 1);
            if (endDay != null && monthStart.isAfter(endDay)) continue;
            final daysInMonth = DateTime.utc(year, month + 1, 0).day;
            final day = rule.lastDayOfMonth ? daysInMonth : rule.monthDay!;
            if (day > daysInMonth) continue;
            final candidate = DateTime.utc(
              year,
              month,
              day,
              start.hour,
              start.minute,
            );
            if (candidate.isBefore(start)) continue;
            if (!candidate.isAfter(ref)) return candidate;
          }
          return null;
      }
    } on ArgumentError {
      return null;
    }
  }

  List<DateTime> nextLocalOccurrences(
    Reminder reminder,
    DateTime referenceLocal,
    int count,
  ) {
    if (count <= 0) {
      return const <DateTime>[];
    }
    final result = <DateTime>[];
    var cursor = referenceLocal;
    DateTime? previous;
    for (var i = 0; i < count; i++) {
      final next = nextLocalAfter(reminder, cursor);
      if (next == null || (previous != null && !next.isAfter(previous))) {
        break;
      }
      result.add(next);
      previous = next;
      cursor = next;
    }
    return result;
  }

  List<String> validate(Reminder reminder, DateTime nowLocal) {
    final errors = reminder.rule.validate(startLocal: reminder.startLocal);
    if (reminder.title.trim().isEmpty) {
      errors.add('标题不能为空');
    }

    final next = nextLocalAfter(reminder, nowLocal);
    if (reminder.rule.type == RecurrenceType.once) {
      if (next == null) {
        errors.add('一次性提醒时间必须晚于当前时间');
      }
    } else if (next == null) {
      errors.add('未来没有可提醒的时间');
    }
    return errors;
  }

  static DateTime? _nextDaily(
    DateTime start,
    DateTime startDay,
    DateTime? endDay,
    DateTime threshold,
    int interval,
  ) {
    final thresholdDay = _dateOnly(threshold);
    final dayDiff = thresholdDay.difference(startDay).inDays;
    final minOffset = dayDiff > 0 ? dayDiff : 0;
    final firstOffset = _alignUp(minOffset, interval);
    final maxOffset = minOffset + _maxSearchDays;

    for (var offset = firstOffset; offset <= maxOffset; offset += interval) {
      final date = startDay.add(Duration(days: offset));
      if (endDay != null && date.isAfter(endDay)) {
        return null;
      }
      final candidate = DateTime.utc(
        date.year,
        date.month,
        date.day,
        start.hour,
        start.minute,
      );
      if (!candidate.isBefore(threshold)) {
        return candidate;
      }
    }
    return null;
  }

  static DateTime? _nextWeekly(
    DateTime start,
    DateTime startDay,
    DateTime? endDay,
    DateTime threshold,
    int interval,
    List<int> weekdays,
  ) {
    final validDays =
        weekdays.where((day) => day >= 1 && day <= 7).toSet().toList()..sort();
    if (validDays.isEmpty) {
      return null;
    }

    final anchorMonday = startDay.subtract(
      Duration(days: startDay.weekday - 1),
    );
    final thresholdDate = _dateOnly(threshold);
    final thresholdMonday = thresholdDate.subtract(
      Duration(days: thresholdDate.weekday - 1),
    );
    final weekDiff = thresholdMonday.difference(anchorMonday).inDays ~/ 7;
    final minWeek = weekDiff > 0 ? weekDiff : 0;
    final firstWeek = _alignUp(minWeek, interval);
    final maxWeek = minWeek + _maxSearchWeeks;

    for (var week = firstWeek; week <= maxWeek; week += interval) {
      for (final weekday in validDays) {
        final date = anchorMonday.add(Duration(days: week * 7 + weekday - 1));
        if (endDay != null && date.isAfter(endDay)) {
          return null;
        }
        final candidate = DateTime.utc(
          date.year,
          date.month,
          date.day,
          start.hour,
          start.minute,
        );
        if (!candidate.isBefore(threshold)) {
          return candidate;
        }
      }
    }
    return null;
  }

  static DateTime? _nextMonthly(
    DateTime start,
    DateTime? endDay,
    DateTime threshold,
    int interval,
    int? monthDay,
    bool lastDayOfMonth,
  ) {
    if (!lastDayOfMonth &&
        (monthDay == null || monthDay < 1 || monthDay > 31)) {
      return null;
    }

    final monthDiff =
        (threshold.year - start.year) * 12 + (threshold.month - start.month);
    final minMonth = monthDiff > 0 ? monthDiff : 0;
    final firstMonth = _alignUp(minMonth, interval);
    final maxMonth = minMonth + _maxSearchMonths;

    for (var offset = firstMonth; offset <= maxMonth; offset += interval) {
      final monthIndex = start.month - 1 + offset;
      final year = start.year + monthIndex ~/ 12;
      final month = monthIndex % 12 + 1;
      final monthStart = DateTime.utc(year, month, 1);
      if (endDay != null && monthStart.isAfter(endDay)) {
        return null;
      }

      final daysInMonth = DateTime.utc(year, month + 1, 0).day;
      final day = lastDayOfMonth ? daysInMonth : monthDay!;
      if (day > daysInMonth) {
        continue;
      }

      final candidate = DateTime.utc(
        year,
        month,
        day,
        start.hour,
        start.minute,
      );
      if (!candidate.isBefore(threshold)) {
        return candidate;
      }
    }
    return null;
  }

  static int _alignUp(int value, int interval) {
    final remainder = value % interval;
    return remainder == 0 ? value : value + (interval - remainder);
  }

  static DateTime _dateOnly(DateTime date) {
    return DateTime.utc(date.year, date.month, date.day);
  }
}
