import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

part 'database.g.dart';

@TableIndex(
  name: 'idx_reminders_enabled_next',
  columns: {#enabled, #nextTriggerUtc},
)
@DataClassName('ReminderRow')
class Reminders extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text().withLength(min: 1, max: 50)();
  TextColumn get note => text().nullable()();
  TextColumn get startLocal => text()();
  TextColumn get ruleJson => text()();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  IntColumn get nextTriggerUtc => integer().nullable()();
  IntColumn get lastTriggerUtc => integer().nullable()();
  TextColumn get lastError => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
}

@TableIndex(
  name: 'idx_completion_reminder_date_unique',
  columns: {#reminderId, #localDate},
  unique: true,
)
@TableIndex(name: 'idx_completion_local_date', columns: {#localDate})
@DataClassName('CompletionRecordRow')
class CompletionRecords extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get reminderId => integer()();
  TextColumn get localDate => text().withLength(min: 10, max: 10)();
  IntColumn get completedAtUtc => integer()();
  TextColumn get titleSnapshot => text().withLength(min: 1, max: 50)();
  TextColumn get noteSnapshot => text().nullable()();
  TextColumn get ruleSummary => text().nullable()();
}

@DriftDatabase(tables: <Type>[Reminders, CompletionRecords])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  AppDatabase.file(String path)
    : super(
        NativeDatabase(
          File(path),
          setup: (sqlite) {
            // 先设置 busy_timeout，避免多 isolate/原生 receiver 并发连接时立即报 SQLITE_BUSY。
            sqlite.execute('PRAGMA busy_timeout = 5000;');
            // 不在每次打开时切换 journal_mode。全应用只保留这一个 AppDatabase 实例，
            // 单连接串行访问，避免任何多连接日志模式切换风险。
          },
        ),
      );

  AppDatabase.memory() : super(NativeDatabase.memory());

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (Migrator m) async {
        await m.createAll();
        await _ensureCompletionIndices();
      },
      onUpgrade: (Migrator m, int from, int to) async {
        if (from < 2) {
          await m.addColumn(reminders, reminders.lastError);
        }
        if (from < 3) {
          await m.createTable(completionRecords);
        }
        await _ensureCompletionIndices();
      },
      beforeOpen: (OpeningDetails details) async {
        await customStatement('PRAGMA foreign_keys = ON');
      },
    );
  }

  Future<void> _ensureCompletionIndices() async {
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_completion_reminder_date_unique '
      'ON completion_records(reminder_id, local_date)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_completion_local_date '
      'ON completion_records(local_date)',
    );
  }
}
