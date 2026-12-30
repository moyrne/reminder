import 'dart:async';

import 'package:drift/drift.dart';
import 'package:reminder/data/database.dart';
import 'package:reminder/domain/recurrence_calculator.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';

const String corruptRuleErrorMessage = '周期规则数据损坏，请编辑后重新保存';
const String invalidStartTimeErrorMessage = '提醒时间数据异常，请编辑后重新保存';

class ReminderRepository {
  ReminderRepository(this._db);

  final AppDatabase _db;
  final Set<int> _repairingIds = <int>{};

  AppDatabase get database => _db;

  Stream<Reminder?> watchById(int id) {
    return (_db.select(
      _db.reminders,
    )..where((t) => t.id.equals(id))).watchSingleOrNull().map((row) {
      if (row == null) return null;
      _repairCorruptedRows(<ReminderRow>[row]);
      return _rowToDomain(row);
    });
  }

  Stream<List<Reminder>> watchAll() {
    return (_db.select(_db.reminders)).watch().map((rows) {
      _repairCorruptedRows(rows);
      return _mapAndSort(rows);
    });
  }

  Future<List<Reminder>> getAll() async {
    final rows = await _db.select(_db.reminders).get();
    _repairCorruptedRows(rows);
    return _mapAndSort(rows);
  }

  Future<List<Reminder>> getEnabled() async {
    final rows = await (_db.select(
      _db.reminders,
    )..where((t) => t.enabled.equals(true))).get();
    _repairCorruptedRows(rows);
    return _mapAndSort(rows.where((row) => row.enabled).toList());
  }

  Future<Reminder?> getById(int id) async {
    final row = await (_db.select(
      _db.reminders,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    _repairCorruptedRows(<ReminderRow>[row]);
    return _rowToDomain(row);
  }

  Future<int> insert(Reminder reminder) {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    return _db
        .into(_db.reminders)
        .insert(
          RemindersCompanion(
            title: Value(reminder.title.trim()),
            note: Value(_normalizeNote(reminder.note)),
            startLocal: Value(encodeWallDateTime(reminder.startLocal)),
            ruleJson: Value(reminder.rule.toJsonString()),
            enabled: Value(reminder.enabled),
            nextTriggerUtc: Value(_toEpochMs(reminder.nextTriggerUtc)),
            lastTriggerUtc: Value(_toEpochMs(reminder.lastTriggerUtc)),
            lastError: Value(reminder.lastError),
            createdAt: Value(
              reminder.createdAt.toUtc().millisecondsSinceEpoch == 0
                  ? nowMs
                  : reminder.createdAt.toUtc().millisecondsSinceEpoch,
            ),
            updatedAt: Value(_toEpochMs(reminder.updatedAt) ?? nowMs),
          ),
        );
  }

  Future<void> update(Reminder reminder) async {
    await (_db.update(
      _db.reminders,
    )..where((t) => t.id.equals(reminder.id))).write(
      RemindersCompanion(
        title: Value(reminder.title.trim()),
        note: Value(_normalizeNote(reminder.note)),
        startLocal: Value(encodeWallDateTime(reminder.startLocal)),
        ruleJson: Value(reminder.rule.toJsonString()),
        enabled: Value(reminder.enabled),
        nextTriggerUtc: Value(_toEpochMs(reminder.nextTriggerUtc)),
        lastTriggerUtc: Value(_toEpochMs(reminder.lastTriggerUtc)),
        lastError: Value(reminder.lastError),
        updatedAt: Value(reminder.updatedAt.toUtc().millisecondsSinceEpoch),
      ),
    );
  }

  Future<void> updateSchedule(
    int id, {
    DateTime? nextTriggerUtc,
    bool clearNextTrigger = false,
    String? lastError,
    bool clearLastError = false,
    bool? enabled,
    DateTime? lastTriggerUtc,
    bool clearLastTrigger = false,
  }) async {
    final companion = RemindersCompanion(
      nextTriggerUtc: clearNextTrigger
          ? const Value<int?>(null)
          : nextTriggerUtc == null
          ? const Value.absent()
          : Value(_toEpochMs(nextTriggerUtc)),
      lastTriggerUtc: clearLastTrigger
          ? const Value<int?>(null)
          : lastTriggerUtc == null
          ? const Value.absent()
          : Value(_toEpochMs(lastTriggerUtc)),
      lastError: clearLastError
          ? const Value<String?>(null)
          : lastError == null
          ? const Value.absent()
          : Value(lastError),
      enabled: enabled == null ? const Value.absent() : Value(enabled),
      updatedAt: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
    );
    await (_db.update(
      _db.reminders,
    )..where((t) => t.id.equals(id))).write(companion);
  }

  Future<void> delete(int id) async {
    await (_db.delete(_db.reminders)..where((t) => t.id.equals(id))).go();
  }

  List<Reminder> _mapAndSort(List<ReminderRow> rows) {
    final items = rows.map(_rowToDomain).toList();
    items.sort((a, b) {
      if (a.enabled != b.enabled) return a.enabled ? -1 : 1;
      final aNext = a.nextTriggerUtc;
      final bNext = b.nextTriggerUtc;
      if (aNext == null && bNext == null) return b.id.compareTo(a.id);
      if (aNext == null) return 1;
      if (bNext == null) return -1;
      final cmp = aNext.compareTo(bNext);
      return cmp != 0 ? cmp : b.id.compareTo(a.id);
    });
    return items;
  }

  Reminder _rowToDomain(ReminderRow row) {
    var lastError = row.lastError;
    var corrupted = false;
    RecurrenceRule rule;
    try {
      rule = RecurrenceRule.fromJsonString(row.ruleJson);
    } on Object {
      corrupted = true;
      rule = RecurrenceRule.once();
      lastError = corruptRuleErrorMessage;
    }

    var startLocal = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    try {
      final parsed = DateTime.parse(row.startLocal);
      startLocal = asWallDate(parsed);
    } on Object {
      if (!corrupted) {
        corrupted = true;
        lastError = invalidStartTimeErrorMessage;
      }
    }

    return Reminder(
      id: row.id,
      title: row.title,
      note: row.note,
      startLocal: startLocal,
      rule: rule,
      enabled: row.enabled && !corrupted,
      nextTriggerUtc: row.nextTriggerUtc == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              row.nextTriggerUtc!,
              isUtc: true,
            ),
      lastTriggerUtc: row.lastTriggerUtc == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              row.lastTriggerUtc!,
              isUtc: true,
            ),
      lastError: lastError,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row.createdAt,
        isUtc: true,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        row.updatedAt,
        isUtc: true,
      ),
    );
  }

  void _repairCorruptedRows(List<ReminderRow> rows) {
    for (final row in rows) {
      final parsed = _rowToDomain(row);
      final shouldRepair = row.enabled && !parsed.enabled;
      if (!shouldRepair || !_repairingIds.add(row.id)) continue;
      unawaited(
        updateSchedule(
          row.id,
          enabled: false,
          clearNextTrigger: true,
          lastError: parsed.lastError,
        ).whenComplete(() => _repairingIds.remove(row.id)),
      );
    }
  }

  static String? _normalizeNote(String? note) {
    final trimmed = note?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static int? _toEpochMs(DateTime? value) =>
      value?.toUtc().millisecondsSinceEpoch;
}

String encodeWallDateTime(DateTime value) {
  final wall = asWallDate(value);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${wall.year.toString().padLeft(4, '0')}-${two(wall.month)}-${two(wall.day)}'
      'T${two(wall.hour)}:${two(wall.minute)}:00';
}
