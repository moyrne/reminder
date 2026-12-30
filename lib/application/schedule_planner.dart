import 'package:reminder/domain/completion_record.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:reminder/domain/schedule_time_converter.dart';
import 'package:timezone/timezone.dart' as tz;

const int kScheduleHorizonCount = 64;

class SchedulePlan {
  const SchedulePlan({required this.instantsUtc, required this.exhaustive});

  final List<DateTime> instantsUtc;
  final bool exhaustive;

  DateTime? get first => instantsUtc.isEmpty ? null : instantsUtc.first;
}

/// 纯函数：从原始锚点计算未来触发队列（UTC instant），不访问数据库。
/// 一次性提醒刚到期但可能尚在排程/投递途中的宽限窗口（秒），避免边界毫秒被并发重排取消。
const int kOnceImmediateGraceSeconds = 30;

SchedulePlan computeSchedulePlan(
  Reminder reminder,
  DateTime nowInstant,
  tz.Location location, {
  int horizonCount = kScheduleHorizonCount,
  Set<String> excludedLocalDates = const <String>{},
}) {
  final nowUtc = nowInstant.toUtc();
  final collected = <tz.TZDateTime>[];
  var reference = tz.TZDateTime.from(nowUtc, location);
  final maxAttempts = horizonCount * 10 + 100;
  var exhausted = false;
  var attempts = 0;
  while (collected.length < horizonCount + 1 && attempts < maxAttempts) {
    attempts++;
    final next = nextTriggerAfter(reminder, reference, location);
    if (next == null) {
      exhausted = true;
      break;
    }
    reference = next;
    final candidateDateKey = formatLocalDateKey(
      DateTime.utc(next.year, next.month, next.day),
    );
    if (excludedLocalDates.contains(candidateDateKey)) continue;
    collected.add(next);
  }
  final raw = collected;

  // 一次性提醒若在 [now-30s, now] 内刚到期且尚未触发，保留一次立即触发计划，交给系统立即投递。
  if (raw.isEmpty &&
      reminder.rule.type == RecurrenceType.once &&
      !excludedLocalDates.contains(formatLocalDateKey(reminder.startLocal))) {
    final startInstant = toZonedTime(reminder.startLocal, location);
    final earliestGrace = nowUtc.subtract(
      const Duration(seconds: kOnceImmediateGraceSeconds),
    );
    if (startInstant.isAfter(earliestGrace) &&
        !startInstant.isAfter(nowUtc.add(const Duration(seconds: 1)))) {
      return SchedulePlan(
        instantsUtc: <DateTime>[
          DateTime.fromMillisecondsSinceEpoch(
            startInstant.millisecondsSinceEpoch,
            isUtc: true,
          ),
        ],
        exhaustive: true,
      );
    }
  }

  final exhaustive = raw.length <= horizonCount && exhausted;
  final selected = exhaustive ? raw : raw.take(horizonCount).toList();
  return SchedulePlan(
    instantsUtc: selected
        .map(
          (t) => DateTime.fromMillisecondsSinceEpoch(
            t.millisecondsSinceEpoch,
            isUtc: true,
          ),
        )
        .toList(growable: false),
    exhaustive: exhaustive,
  );
}

/// 规则镜像映射（存 SharedPreferences），供不打开 SQLite 的无头后台同步使用。
Map<String, Object?> reminderToMirrorMap(
  Reminder reminder, {
  List<String> excludedLocalDates = const <String>[],
}) {
  return <String, Object?>{
    'id': reminder.id,
    'title': reminder.title,
    'note': reminder.note ?? '',
    'startLocal': encodeMirrorWallTime(reminder.startLocal),
    'ruleJson': reminder.rule.toJsonString(),
    'enabled': reminder.enabled,
    'excludedLocalDates': excludedLocalDates,
  };
}

Set<String> mirrorExcludedLocalDates(Map<String, Object?> map) {
  final raw = map['excludedLocalDates'];
  if (raw is! List) return const <String>{};
  return raw.whereType<String>().toSet();
}

Reminder? reminderFromMirrorMap(Map<String, Object?> map) {
  try {
    final id = (map['id'] as num?)?.toInt() ?? 0;
    if (id <= 0) return null;
    final startRaw = (map['startLocal'] as String?) ?? '';
    final parsedStart = DateTime.tryParse(startRaw);
    if (parsedStart == null) return null;
    final ruleRaw = (map['ruleJson'] as String?) ?? '';
    final rule = RecurrenceRule.fromJsonString(ruleRaw);
    return Reminder(
      id: id,
      title: (map['title'] as String?) ?? '',
      note: ((map['note'] as String?) ?? '').isEmpty
          ? null
          : map['note'] as String?,
      startLocal: DateTime.utc(
        parsedStart.year,
        parsedStart.month,
        parsedStart.day,
        parsedStart.hour,
        parsedStart.minute,
      ),
      rule: rule,
      enabled: map['enabled'] as bool? ?? true,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  } on Object {
    return null;
  }
}

String encodeMirrorWallTime(DateTime value) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${value.year.toString().padLeft(4, '0')}-${two(value.month)}-${two(value.day)}'
      'T${two(value.hour)}:${two(value.minute)}:00';
}
