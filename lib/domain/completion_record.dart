/// 提醒完成记录：按“实际打勾完成的本地日期”（yyyy-MM-dd）归属。
/// 标题、备注和周期摘要保存快照，保证原提醒删除或修改后历史日历仍可读。
class CompletionRecord {
  const CompletionRecord({
    this.id = 0,
    required this.reminderId,
    required this.localDate,
    required this.completedAtUtc,
    required this.titleSnapshot,
    this.noteSnapshot,
    this.ruleSummary,
  });

  final int id;
  final int reminderId;
  final String localDate;
  final DateTime completedAtUtc;
  final String titleSnapshot;
  final String? noteSnapshot;
  final String? ruleSummary;
}

/// 将本地挂钟时间格式化为 yyyy-MM-dd 日期键。
String formatLocalDateKey(DateTime date) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${date.year.toString().padLeft(4, '0')}-${two(date.month)}-${two(date.day)}';
}
