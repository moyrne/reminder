import 'dart:async';
import 'dart:developer' as developer;

import 'package:reminder/application/schedule_planner.dart';
import 'package:reminder/application/settings_service.dart';

export 'package:reminder/application/schedule_planner.dart'
    show SchedulePlan, kScheduleHorizonCount;
import 'package:reminder/data/reminder_repository.dart';
import 'package:reminder/data/completion_repository.dart';
import 'package:reminder/domain/completion_record.dart';
import 'package:reminder/domain/cycle_state.dart';
import 'package:reminder/domain/recurrence_calculator.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:reminder/platform/notification_service.dart';
import 'package:reminder/platform/reminder_scheduler.dart';
import 'package:timezone/timezone.dart' as tz;

class ReminderValidationException implements Exception {
  const ReminderValidationException(this.errors);

  final List<String> errors;

  @override
  String toString() => errors.join('\n');
}

class ReminderOperationException implements Exception {
  const ReminderOperationException(this.message);

  final String message;

  @override
  String toString() => message;
}

class SaveReminderOutcome {
  const SaveReminderOutcome({required this.reminder, this.warning});

  final Reminder reminder;
  final String? warning;
}

class ReminderService {
  ReminderService({
    required this.repository,
    CompletionRepository? completionRepository,
    required this.scheduler,
    required this.notificationPermissions,
    required this.location,
    required this.settingsProvider,
    DateTime Function()? now,
    this._calculator = const RecurrenceCalculator(),
  }) : completionRepository =
           completionRepository ?? CompletionRepository(repository.database),
       _now = now ?? DateTime.now;

  final ReminderRepository repository;
  final CompletionRepository completionRepository;
  final ReminderScheduler scheduler;
  final NotificationPermissionGateway notificationPermissions;
  final AppSettings Function() settingsProvider;
  final DateTime Function() _now;
  final RecurrenceCalculator _calculator;
  final _AsyncMutex _mutex = _AsyncMutex();

  tz.Location location;

  static const int horizonCount = kScheduleHorizonCount;

  tz.TZDateTime get _nowInLocation =>
      tz.TZDateTime.from(_now().toUtc(), location);

  DateTime get _nowLocalWall {
    final n = _nowInLocation;
    return wallDateTime(n.year, n.month, n.day, n.hour, n.minute);
  }

  String todayLocalDateKey() {
    final n = _nowInLocation;
    return formatLocalDateKey(DateTime.utc(n.year, n.month, n.day));
  }

  SchedulePlan buildSchedulePlan(
    Reminder reminder, {
    Set<String> excludedLocalDates = const <String>{},
  }) {
    return computeSchedulePlan(
      reminder,
      _now().toUtc(),
      location,
      horizonCount: horizonCount,
      excludedLocalDates: excludedLocalDates,
    );
  }

  Future<SaveReminderOutcome> saveReminder({
    int? reminderId,
    required String title,
    String? note,
    required DateTime startLocal,
    required RecurrenceRule rule,
    bool enabled = true,
  }) {
    return _mutex.protect(() async {
      final nowUtc = _now().toUtc();
      final existing = reminderId == null
          ? null
          : await repository.getById(reminderId);
      if (reminderId != null && existing == null) {
        throw const ReminderOperationException('提醒不存在或已被删除');
      }

      final candidate = Reminder(
        id: existing?.id ?? 0,
        title: title.trim(),
        note: _cleanNote(note),
        startLocal: asWallDate(startLocal),
        rule: rule,
        enabled: enabled,
        lastTriggerUtc: existing?.lastTriggerUtc,
        createdAt: existing?.createdAt ?? nowUtc,
        updatedAt: nowUtc,
      );

      final errors = <String>{
        ..._calculator.validate(candidate, _nowLocalWall),
        if (candidate.title.length > 50) '标题最长 50 字',
      }.toList(growable: false);
      if (errors.isNotEmpty) {
        throw ReminderValidationException(errors);
      }

      return _persistAndSchedule(candidate, insert: existing == null);
    });
  }

  Future<void> setEnabled(Reminder reminder, bool enabled) {
    return _mutex.protect(() async {
      try {
        final current = await repository.getById(reminder.id) ?? reminder;
        if (current.enabled == enabled) return;

        if (!enabled) {
          final disabled = current.copyWith(
            enabled: false,
            updatedAt: _now().toUtc(),
            clearNextTrigger: true,
            clearLastError: true,
          );
          await repository.update(disabled);
          try {
            await scheduler.cancelReminder(current.id);
            await scheduler.cancelNotification(current.id);
          } on Object {
            await repository.updateSchedule(current.id, lastError: '已停用，取消失败');
            throw const ReminderOperationException('已停用，但未能取消原提醒');
          }
          return;
        }

        final candidate = current.copyWith(
          enabled: true,
          updatedAt: _now().toUtc(),
          clearLastError: true,
        );
        final errors = _calculator.validate(candidate, _nowLocalWall);
        if (errors.isNotEmpty) {
          throw ReminderValidationException(errors);
        }
        final outcome = await _persistAndSchedule(candidate, insert: false);
        if (outcome.warning != null && outcome.reminder.lastError != null) {
          throw ReminderOperationException(outcome.warning!);
        }
      } finally {
        await _syncRulesMirrorUnlocked();
      }
    });
  }

  /// 将原生快照记录的触发结果（lastTriggerMillis / nextTriggerMillis / autoDisabled）
  /// 在唯一数据库连接上合入 SQLite。可在前台定时器或回前台时安全重复调用。
  Future<void> syncFromNativeSnapshots() {
    return _mutex.protect(() async {
      await _syncFromNativeSnapshotsUnlocked();
      await _refreshStaleNextTriggersUnlocked();
      await _syncRulesMirrorUnlocked();
    });
  }

  /// 勾选或取消勾选“当前周期实例”：
  /// 未开始实例勾选后取消本次通知；已提醒实例勾选只记完成不动通知。
  /// 完成记录绑定实例原定日期而非操作当天日期。返回需要向用户展示的提示文案。
  Future<String?> setCurrentCycleCompleted(Reminder reminder, bool completed) {
    return _mutex.protect(() async {
      try {
        final current = await repository.getById(reminder.id) ?? reminder;
        final nowUtc = _now().toUtc();
        final completedDates = await completionRepository
            .getCompletionDatesForReminder(current.id);
        final cycle = computeCycleState(
          current,
          nowUtc,
          location,
          completedDates,
          refreshMinutes: settingsProvider().refreshMinutes,
        );
        final dateKey = cycle.instanceDateKey;
        final scheduledUtc = cycle.scheduledUtc;
        if (dateKey == null || scheduledUtc == null) {
          return '当前没有可操作的提醒';
        }
        final instanceLabel = _formatInstanceLabel(scheduledUtc, location);

        if (completed) {
          if (!cycle.isChecked) {
            await completionRepository.markCompleted(
              reminder: current,
              localDate: dateKey,
              completedAtUtc: nowUtc,
            );
          }
          var nextTrigger = current.nextTriggerUtc;
          if (current.enabled) {
            final excluded = await _excludedDatesForReminderUnlocked(
              current.id,
            );
            final synced = await _syncOneReminderUnlocked(current, excluded);
            nextTrigger = synced.nextTriggerUtc;
          }
          final nextLabel = nextTrigger == null
              ? null
              : _formatInstanceLabel(nextTrigger, location);
          if (scheduledUtc.isAfter(nowUtc)) {
            return nextLabel != null
                ? '已取消本次通知（原定 $instanceLabel），下次通知：$nextLabel'
                : '已取消本次通知（原定 $instanceLabel），后续无待触发通知';
          }
          return nextLabel != null
              ? '已确认 $instanceLabel 的提醒，下次通知：$nextLabel'
              : '已确认 $instanceLabel 的提醒';
        }

        await completionRepository.unmarkCompleted(current.id, dateKey);
        return await _restoreAfterUnmarkUnlocked(current.id, scheduledUtc);
      } finally {
        await _syncRulesMirrorUnlocked();
      }
    });
  }

  /// 日历页撤销某条完成记录：删除记录并恢复对应提醒（若仍存在）的排程。
  Future<String?> undoCompletionRecord(CompletionRecord record) {
    return _mutex.protect(() async {
      String? message;
      try {
        await completionRepository.unmarkCompleted(
          record.reminderId,
          record.localDate,
        );
        final current = await repository.getById(record.reminderId);
        if (current != null) {
          message = await _restoreAfterUnmarkUnlocked(
            current.id,
            _instanceUtcForDateKey(current, record.localDate),
          );
        }
      } finally {
        await _syncRulesMirrorUnlocked();
      }
      return message;
    });
  }

  Future<String?> _restoreAfterUnmarkUnlocked(
    int reminderId,
    DateTime? unmarkedTriggerUtc,
  ) async {
    final current = await repository.getById(reminderId);
    if (current == null) return null;
    final nowUtc = _now().toUtc();
    if (current.enabled) {
      final excluded = await _excludedDatesForReminderUnlocked(reminderId);
      final synced = await _syncOneReminderUnlocked(current, excluded);
      if (unmarkedTriggerUtc != null &&
          unmarkedTriggerUtc.isAfter(nowUtc) &&
          synced.nextTriggerUtc?.millisecondsSinceEpoch ==
              unmarkedTriggerUtc.toUtc().millisecondsSinceEpoch) {
        return '已恢复本次通知：'
            '${_formatInstanceLabel(unmarkedTriggerUtc, location)}';
      }
      if (current.rule.type == RecurrenceType.once &&
          unmarkedTriggerUtc != null &&
          !unmarkedTriggerUtc.isAfter(nowUtc)) {
        return '已取消完成标记；原提醒时间已过，请修改时间后再启用';
      }
      return null;
    }
    if (current.rule.type == RecurrenceType.once) {
      if (unmarkedTriggerUtc != null && unmarkedTriggerUtc.isAfter(nowUtc)) {
        final enabledCandidate = current.copyWith(
          enabled: true,
          updatedAt: nowUtc,
          clearLastError: true,
        );
        await repository.update(enabledCandidate);
        await _syncOneReminderUnlocked(enabledCandidate, const <String>{});
        return '已恢复本次通知：'
            '${_formatInstanceLabel(unmarkedTriggerUtc, location)}';
      }
      return '已取消完成标记；原提醒时间已过，请修改时间后再启用';
    }
    return null;
  }

  Future<Reminder> _syncOneReminderUnlocked(
    Reminder reminder,
    Set<String> excludedLocalDates, [
    bool? knownExactEffective,
  ]) async {
    if (!reminder.enabled) {
      await _tryCancelNative(reminder.id);
      return (await repository.getById(reminder.id)) ?? reminder;
    }

    final settings = settingsProvider();
    var exactEffective = knownExactEffective ?? false;
    if (knownExactEffective == null && settings.exactEnabled) {
      try {
        exactEffective = await scheduler.canScheduleExactAlarms();
      } on Object {
        exactEffective = false;
      }
    }

    final plan = buildSchedulePlan(
      reminder,
      excludedLocalDates: excludedLocalDates,
    );
    if (plan.instantsUtc.isEmpty) {
      if (reminder.rule.type == RecurrenceType.once &&
          excludedLocalDates.isNotEmpty) {
        // 一次性提醒因勾选完成而取消本次：保留 enabled 状态以便区分停用并无损恢复。
        await repository.updateSchedule(
          reminder.id,
          clearNextTrigger: true,
          clearLastError: true,
        );
        try {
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
        } on Object {
          await _tryCancelNative(reminder.id);
        }
      } else {
        await repository.updateSchedule(
          reminder.id,
          enabled: false,
          clearNextTrigger: true,
          clearLastError: true,
        );
        await _tryCancelNative(reminder.id);
      }
      return (await repository.getById(reminder.id)) ?? reminder;
    }

    final nextChanged =
        reminder.nextTriggerUtc?.toUtc().millisecondsSinceEpoch !=
        plan.first!.millisecondsSinceEpoch;
    if (nextChanged ||
        reminder.lastError != null ||
        reminder.nextTriggerUtc == null) {
      await repository.updateSchedule(
        reminder.id,
        nextTriggerUtc: plan.first,
        clearLastError: true,
      );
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
        await repository.updateSchedule(reminder.id, lastError: '提醒开启失败');
      }
    } on Object {
      await repository.updateSchedule(reminder.id, lastError: '提醒开启失败');
    }
    return (await repository.getById(reminder.id)) ?? reminder;
  }

  Future<SaveReminderOutcome> retrySchedule(int id) {
    return _mutex.protect(() async {
      final current = await repository.getById(id);
      if (current == null) {
        throw const ReminderOperationException('提醒已被删除');
      }
      if (!current.enabled) {
        await repository.updateSchedule(
          id,
          enabled: false,
          clearNextTrigger: true,
          clearLastError: true,
        );
        await scheduler.cancelReminder(id);
        return SaveReminderOutcome(reminder: (await repository.getById(id))!);
      }
      final candidate = current.copyWith(
        updatedAt: _now().toUtc(),
        clearLastError: true,
      );
      final errors = _calculator.validate(candidate, _nowLocalWall);
      if (errors.isNotEmpty) {
        throw ReminderValidationException(errors);
      }
      return _persistAndSchedule(candidate, insert: false);
    });
  }

  Future<void> deleteReminder(int id) {
    return _mutex.protect(() async {
      Object? cancelError;
      try {
        await scheduler.cancelReminder(id);
      } on Object catch (error) {
        cancelError = error;
      }

      await repository.delete(id);
      await _syncRulesMirrorUnlocked();

      try {
        await scheduler.cancelNotification(id);
      } on Object {
        // Deleting the row must not fail because notification cleanup failed.
      }

      if (cancelError != null) {
        developer.log('删除提醒后取消系统闹钟失败，安排后台补偿', error: cancelError);
        try {
          await scheduler.scheduleMaintenanceSync(delayMs: 1000);
        } on Object {
          // Best-effort compensation.
        }
      }
    });
  }

  /// Recomputes every reminder from its original anchor in the current location.
  /// Safe to run repeatedly after reboot, time/timezone changes, or app updates.
  Future<void> synchronizeAll() {
    return _mutex.protect(() async {
      await _syncFromNativeSnapshotsUnlocked();
      try {
        await scheduler.initialize();
      } on Object {
        // Native receiver also creates channels before showing notifications.
      }

      var exactEffective = false;
      if (settingsProvider().exactEnabled) {
        try {
          exactEffective = await scheduler.canScheduleExactAlarms();
        } on Object {
          exactEffective = false;
        }
      }

      final all = await repository.getAll();
      final todayKey = todayLocalDateKey();
      final completedDatesByReminder = await completionRepository
          .getCompletionDatesByReminder();

      for (final reminder in all) {
        final completedDates =
            completedDatesByReminder[reminder.id] ?? const <String>{};
        await _syncOneReminderUnlocked(
          reminder,
          _futureExcludedDatesForCompleted(completedDates, todayKey),
          exactEffective,
        );
      }

      await _syncRulesMirrorUnlocked();
    });
  }

  Future<SaveReminderOutcome> _persistAndSchedule(
    Reminder candidate, {
    required bool insert,
  }) async {
    try {
      return await _persistAndScheduleInner(candidate, insert: insert);
    } finally {
      await _syncRulesMirrorUnlocked();
    }
  }

  Future<SaveReminderOutcome> _persistAndScheduleInner(
    Reminder candidate, {
    required bool insert,
  }) async {
    final nowUtc = _now().toUtc();
    final excludedDates = candidate.id > 0
        ? await _excludedDatesForReminderUnlocked(candidate.id)
        : const <String>{};
    final plan = candidate.enabled
        ? buildSchedulePlan(candidate, excludedLocalDates: excludedDates)
        : null;

    var persisted = candidate.copyWith(
      nextTriggerUtc: plan?.first,
      updatedAt: nowUtc,
      clearNextTrigger: plan == null || plan.instantsUtc.isEmpty,
      clearLastError: true,
    );

    if (insert) {
      final id = await repository.insert(persisted);
      persisted = persisted.copyWith(id: id);
    } else {
      await repository.update(persisted);
    }

    if (!persisted.enabled || plan == null || plan.instantsUtc.isEmpty) {
      if (persisted.enabled && plan != null && plan.instantsUtc.isEmpty) {
        persisted = persisted.copyWith(enabled: false, clearNextTrigger: true);
        await repository.updateSchedule(
          persisted.id,
          enabled: false,
          clearNextTrigger: true,
        );
      }
      try {
        await scheduler.cancelReminder(persisted.id);
        await scheduler.cancelNotification(persisted.id);
        return SaveReminderOutcome(reminder: persisted);
      } on Object {
        await repository.updateSchedule(persisted.id, lastError: '取消提醒失败');
        return SaveReminderOutcome(
          reminder: (await repository.getById(persisted.id)) ?? persisted,
          warning: '提醒已保存，但取消原提醒失败',
        );
      }
    }

    final settings = settingsProvider();
    var exactAvailable = false;
    if (settings.exactEnabled) {
      try {
        exactAvailable = await scheduler.canScheduleExactAlarms();
      } on Object {
        exactAvailable = false;
      }
    }

    try {
      // Explicitly cancel the previous PendingIntent before registering the new one.
      await scheduler.cancelReminder(persisted.id);
      final scheduled = await scheduler.scheduleReminder(
        id: persisted.id,
        title: persisted.title,
        note: persisted.note,
        triggerInstantsUtc: plan.instantsUtc,
        exhaustive: plan.exhaustive,
        exact: exactAvailable,
        sound: settings.soundEnabled,
        vibrate: settings.vibrationEnabled,
      );
      if (!scheduled) {
        throw StateError('系统闹钟注册返回失败');
      }
    } on Object {
      await repository.updateSchedule(persisted.id, lastError: '提醒开启失败');
      final failed = (await repository.getById(persisted.id)) ?? persisted;
      return SaveReminderOutcome(
        reminder: failed,
        warning: '提醒已保存，但开启提醒失败，可在首页点击“重试”',
      );
    }

    persisted = persisted.copyWith(clearLastError: true);
    var granted = true;
    try {
      granted = await notificationPermissions.areNotificationsEnabled();
    } on Object {
      granted = true;
    }

    String? warning;
    if (!granted) {
      warning = '提醒已保存，但通知权限未开启，当前无法收到提醒';
    } else if (settings.exactEnabled && !exactAvailable) {
      warning = '提醒已保存，但未开启准时提醒权限，可能延迟';
    }
    return SaveReminderOutcome(reminder: persisted, warning: warning);
  }

  /// 主数据库连接串行调用（必须已在 _mutex 内）。
  Future<void> _syncFromNativeSnapshotsUnlocked() async {
    final snapshots = await scheduler.getScheduledReminders();
    for (final snap in snapshots) {
      final id = (snap['id'] as num?)?.toInt() ?? 0;
      if (id <= 0) continue;
      final existing = await repository.getById(id);
      if (existing == null) continue;

      final nextMs = (snap['nextTriggerMillis'] as num?)?.toInt() ?? 0;
      final lastMs = (snap['lastTriggerMillis'] as num?)?.toInt() ?? 0;
      final autoDisabled = snap['autoDisabled'] == true;
      final prevLastMs = existing.lastTriggerUtc?.millisecondsSinceEpoch ?? 0;
      final hasNewFire = lastMs > prevLastMs && lastMs > 0;

      if (autoDisabled && existing.enabled) {
        await repository.updateSchedule(
          id,
          enabled: false,
          clearNextTrigger: true,
          lastTriggerUtc: lastMs > 0
              ? DateTime.fromMillisecondsSinceEpoch(lastMs, isUtc: true)
              : null,
          clearLastError: true,
        );
      } else if (hasNewFire) {
        await repository.updateSchedule(
          id,
          lastTriggerUtc: DateTime.fromMillisecondsSinceEpoch(
            lastMs,
            isUtc: true,
          ),
          nextTriggerUtc: nextMs > 0
              ? DateTime.fromMillisecondsSinceEpoch(nextMs, isUtc: true)
              : null,
          clearLastError: true,
        );
      }
    }
  }

  /// 将最新数据库规则原子同步到 SharedPreferences 规则镜像（尽力而为，不影响主操作）。
  Future<void> _syncRulesMirrorUnlocked() async {
    try {
      final all = await repository.getAll();
      final todayKey = todayLocalDateKey();
      final completedDatesByReminder = await completionRepository
          .getCompletionDatesByReminder();
      await scheduler.replaceReminderRules(
        all
            .map((r) {
              final completedDates =
                  completedDatesByReminder[r.id] ?? const <String>{};
              final excluded = _futureExcludedDatesForCompleted(
                completedDates,
                todayKey,
              ).toList(growable: false)..sort();
              return reminderToMirrorMap(r, excludedLocalDates: excluded);
            })
            .toList(growable: false),
      );
    } on Object catch (error) {
      developer.log('更新原生规则镜像失败', name: 'reminder.mirror', error: error);
    }
  }

  Future<Set<String>> _excludedDatesForReminderUnlocked(int reminderId) async {
    final completed = await completionRepository.getCompletionDatesForReminder(
      reminderId,
    );
    return _futureExcludedDatesForCompleted(completed, todayLocalDateKey());
  }

  static Set<String> _futureExcludedDatesForCompleted(
    Set<String> completedDates,
    String todayKey,
  ) {
    return <String>{
      for (final date in completedDates)
        if (date.compareTo(todayKey) >= 0) date,
    };
  }

  Future<void> _refreshStaleNextTriggersUnlocked() async {
    final nowUtc = _now().toUtc();
    final enabledReminders = await repository.getEnabled();
    final todayKey = todayLocalDateKey();
    final completedDatesByReminder = await completionRepository
        .getCompletionDatesByReminder();
    for (final reminder in enabledReminders) {
      final next = reminder.nextTriggerUtc;
      if (next != null && next.isAfter(nowUtc)) continue;
      final completedDates =
          completedDatesByReminder[reminder.id] ?? const <String>{};
      final cycle = computeCycleState(
        reminder,
        nowUtc,
        location,
        completedDates,
        refreshMinutes: settingsProvider().refreshMinutes,
      );
      if (cycle.status == CycleStatus.completed ||
          cycle.status == CycleStatus.skippedUpcoming) {
        continue;
      }
      await _syncOneReminderUnlocked(
        reminder,
        _futureExcludedDatesForCompleted(completedDates, todayKey),
      );
    }
  }

  DateTime? _instanceUtcForDateKey(Reminder reminder, String dateKey) {
    final date = DateTime.tryParse('${dateKey}T00:00:00Z');
    if (date == null) return null;
    return tz.TZDateTime(
      location,
      date.year,
      date.month,
      date.day,
      reminder.startLocal.hour,
      reminder.startLocal.minute,
    ).toUtc();
  }

  static String _formatInstanceLabel(DateTime utc, tz.Location location) {
    final z = tz.TZDateTime.from(utc.toUtc(), location);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${z.month}月${z.day}日 ${two(z.hour)}:${two(z.minute)}';
  }

  Future<void> _tryCancelNative(int id) async {
    try {
      await scheduler.cancelReminder(id);
    } on Object {
      // Retried on next reconciliation.
    }
  }

  static String? _cleanNote(String? note) {
    final value = note?.trim();
    return value == null || value.isEmpty ? null : value;
  }
}

class _AsyncMutex {
  Future<void> _tail = Future<void>.value();

  Future<T> protect<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(await action());
      } on Object catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }
}
