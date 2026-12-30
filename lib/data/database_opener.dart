import 'dart:io';

import 'package:reminder/data/database.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

/// 判断异常是否为 SQLite 文件结构损坏（SQLITE_CORRUPT=11 / SQLITE_NOTADB=26）。
bool isSqliteCorruptionError(Object error) {
  if (error is! sql.SqliteException) return false;
  final text = error.toString().toLowerCase();
  return text.contains('(code 11)') ||
      text.contains('(code 26)') ||
      text.contains('malformed') ||
      text.contains('not a database') ||
      text.contains('file is not a database');
}

/// 把损坏的数据库主文件与所有日志/共享内存伴随文件一起重命名隔离，
/// 防止旧 -journal/-wal 在新库创建时被回放再次污染新库。返回备份文件路径列表。
List<String> quarantineCorruptedDatabaseFiles(String dbPath) {
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final backedUp = <String>[];
  var counter = 0;

  for (final suffix in const <String>['', '-wal', '-shm', '-journal']) {
    final source = File('$dbPath$suffix');
    if (!source.existsSync()) continue;

    var targetPath = '$dbPath.corrupt-$stamp$suffix';
    while (File(targetPath).existsSync()) {
      counter++;
      targetPath = '$dbPath.corrupt-$stamp-$counter$suffix';
    }
    source.renameSync(targetPath);
    backedUp.add(targetPath);
  }
  return backedUp;
}

bool _passesQuickCheck(String dbPath) {
  try {
    final db = sql.sqlite3.open(dbPath, mode: sql.OpenMode.readOnly);
    try {
      final rows = db.select('PRAGMA quick_check');
      return rows.length == 1 && rows.first.values.first == 'ok';
    } finally {
      db.close();
    }
  } on Object {
    return false;
  }
}

/// 唯一的 AppDatabase 打开入口（仅主 Dart 引擎调用）：
/// 1. 先串行只读 `PRAGMA quick_check`；损坏则连同 -wal/-shm/-journal 一起隔离。
/// 2. 创建并打开唯一的 `AppDatabase` 实例并做一次真实查询验证。
/// 3. 若仍遇到 SQLite 损坏异常，关闭连接、隔离文件后再重建一次。
Future<AppDatabase> openHealthyAppDatabase(
  String dbPath, {
  void Function(String message)? onRecoveredCorrupt,
}) async {
  await File(dbPath).parent.create(recursive: true);

  if (File(dbPath).existsSync() && !_passesQuickCheck(dbPath)) {
    final backups = quarantineCorruptedDatabaseFiles(dbPath);
    onRecoveredCorrupt?.call('检测到数据库损坏，已隔离为备份并重建：${backups.join(', ')}');
  }

  for (var attempt = 0; attempt < 2; attempt++) {
    final candidate = AppDatabase.file(dbPath);
    try {
      await candidate.customSelect('SELECT 1 FROM reminders LIMIT 1').get();
      return candidate;
    } on Object catch (error) {
      await candidate.close();
      if (attempt == 0 && isSqliteCorruptionError(error)) {
        final backups = quarantineCorruptedDatabaseFiles(dbPath);
        onRecoveredCorrupt?.call('打开时检测到损坏，已二次隔离重建：${backups.join(', ')}');
        continue;
      }
      rethrow;
    }
  }

  throw StateError('无法初始化健康的数据库');
}
