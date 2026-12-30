import 'recurrence_rule.dart';

/// 提醒领域模型。
///
/// [startLocal] 使用挂钟时间字段；调用方通常将其放在 `DateTime.utc` 容器中，
/// 计算周期时也只读取其年月日时分字段。
class Reminder {
  final int id;
  final String title;
  final String? note;
  final DateTime startLocal;
  final RecurrenceRule rule;
  final bool enabled;
  final DateTime? nextTriggerUtc;
  final DateTime? lastTriggerUtc;
  final String? lastError;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Reminder({
    this.id = 0,
    required this.title,
    this.note,
    required this.startLocal,
    required this.rule,
    this.enabled = true,
    this.nextTriggerUtc,
    this.lastTriggerUtc,
    this.lastError,
    required this.createdAt,
    required this.updatedAt,
  });

  Reminder copyWith({
    int? id,
    String? title,
    String? note,
    DateTime? startLocal,
    RecurrenceRule? rule,
    bool? enabled,
    DateTime? nextTriggerUtc,
    DateTime? lastTriggerUtc,
    String? lastError,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool clearNote = false,
    bool clearNextTrigger = false,
    bool clearLastTrigger = false,
    bool clearLastError = false,
  }) {
    return Reminder(
      id: id ?? this.id,
      title: title ?? this.title,
      note: clearNote ? null : (note ?? this.note),
      startLocal: startLocal ?? this.startLocal,
      rule: rule ?? this.rule,
      enabled: enabled ?? this.enabled,
      nextTriggerUtc: clearNextTrigger
          ? null
          : (nextTriggerUtc ?? this.nextTriggerUtc),
      lastTriggerUtc: clearLastTrigger
          ? null
          : (lastTriggerUtc ?? this.lastTriggerUtc),
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
