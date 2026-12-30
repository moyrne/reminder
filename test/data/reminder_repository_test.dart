import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:reminder/data/database.dart';
import 'package:reminder/data/completion_repository.dart';
import 'package:reminder/data/reminder_repository.dart';
import 'package:reminder/domain/recurrence_calculator.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late ReminderRepository repo;

  Reminder makeReminder({
    required String title,
    required DateTime start,
    bool enabled = true,
    DateTime? next,
    RecurrenceRule? rule,
  }) {
    final now = DateTime.now().toUtc();
    return Reminder(
      title: title,
      startLocal: start,
      rule: rule ?? RecurrenceRule.daily(),
      enabled: enabled,
      nextTriggerUtc: next,
      createdAt: now,
      updatedAt: now,
    );
  }

  setUp(() {
    db = AppDatabase.memory();
    repo = ReminderRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('增删改查、启用优先与下一次时间升序排序正确', () async {
    final now = DateTime.utc(2027, 1, 1, 12);
    final lateEnabled = await repo.insert(
      makeReminder(
        title: '较晚启用',
        start: wallDateTime(2027, 1, 1, 12, 0),
        next: now.add(const Duration(hours: 5)),
      ),
    );
    final earlyEnabled = await repo.insert(
      makeReminder(
        title: '较早启用',
        start: wallDateTime(2027, 1, 1, 13, 0),
        next: now.add(const Duration(hours: 1)),
      ),
    );
    final nullNextEnabled = await repo.insert(
      makeReminder(
        title: '无下次时间',
        start: wallDateTime(2027, 1, 1, 14, 0),
        enabled: true,
      ),
    );
    final disabled = await repo.insert(
      makeReminder(
        title: '已停用',
        start: wallDateTime(2027, 1, 1, 11, 0),
        enabled: false,
        next: now.add(const Duration(minutes: 1)),
      ),
    );

    final items = await repo.getAll();
    expect(items.map((e) => e.id).toList(), <int>[
      earlyEnabled,
      lateEnabled,
      nullNextEnabled,
      disabled,
    ]);
    expect(items.first.note, isNull);

    final fetched = await repo.getById(earlyEnabled);
    expect(fetched, isNotNull);
    expect(fetched!.startLocal, wallDateTime(2027, 1, 1, 13, 0));
    expect(fetched.startLocal.isUtc, isTrue);

    await repo.update(fetched.copyWith(title: '  改后标题  ', note: '  备注  '));
    final updated = await repo.getById(earlyEnabled);
    expect(updated!.title, '改后标题');
    expect(updated.note, '备注');

    await repo.delete(disabled);
    expect(await repo.getById(disabled), isNull);
    expect((await repo.getEnabled()).length, 3);
  });

  test('启用状态更新与流式刷新', () async {
    final id = await repo.insert(
      makeReminder(title: '流测试', start: wallDateTime(2027, 1, 2, 9)),
    );
    final stream = repo.watchAll();
    final futureFirst = stream.first;
    final first = await futureFirst;
    expect(first.single.id, id);

    await repo.updateSchedule(
      id,
      enabled: false,
      clearNextTrigger: true,
      lastError: '测试错误',
    );
    final after = await repo.getById(id);
    expect(after!.enabled, isFalse);
    expect(after.nextTriggerUtc, isNull);
    expect(after.lastError, '测试错误');
  });

  test('损坏的周期 JSON 和损坏时间安全降级并自动停用', () async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final id = await db
        .into(db.reminders)
        .insert(
          RemindersCompanion(
            title: const Value('损坏规则'),
            startLocal: const Value('2027-01-01T09:00:00'),
            ruleJson: const Value('{broken-json'),
            enabled: const Value(true),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );

    final list = await repo.watchAll().first;
    expect(list.single.title, '损坏规则');
    expect(list.single.enabled, isFalse);
    expect(list.single.lastError, corruptRuleErrorMessage);

    await Future<void>.delayed(const Duration(milliseconds: 50));
    final rawRow = await (db.select(
      db.reminders,
    )..where((t) => t.id.equals(id))).getSingle();
    expect(rawRow.enabled, isFalse);

    final badTimeId = await db
        .into(db.reminders)
        .insert(
          RemindersCompanion(
            title: const Value('损坏时间'),
            startLocal: const Value('not-a-date'),
            ruleJson: Value(RecurrenceRule.once().toJsonString()),
            enabled: const Value(true),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    await repo.getAll();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final badTimeRow = await (db.select(
      db.reminders,
    )..where((t) => t.id.equals(badTimeId))).getSingle();
    expect(badTimeRow.enabled, isFalse);
    expect(badTimeRow.lastError, invalidStartTimeErrorMessage);
  });

  test('数据库从 v1 升级到 v2 保留已有数据并补齐 last_error', () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'reminder_migration_',
    );
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });
    final file = File('${tempDir.path}/legacy_v1.sqlite');

    final legacy = sqlite.sqlite3.open(file.path);
    legacy.execute('''
      CREATE TABLE reminders (
        id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        note TEXT NULL,
        start_local TEXT NOT NULL,
        rule_json TEXT NOT NULL,
        enabled INTEGER NOT NULL DEFAULT 1 CHECK (enabled IN (0, 1)),
        next_trigger_utc INTEGER NULL,
        last_trigger_utc INTEGER NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    legacy.execute(
      'CREATE INDEX idx_reminders_enabled_next ON reminders (enabled, next_trigger_utc)',
    );
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    legacy.execute(
      'INSERT INTO reminders (title, note, start_local, rule_json, enabled, next_trigger_utc, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, 1, ?, ?, ?)',
      <Object?>[
        '升级前提醒',
        '保留备注',
        '2027-01-01T08:30:00',
        RecurrenceRule.daily().toJsonString(),
        nowMs + 3600000,
        nowMs,
        nowMs,
      ],
    );
    legacy.execute('PRAGMA user_version = 1;');
    legacy.close();

    final migratedDb = AppDatabase.file(file.path);
    final migratedRepo = ReminderRepository(migratedDb);
    final items = await migratedRepo.getAll();
    expect(items, hasLength(1));
    expect(items.single.title, '升级前提醒');
    expect(items.single.note, '保留备注');
    expect(items.single.lastError, isNull);
    expect(items.single.startLocal, wallDateTime(2027, 1, 1, 8, 30));
    await migratedDb.close();

    final verify = sqlite.sqlite3.open(file.path);
    final version = verify.select('PRAGMA user_version').first.values.first;
    expect(version, 3);
    final completionTables = verify.select(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='completion_records'",
    );
    expect(completionTables, hasLength(1));
    final columns = verify.select('PRAGMA table_info(reminders)');
    expect(columns.map((r) => r['name']), contains('last_error'));
    verify.close();
  });

  test('从 v2（v0.1.1）数据库升级到 v3 保留原提醒并可读写完成记录', () async {
    final dir = Directory.systemTemp.createTempSync('reminder_v2_upgrade_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/reminder.sqlite');

    final legacy = sqlite.sqlite3.open(file.path);
    legacy.execute('''
      CREATE TABLE reminders (
        id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        note TEXT NULL,
        start_local TEXT NOT NULL,
        rule_json TEXT NOT NULL,
        enabled INTEGER NOT NULL DEFAULT 1,
        next_trigger_utc INTEGER NULL,
        last_trigger_utc INTEGER NULL,
        last_error TEXT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    legacy.execute(
      'INSERT INTO reminders (title, note, start_local, rule_json, enabled, next_trigger_utc, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, 1, ?, ?, ?)',
      <Object?>[
        '吃VC',
        '午饭后',
        '2026-12-30T12:30:00',
        RecurrenceRule.daily().toJsonString(),
        nowMs + 3600000,
        nowMs,
        nowMs,
      ],
    );
    legacy.execute('PRAGMA user_version = 2;');
    legacy.close();

    final migrated = AppDatabase.file(file.path);
    final rRepo = ReminderRepository(migrated);
    final items = await rRepo.getAll();
    expect(items, hasLength(1));
    expect(items.single.title, '吃VC');
    expect(items.single.enabled, isTrue);
    expect(
      items.single.nextTriggerUtc?.millisecondsSinceEpoch,
      nowMs + 3600000,
    );

    final cRepo = CompletionRepository(migrated);
    await cRepo.markCompleted(
      reminder: items.single,
      localDate: '2026-12-29',
      completedAtUtc: DateTime.fromMillisecondsSinceEpoch(nowMs, isUtc: true),
    );
    await cRepo.markCompleted(
      reminder: items.single,
      localDate: '2026-12-29',
      completedAtUtc: DateTime.fromMillisecondsSinceEpoch(
        nowMs + 1000,
        isUtc: true,
      ),
    );
    final rows = await cRepo.getCompletionsForDate('2026-12-29');
    expect(rows, hasLength(1));
    expect(rows.single.titleSnapshot, '吃VC');

    final versionRow = await migrated.customSelect('PRAGMA user_version').get();
    expect(versionRow.single.data.values.first, 3);
    await migrated.close();
  });
}
