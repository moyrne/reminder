import 'package:reminder/domain/completion_record.dart';
import 'package:reminder/domain/recurrence_calculator.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:reminder/domain/schedule_time_converter.dart';
import 'package:timezone/timezone.dart' as tz;

/// 当前周期实例状态。
enum CycleStatus {
  /// 当前实例已到达触发时刻但尚未确认（已提醒未确认）。
  firedUnconfirmed,

  /// 当前实例尚未触发且未勾选（未开始）。
  upcoming,

  /// 未开始的未来实例被提前勾选跳过了本次通知，保持到下一个刷新时刻。
  skippedUpcoming,

  /// 当前实例已完成确认。
  completed,

  /// 手动停用或已结束的非完成状态。
  disabled,
}

class CycleState {
  const CycleState({
    required this.status,
    required this.scheduledUtc,
    required this.instanceDateKey,
    required this.nextNotifyUtc,
  });

  final CycleStatus status;

  /// 当前实例原定触发时刻（UTC）；无实例时为 null。
  final DateTime? scheduledUtc;

  /// 当前实例在 location 时区下的日期键（yyyy-MM-dd）；无实例时为 null。
  final String? instanceDateKey;

  /// 排除已完成实例后真实下一次通知时间（来自提醒的 nextTriggerUtc）。
  final DateTime? nextNotifyUtc;

  bool get isChecked =>
      status == CycleStatus.skippedUpcoming || status == CycleStatus.completed;
}

class CycleItem {
  const CycleItem({required this.reminder, required this.cycle});

  final Reminder reminder;
  final CycleState cycle;
}

const RecurrenceCalculator _calculator = RecurrenceCalculator();

/// 全局默认每日刷新时刻（分钟数，04:00）。
const int kDefaultRefreshMinutes = 4 * 60;

/// 按每天固定的本地刷新时刻划分当前周期窗口；窗口只取决于时间与刷新设置，勾选不改变当前实例身份。
/// 当前实例取当前刷新窗口起点（最近一个已到达的刷新时刻）之后含起点的第一个网格触发点，
/// 到下一个刷新时刻才翻篇；若窗口起点后已无网格触发点，则回退到最近一个已过去的触发点。
CycleState computeCycleState(
  Reminder reminder,
  DateTime nowUtc,
  tz.Location location,
  Set<String> completedDates, {
  int refreshMinutes = kDefaultRefreshMinutes,
}) {
  final nowInstant = nowUtc.toUtc();
  final nowInLoc = tz.TZDateTime.from(nowInstant, location);
  final nowWall = wallDateTime(
    nowInLoc.year,
    nowInLoc.month,
    nowInLoc.day,
    nowInLoc.hour,
    nowInLoc.minute,
  );

  String keyOf(DateTime localWall) {
    final z = toZonedTime(localWall, location);
    return formatLocalDateKey(DateTime.utc(z.year, z.month, z.day));
  }

  DateTime? scheduledWall;
  final normalizedRefresh = refreshMinutes < 0
      ? 0
      : (refreshMinutes >= 24 * 60 ? 24 * 60 - 1 : refreshMinutes);
  final refreshHour = normalizedRefresh ~/ 60;
  final refreshMinute = normalizedRefresh % 60;
  DateTime windowStartWall = wallDateTime(
    nowInLoc.year,
    nowInLoc.month,
    nowInLoc.day,
    refreshHour,
    refreshMinute,
  );
  final windowStartUtc = toZonedTime(windowStartWall, location).toUtc();
  if (nowInstant.isBefore(windowStartUtc)) {
    final prevDay = DateTime.utc(
      nowInLoc.year,
      nowInLoc.month,
      nowInLoc.day - 1,
    );
    windowStartWall = wallDateTime(
      prevDay.year,
      prevDay.month,
      prevDay.day,
      refreshHour,
      refreshMinute,
    );
  }

  final nextAfterRefresh = _calculator.nextLocalAfter(
    reminder,
    windowStartWall.subtract(const Duration(minutes: 1)),
  );
  if (nextAfterRefresh != null) {
    scheduledWall = nextAfterRefresh;
  } else {
    scheduledWall = _calculator.previousLocalAtOrBefore(reminder, nowWall);
  }

  if (scheduledWall == null) {
    return CycleState(
      status: reminder.enabled ? CycleStatus.completed : CycleStatus.disabled,
      scheduledUtc: null,
      instanceDateKey: null,
      nextNotifyUtc: reminder.enabled ? reminder.nextTriggerUtc : null,
    );
  }

  final key = keyOf(scheduledWall);
  final scheduledUtc = toZonedTime(scheduledWall, location).toUtc();
  final isDone = completedDates.contains(key);
  final isFuture = scheduledUtc.isAfter(nowInstant);
  var status = isDone
      ? (isFuture ? CycleStatus.skippedUpcoming : CycleStatus.completed)
      : (isFuture ? CycleStatus.upcoming : CycleStatus.firedUnconfirmed);
  if (!reminder.enabled && !isDone) {
    status = CycleStatus.disabled;
  }

  return CycleState(
    status: status,
    scheduledUtc: scheduledUtc,
    instanceDateKey: key,
    nextNotifyUtc: reminder.enabled ? reminder.nextTriggerUtc : null,
  );
}

/// 四组排序：已提醒未确认 → 未开始 → 当前实例已完成（含已跳过）→ 停用。
List<CycleItem> sortCycleItems(
  List<Reminder> reminders,
  Map<int, Set<String>> completedDatesByReminder, {
  required DateTime nowUtc,
  required tz.Location location,
  int refreshMinutes = kDefaultRefreshMinutes,
}) {
  final items = <CycleItem>[
    for (final reminder in reminders)
      CycleItem(
        reminder: reminder,
        cycle: computeCycleState(
          reminder,
          nowUtc,
          location,
          completedDatesByReminder[reminder.id] ?? const <String>{},
          refreshMinutes: refreshMinutes,
        ),
      ),
  ]..sort(_compareCycleItems);
  return items;
}

int _groupOf(CycleStatus status) {
  return switch (status) {
    CycleStatus.firedUnconfirmed => 0,
    CycleStatus.upcoming => 1,
    CycleStatus.skippedUpcoming || CycleStatus.completed => 2,
    CycleStatus.disabled => 3,
  };
}

int _compareCycleItems(CycleItem a, CycleItem b) {
  final groupCmp = _groupOf(a.cycle.status).compareTo(_groupOf(b.cycle.status));
  if (groupCmp != 0) return groupCmp;

  var cmp = 0;
  final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  switch (a.cycle.status) {
    case CycleStatus.firedUnconfirmed:
    case CycleStatus.skippedUpcoming:
    case CycleStatus.completed:
      cmp = (a.cycle.scheduledUtc ?? epoch).compareTo(
        b.cycle.scheduledUtc ?? epoch,
      );
    case CycleStatus.upcoming:
      final aTime = a.cycle.nextNotifyUtc ?? a.cycle.scheduledUtc ?? epoch;
      final bTime = b.cycle.nextNotifyUtc ?? b.cycle.scheduledUtc ?? epoch;
      cmp = aTime.compareTo(bTime);
    case CycleStatus.disabled:
      break;
  }
  return cmp != 0 ? cmp : b.reminder.id.compareTo(a.reminder.id);
}
