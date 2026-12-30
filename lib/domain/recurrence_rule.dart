import 'dart:convert';

/// 周期类型。
enum RecurrenceType { once, daily, weekly, monthly }

/// 周期规则；所有日期字段均按本地年月日语义处理。
class RecurrenceRule {
  final RecurrenceType type;
  final int interval;
  final List<int> weekdays;
  final int? monthDay;
  final bool lastDayOfMonth;
  final DateTime? endLocalDate;

  const RecurrenceRule({
    required this.type,
    this.interval = 1,
    this.weekdays = const <int>[],
    this.monthDay,
    this.lastDayOfMonth = false,
    this.endLocalDate,
  });

  factory RecurrenceRule.once({DateTime? endLocalDate}) {
    return RecurrenceRule(
      type: RecurrenceType.once,
      endLocalDate: endLocalDate,
    );
  }

  factory RecurrenceRule.daily({int interval = 1, DateTime? endLocalDate}) {
    return RecurrenceRule(
      type: RecurrenceType.daily,
      interval: interval,
      endLocalDate: endLocalDate,
    );
  }

  factory RecurrenceRule.weekly({
    int interval = 1,
    List<int> weekdays = const <int>[1],
    DateTime? endLocalDate,
  }) {
    return RecurrenceRule(
      type: RecurrenceType.weekly,
      interval: interval,
      weekdays: List<int>.unmodifiable(weekdays),
      endLocalDate: endLocalDate,
    );
  }

  factory RecurrenceRule.monthly({
    int interval = 1,
    int? monthDay = 1,
    bool lastDayOfMonth = false,
    DateTime? endLocalDate,
  }) {
    return RecurrenceRule(
      type: RecurrenceType.monthly,
      interval: interval,
      monthDay: monthDay,
      lastDayOfMonth: lastDayOfMonth,
      endLocalDate: endLocalDate,
    );
  }

  /// 校验规则字段，返回中文错误说明；没有错误时返回空列表。
  List<String> validate({DateTime? startLocal}) {
    final errors = <String>[];

    if (interval < 1) {
      errors.add('周期间隔必须大于等于 1');
    }

    if (type == RecurrenceType.weekly) {
      if (weekdays.isEmpty) {
        errors.add('每周提醒至少选择一个星期');
      }
      if (weekdays.any((day) => day < 1 || day > 7)) {
        errors.add('星期必须在 1 到 7 之间');
      }
    }

    if (type == RecurrenceType.monthly && !lastDayOfMonth) {
      final day = monthDay;
      if (day == null || day < 1 || day > 31) {
        errors.add('每月日期必须在 1 到 31 之间');
      }
    }

    final end = endLocalDate;
    if (startLocal != null && end != null) {
      final startDate = DateTime.utc(
        startLocal.year,
        startLocal.month,
        startLocal.day,
      );
      final endDate = DateTime.utc(end.year, end.month, end.day);
      if (endDate.isBefore(startDate)) {
        errors.add('结束日期不能早于首次提醒日期');
      }
    }

    return errors;
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'type': type.name,
      'interval': interval,
      'weekdays': List<int>.from(weekdays),
      'monthDay': monthDay,
      'lastDayOfMonth': lastDayOfMonth,
      'endLocalDate': endLocalDate == null ? null : _formatDate(endLocalDate!),
    };
  }

  String toJsonString() => jsonEncode(toJson());

  factory RecurrenceRule.fromJson(Map<String, dynamic> json) {
    final rawType = json['type'];
    if (rawType is! String) {
      throw const FormatException('周期类型必须是字符串');
    }
    final type = switch (rawType) {
      'once' => RecurrenceType.once,
      'daily' => RecurrenceType.daily,
      'weekly' => RecurrenceType.weekly,
      'monthly' => RecurrenceType.monthly,
      _ => throw FormatException('未知周期类型: $rawType'),
    };

    final interval = _readOptionalInt(json, 'interval') ?? 1;

    final rawWeekdays = json['weekdays'];
    final List<int> weekdays;
    if (rawWeekdays == null) {
      weekdays = type == RecurrenceType.weekly ? const <int>[1] : const <int>[];
    } else if (rawWeekdays is List) {
      final parsed = <int>[];
      for (final item in rawWeekdays) {
        if (item is! int) {
          throw const FormatException('weekdays 必须全部为整数');
        }
        parsed.add(item);
      }
      weekdays = List<int>.unmodifiable(parsed);
    } else {
      throw const FormatException('weekdays 必须是数组');
    }

    final rawLastDay = json['lastDayOfMonth'];
    if (rawLastDay != null && rawLastDay is! bool) {
      throw const FormatException('lastDayOfMonth 必须是布尔值');
    }
    final lastDayOfMonth = rawLastDay as bool? ?? false;

    final monthDay = json.containsKey('monthDay')
        ? _readOptionalInt(json, 'monthDay')
        : (type == RecurrenceType.monthly ? 1 : null);

    final rawEndDate = json['endLocalDate'];
    final DateTime? endLocalDate;
    if (rawEndDate == null) {
      endLocalDate = null;
    } else if (rawEndDate is String) {
      endLocalDate = _parseDate(rawEndDate);
    } else {
      throw const FormatException('endLocalDate 必须是 yyyy-MM-dd 字符串');
    }

    return RecurrenceRule(
      type: type,
      interval: interval,
      weekdays: weekdays,
      monthDay: monthDay,
      lastDayOfMonth: lastDayOfMonth,
      endLocalDate: endLocalDate,
    );
  }

  factory RecurrenceRule.fromJsonString(String source) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      rethrow;
    } catch (error) {
      throw FormatException('JSON 解析失败: $error');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('周期 JSON 必须是对象');
    }
    return RecurrenceRule.fromJson(decoded);
  }

  RecurrenceRule copyWith({
    RecurrenceType? type,
    int? interval,
    List<int>? weekdays,
    int? monthDay,
    bool? lastDayOfMonth,
    DateTime? endLocalDate,
    bool clearMonthDay = false,
    bool clearEndDate = false,
  }) {
    return RecurrenceRule(
      type: type ?? this.type,
      interval: interval ?? this.interval,
      weekdays: weekdays ?? this.weekdays,
      monthDay: clearMonthDay ? null : (monthDay ?? this.monthDay),
      lastDayOfMonth: lastDayOfMonth ?? this.lastDayOfMonth,
      endLocalDate: clearEndDate ? null : (endLocalDate ?? this.endLocalDate),
    );
  }

  String describe() {
    final String text;
    switch (type) {
      case RecurrenceType.once:
        text = '仅一次';
      case RecurrenceType.daily:
        text = interval == 1 ? '每天' : '每 $interval 天';
      case RecurrenceType.weekly:
        final days =
            weekdays.where((day) => day >= 1 && day <= 7).toSet().toList()
              ..sort();
        if (days.isEmpty) {
          text = '每周';
        } else if (interval == 1) {
          final shortNames = days
              .map((day) => _weekdayNames[day - 1].substring(1))
              .join('、');
          text = '每周$shortNames';
        } else {
          final fullNames = days.map((day) => _weekdayNames[day - 1]).join('、');
          text = '每 $interval 周（$fullNames）';
        }
      case RecurrenceType.monthly:
        if (lastDayOfMonth) {
          text = interval == 1 ? '每月最后一天' : '每 $interval 月最后一天';
        } else {
          final day = monthDay ?? 1;
          text = interval == 1 ? '每月 $day 日' : '每 $interval 月 $day 日';
        }
    }

    final end = endLocalDate;
    if (end != null) {
      return '$text（至 ${_formatDate(end)}）';
    }
    return text;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! RecurrenceRule) {
      return false;
    }
    return type == other.type &&
        interval == other.interval &&
        _listEquals(weekdays, other.weekdays) &&
        monthDay == other.monthDay &&
        lastDayOfMonth == other.lastDayOfMonth &&
        _sameDate(endLocalDate, other.endLocalDate);
  }

  @override
  int get hashCode => Object.hash(
    type,
    interval,
    Object.hashAll(weekdays),
    monthDay,
    lastDayOfMonth,
    endLocalDate == null
        ? null
        : Object.hash(
            endLocalDate!.year,
            endLocalDate!.month,
            endLocalDate!.day,
          ),
  );

  static const List<String> _weekdayNames = <String>[
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  static int? _readOptionalInt(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) {
      return null;
    }
    if (value is! int) {
      throw FormatException('$key 必须是整数');
    }
    return value;
  }

  static DateTime _parseDate(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      throw FormatException('日期格式必须为 yyyy-MM-dd: $value');
    }
    final parsed = DateTime.tryParse(value);
    if (parsed == null ||
        parsed.year != int.parse(value.substring(0, 4)) ||
        parsed.month != int.parse(value.substring(5, 7)) ||
        parsed.day != int.parse(value.substring(8, 10))) {
      throw FormatException('无效日期: $value');
    }
    return DateTime.utc(parsed.year, parsed.month, parsed.day);
  }

  static String _formatDate(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  static bool _sameDate(DateTime? a, DateTime? b) {
    if (a == null || b == null) {
      return a == null && b == null;
    }
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  static bool _listEquals(List<int> a, List<int> b) {
    if (identical(a, b)) {
      return true;
    }
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }
}
