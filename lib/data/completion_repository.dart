import 'package:drift/drift.dart';
import 'package:reminder/data/database.dart';
import 'package:reminder/domain/completion_record.dart';
import 'package:reminder/domain/reminder.dart';

/// 完成记录仓储：只使用主进程传入的唯一 AppDatabase 实例，绝不单独打开数据库。
class CompletionRepository {
  CompletionRepository(this._db);

  final AppDatabase _db;

  Future<void> markCompleted({
    required Reminder reminder,
    required String localDate,
    required DateTime completedAtUtc,
  }) async {
    await _db.transaction(() async {
      await (_db.delete(_db.completionRecords)..where(
            (t) =>
                t.reminderId.equals(reminder.id) &
                t.localDate.equals(localDate),
          ))
          .go();
      await _db
          .into(_db.completionRecords)
          .insert(
            CompletionRecordsCompanion(
              reminderId: Value(reminder.id),
              localDate: Value(localDate),
              completedAtUtc: Value(
                completedAtUtc.toUtc().millisecondsSinceEpoch,
              ),
              titleSnapshot: Value(reminder.title),
              noteSnapshot: Value(reminder.note),
              ruleSummary: Value(reminder.rule.describe()),
            ),
          );
    });
  }

  Future<void> unmarkCompleted(int reminderId, String localDate) async {
    await (_db.delete(_db.completionRecords)..where(
          (t) =>
              t.reminderId.equals(reminderId) & t.localDate.equals(localDate),
        ))
        .go();
  }

  Future<List<CompletionRecord>> getCompletionsForDate(String localDate) async {
    final rows =
        await (_db.select(_db.completionRecords)
              ..where((t) => t.localDate.equals(localDate))
              ..orderBy(<OrderingTerm Function(CompletionRecords)>[
                (t) => OrderingTerm.desc(t.completedAtUtc),
              ]))
            .get();
    return rows.map(_rowToDomain).toList(growable: false);
  }

  Stream<List<CompletionRecord>> watchAllCompletions() {
    return (_db.select(_db.completionRecords)
          ..orderBy(<OrderingTerm Function(CompletionRecords)>[
            (t) => OrderingTerm.desc(t.completedAtUtc),
          ]))
        .watch()
        .map((rows) => rows.map(_rowToDomain).toList(growable: false));
  }

  Stream<List<CompletionRecord>> watchCompletionsForReminder(int reminderId) {
    return (_db.select(_db.completionRecords)
          ..where((t) => t.reminderId.equals(reminderId))
          ..orderBy(<OrderingTerm Function(CompletionRecords)>[
            (t) => OrderingTerm.desc(t.completedAtUtc),
          ]))
        .watch()
        .map((rows) => rows.map(_rowToDomain).toList(growable: false));
  }

  Future<List<CompletionRecord>> getCompletionsForReminder(
    int reminderId,
  ) async {
    final rows =
        await (_db.select(_db.completionRecords)
              ..where((t) => t.reminderId.equals(reminderId))
              ..orderBy(<OrderingTerm Function(CompletionRecords)>[
                (t) => OrderingTerm.desc(t.completedAtUtc),
              ]))
            .get();
    return rows.map(_rowToDomain).toList(growable: false);
  }

  Future<Set<String>> getCompletionDatesForReminder(int reminderId) async {
    final rows = await (_db.select(
      _db.completionRecords,
    )..where((t) => t.reminderId.equals(reminderId))).get();
    return <String>{for (final row in rows) row.localDate};
  }

  Future<Map<int, Set<String>>> getCompletionDatesByReminder() async {
    final rows = await _db.select(_db.completionRecords).get();
    final result = <int, Set<String>>{};
    for (final row in rows) {
      (result[row.reminderId] ??= <String>{}).add(row.localDate);
    }
    return result;
  }

  Stream<List<CompletionRecord>> watchCompletionsForMonth(int year, int month) {
    String two(int n) => n.toString().padLeft(2, '0');
    final prefix = '${year.toString().padLeft(4, '0')}-${two(month)}-';
    return (_db.select(_db.completionRecords)
          ..where((t) => t.localDate.like('$prefix%'))
          ..orderBy(<OrderingTerm Function(CompletionRecords)>[
            (t) => OrderingTerm.desc(t.completedAtUtc),
          ]))
        .watch()
        .map((rows) => rows.map(_rowToDomain).toList(growable: false));
  }

  static CompletionRecord _rowToDomain(CompletionRecordRow row) {
    return CompletionRecord(
      id: row.id,
      reminderId: row.reminderId,
      localDate: row.localDate,
      completedAtUtc: DateTime.fromMillisecondsSinceEpoch(
        row.completedAtUtc,
        isUtc: true,
      ),
      titleSnapshot: row.titleSnapshot,
      noteSnapshot: row.noteSnapshot,
      ruleSummary: row.ruleSummary,
    );
  }
}
