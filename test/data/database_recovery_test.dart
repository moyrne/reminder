import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reminder/data/database.dart';
import 'package:reminder/data/database_opener.dart';
import 'package:reminder/data/reminder_repository.dart';
import 'package:reminder/domain/recurrence_calculator.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('reminder_db_recovery_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> seedManyRows(String path, int count) async {
    final db = AppDatabase.file(path);
    await db.customSelect('SELECT 1 FROM reminders LIMIT 1').get();
    final repo = ReminderRepository(db);
    final now = DateTime.now().toUtc();
    for (var i = 0; i < count; i++) {
      await repo.insert(
        Reminder(
          title: '行 $i',
          note: 'x' * 300,
          startLocal: wallDateTime(2027, 1, 1, 8),
          rule: RecurrenceRule.daily(),
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    await db.close();
  }

  test('首次打开新路径自动建库，健康库再次打开不会误隔离', () async {
    final path = '${tempDir.path}/reminder.sqlite';
    var recovered = 0;
    final db1 = await openHealthyAppDatabase(
      path,
      onRecoveredCorrupt: (_) => recovered++,
    );
    await ReminderRepository(db1).insert(
      Reminder(
        title: '保留提醒',
        startLocal: wallDateTime(2027, 1, 1, 8),
        rule: RecurrenceRule.daily(),
        createdAt: DateTime.now().toUtc(),
        updatedAt: DateTime.now().toUtc(),
      ),
    );
    await db1.close();

    final db2 = await openHealthyAppDatabase(
      path,
      onRecoveredCorrupt: (_) => recovered++,
    );
    final rows = await ReminderRepository(db2).getAll();
    expect(rows, hasLength(1));
    expect(rows.single.title, '保留提醒');
    expect(recovered, 0);
    await db2.close();
  });

  test('文件头损坏时隔离主文件及 wal/journal 伴随文件并重建干净可写库', () async {
    final path = '${tempDir.path}/reminder.sqlite';
    await seedManyRows(path, 40);

    File('$path-wal').writeAsBytesSync(<int>[0x99, 0x88, 0x77]);
    File('$path-journal').writeAsBytesSync(<int>[0x66, 0x55]);

    final raf = File(path).openSync(mode: FileMode.write);
    raf.setPositionSync(0);
    raf.writeFromSync(List<int>.filled(256, 0x41));
    raf.closeSync();

    final messages = <String>[];
    final db = await openHealthyAppDatabase(
      path,
      onRecoveredCorrupt: messages.add,
    );
    expect(messages, isNotEmpty);

    final dirFiles = tempDir.listSync().map((e) => e.path).toList();
    expect(dirFiles.where((p) => p.contains('.corrupt-')), isNotEmpty);
    expect(
      dirFiles.any((p) => p.contains('.corrupt-') && p.endsWith('-wal')),
      isTrue,
    );
    expect(
      File('$path-journal').existsSync(),
      isFalse,
      reason: '旧 -journal 不应残留在新库旁',
    );

    // 新库可正常写入新提醒（模拟用户截图里的吃VC场景）。
    final id = await ReminderRepository(db).insert(
      Reminder(
        title: '吃VC',
        startLocal: wallDateTime(2026, 12, 29, 12, 30),
        rule: RecurrenceRule.daily(),
        createdAt: DateTime.now().toUtc(),
        updatedAt: DateTime.now().toUtc(),
      ),
    );
    expect((await ReminderRepository(db).getById(id))!.title, '吃VC');
    await db.close();
  });

  test('文件头完好但内部 B-tree 页损坏时被 quick_check 捕获并自动重建', () async {
    final path = '${tempDir.path}/reminder.sqlite';
    await seedManyRows(path, 200);

    // 保留前 4096 字节文件头，破坏后续多段数据页。
    final file = File(path);
    final originalLength = file.lengthSync();
    final raf = file.openSync(mode: FileMode.write);
    for (var offset = 4096; offset < originalLength; offset += 8192) {
      raf.setPositionSync(offset);
      raf.writeFromSync(List<int>.filled(512, 0x00));
    }
    raf.closeSync();

    var rawSaysHealthy = false;
    try {
      final rawCheck = sql.sqlite3.open(path, mode: sql.OpenMode.readOnly);
      try {
        final quickResult = rawCheck.select('PRAGMA quick_check');
        rawSaysHealthy =
            quickResult.length == 1 && quickResult.first.values.first == 'ok';
      } finally {
        rawCheck.close();
      }
    } on Object {
      rawSaysHealthy = false;
    }
    expect(rawSaysHealthy, isFalse, reason: '测试构造的损坏应被 quick_check 判为不健康');

    var recovered = false;
    final db = await openHealthyAppDatabase(
      path,
      onRecoveredCorrupt: (_) => recovered = true,
    );
    expect(recovered, isTrue);
    expect(await ReminderRepository(db).getAll(), isEmpty);

    await ReminderRepository(db).insert(
      Reminder(
        title: '重建后新提醒',
        startLocal: wallDateTime(2026, 12, 29, 13),
        rule: RecurrenceRule.once(),
        createdAt: DateTime.now().toUtc(),
        updatedAt: DateTime.now().toUtc(),
      ),
    );
    final checkRows = await db.customSelect('PRAGMA integrity_check').get();
    expect(checkRows.map((r) => r.data.values.first), everyElement('ok'));
    await db.close();
  });
}
