import 'package:timezone/timezone.dart' as tz;

import 'recurrence_calculator.dart';
import 'reminder.dart';

const int _maxGapProbeMinutes = 180;

/// 将本地挂钟年月日时分转换为指定时区的真实时间。
///
/// 若目标挂钟时间落在夏令时跳变空洞中，则逐分钟向后探测，返回第一个真实有效
/// 且挂钟时间不早于目标时间的时刻（例如 02:30 不存在时返回 03:00）。
tz.TZDateTime toZonedTime(DateTime localWall, tz.Location location) {
  final target = DateTime.utc(
    localWall.year,
    localWall.month,
    localWall.day,
    localWall.hour,
    localWall.minute,
  );

  for (var offset = 0; offset <= _maxGapProbeMinutes; offset++) {
    final probe = target.add(Duration(minutes: offset));
    final zoned = tz.TZDateTime(
      location,
      probe.year,
      probe.month,
      probe.day,
      probe.hour,
      probe.minute,
    );
    if (_hasSameWallMinute(zoned, probe)) {
      return zoned;
    }
    if (offset == _maxGapProbeMinutes) {
      return zoned;
    }
  }
  throw StateError('不可达');
}

/// 计算严格晚于 [reference]（按真实 instant 比较）的下一次调度时间。
tz.TZDateTime? nextTriggerAfter(
  Reminder reminder,
  tz.TZDateTime reference,
  tz.Location location,
) {
  final refInLocation = tz.TZDateTime.from(reference, location);
  var cursor = DateTime.utc(
    refInLocation.year,
    refInLocation.month,
    refInLocation.day,
    refInLocation.hour,
    refInLocation.minute,
    refInLocation.second,
    refInLocation.millisecond,
    refInLocation.microsecond,
  );
  final calculator = const RecurrenceCalculator();
  final end = reminder.rule.endLocalDate;
  final endDay = end == null
      ? null
      : DateTime.utc(end.year, end.month, end.day);

  // 每次迭代都把挂钟游标推进到刚检查过的候选，保证严格递增并避免重复触发秋季重复时刻。
  for (var i = 0; i < 100000; i++) {
    final localCandidate = calculator.nextLocalAfter(reminder, cursor);
    if (localCandidate == null) {
      return null;
    }
    cursor = localCandidate;

    if (endDay != null) {
      final candidateDay = DateTime.utc(
        localCandidate.year,
        localCandidate.month,
        localCandidate.day,
      );
      if (candidateDay.isAfter(endDay)) {
        return null;
      }
    }

    final zoned = toZonedTime(localCandidate, location);
    if (zoned.isAfter(reference)) {
      return zoned;
    }
  }
  return null;
}

/// 从 [nowInstant] 起连续计算最多 [count] 次未来真实触发时刻。
List<tz.TZDateTime> nextTriggers(
  Reminder reminder,
  DateTime nowInstant,
  tz.Location location,
  int count,
) {
  if (count <= 0) {
    return const <tz.TZDateTime>[];
  }
  final result = <tz.TZDateTime>[];
  var reference = tz.TZDateTime.from(nowInstant, location);
  for (var i = 0; i < count; i++) {
    final next = nextTriggerAfter(reminder, reference, location);
    if (next == null) {
      break;
    }
    result.add(next);
    reference = next;
  }
  return result;
}

bool _hasSameWallMinute(tz.TZDateTime zoned, DateTime probe) {
  return zoned.year == probe.year &&
      zoned.month == probe.month &&
      zoned.day == probe.day &&
      zoned.hour == probe.hour &&
      zoned.minute == probe.minute &&
      zoned.second == 0;
}
