import 'package:reminder/domain/recurrence_calculator.dart';
import 'package:timezone/timezone.dart' as tz;

const List<String> _weekdayShortNames = <String>[
  '',
  '一',
  '二',
  '三',
  '四',
  '五',
  '六',
  '日',
];
const List<String> _weekdayFullNames = <String>[
  '',
  '周一',
  '周二',
  '周三',
  '周四',
  '周五',
  '周六',
  '周日',
];

String weekdayFullName(int weekday) =>
    weekday >= 1 && weekday <= 7 ? _weekdayFullNames[weekday] : '';

String weekdayShortName(int weekday) =>
    weekday >= 1 && weekday <= 7 ? _weekdayShortNames[weekday] : '';

String twoDigits(int value) => value.toString().padLeft(2, '0');

String formatLocalDate(DateTime value) {
  final d = asWallDate(value);
  return '${d.year.toString().padLeft(4, '0')}-${twoDigits(d.month)}-${twoDigits(d.day)}';
}

String formatWallTime(DateTime value) {
  final d = asWallDate(value);
  return '${twoDigits(d.hour)}:${twoDigits(d.minute)}';
}

String formatPreviewTime(DateTime value) {
  final d = asWallDate(value);
  return '${twoDigits(d.month)}-${twoDigits(d.day)} '
      '${weekdayFullName(d.weekday)} ${formatWallTime(d)}';
}

String formatCycleTime(DateTime? utc, tz.Location location, {DateTime? now}) {
  if (utc == null) return '暂无下一次时间';
  final target = tz.TZDateTime.from(utc.toUtc(), location);
  final current = tz.TZDateTime.from((now ?? DateTime.now()).toUtc(), location);
  final time = formatWallTime(
    wallDateTime(
      target.year,
      target.month,
      target.day,
      target.hour,
      target.minute,
    ),
  );

  if (target.year == current.year) {
    return '${target.month}月${target.day}日 ${weekdayFullName(target.weekday)} $time';
  }
  return '${target.year}年${target.month}月${target.day}日 $time';
}
