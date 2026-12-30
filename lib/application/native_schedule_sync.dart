import 'dart:developer' as developer;

import 'package:reminder/application/schedule_planner.dart';
import 'package:reminder/application/settings_service.dart';
import 'package:reminder/platform/reminder_scheduler.dart';
import 'package:timezone/timezone.dart' as tz;

/// 后台无头 isolate 专用同步：只读 SharedPreferences 规则镜像，只更新原生闹钟与快照，
/// 绝不导入或打开 SQLite，确保任何时刻只有一个数据库实例存在。
Future<void> synchronizeNativeSchedulesFromMirror({
  required ReminderScheduler scheduler,
  required tz.Location location,
  required AppSettings settings,
  DateTime Function()? now,
}) async {
  final nowInstant = (now ?? DateTime.now)().toUtc();
  final rules = await scheduler.getReminderRules();

  var exactEffective = false;
  if (settings.exactEnabled) {
    try {
      exactEffective = await scheduler.canScheduleExactAlarms();
    } on Object {
      exactEffective = false;
    }
  }

  for (final map in rules) {
    final reminder = reminderFromMirrorMap(map);
    if (reminder == null) continue;

    if (!reminder.enabled) {
      await scheduler.cancelReminder(reminder.id);
      continue;
    }

    final plan = computeSchedulePlan(
      reminder,
      nowInstant,
      location,
      excludedLocalDates: mirrorExcludedLocalDates(map),
    );
    if (plan.instantsUtc.isEmpty) {
      // 不调用 cancelReminder 以免删除含 lastTriggerMillis 的快照；
      // 写入空未来队列并保留触发记录，待主进程合入数据库后再清理。
      await scheduler.scheduleReminder(
        id: reminder.id,
        title: reminder.title,
        note: reminder.note,
        triggerInstantsUtc: const <DateTime>[],
        exhaustive: true,
        exact: false,
        sound: settings.soundEnabled,
        vibrate: settings.vibrationEnabled,
      );
      continue;
    }

    try {
      final ok = await scheduler.scheduleReminder(
        id: reminder.id,
        title: reminder.title,
        note: reminder.note,
        triggerInstantsUtc: plan.instantsUtc,
        exhaustive: plan.exhaustive,
        exact: exactEffective,
        sound: settings.soundEnabled,
        vibrate: settings.vibrationEnabled,
      );
      if (!ok) {
        developer.log(
          '后台原生调度返回失败 id=${reminder.id}',
          name: 'reminder.nativeSync',
        );
      }
    } on Object catch (error) {
      developer.log(
        '后台原生调度异常 id=${reminder.id}',
        name: 'reminder.nativeSync',
        error: error,
      );
    }
  }
}
