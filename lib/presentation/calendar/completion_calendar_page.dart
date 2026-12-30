import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reminder/application/providers.dart';
import 'package:reminder/domain/completion_record.dart';
import 'package:reminder/presentation/formatters.dart';
import 'package:timezone/timezone.dart' as tz;

/// 完成日历：按月展示每天完成了哪些事情，按打勾完成的本地日期归类。
class CompletionCalendarPage extends ConsumerStatefulWidget {
  const CompletionCalendarPage({super.key});

  @override
  ConsumerState<CompletionCalendarPage> createState() =>
      _CompletionCalendarPageState();
}

class _CompletionCalendarPageState
    extends ConsumerState<CompletionCalendarPage> {
  late DateTime _displayedMonth;
  late String _selectedKey;
  late Stream<List<CompletionRecord>> _monthStream;

  @override
  void initState() {
    super.initState();
    final nowLocal = tz.TZDateTime.from(
      DateTime.now().toUtc(),
      ref.read(locationProvider),
    );
    final today = DateTime.utc(nowLocal.year, nowLocal.month, nowLocal.day);
    _displayedMonth = DateTime(today.year, today.month, 1);
    _selectedKey = formatLocalDateKey(today);
    _monthStream = _watchMonth(today.year, today.month);
  }

  Stream<List<CompletionRecord>> _watchMonth(int year, int month) => ref
      .read(completionRepositoryProvider)
      .watchCompletionsForMonth(year, month);

  void _changeMonth(int delta) {
    final next = DateTime(
      _displayedMonth.year,
      _displayedMonth.month + delta,
      1,
    );
    final location = ref.read(locationProvider);
    final nowLocal = tz.TZDateTime.from(DateTime.now().toUtc(), location);
    final todayKey = formatLocalDateKey(
      DateTime.utc(nowLocal.year, nowLocal.month, nowLocal.day),
    );
    final firstKey = formatLocalDateKey(DateTime.utc(next.year, next.month, 1));
    final currentPrefix =
        '${next.year.toString().padLeft(4, '0')}-${twoDigits(next.month)}';
    final todayInSameMonth = todayKey.startsWith(currentPrefix);

    setState(() {
      _displayedMonth = next;
      _selectedKey = todayInSameMonth ? todayKey : firstKey;
      _monthStream = _watchMonth(next.year, next.month);
    });
  }

  void _goToday() {
    final location = ref.read(locationProvider);
    final nowLocal = tz.TZDateTime.from(DateTime.now().toUtc(), location);
    final today = DateTime.utc(nowLocal.year, nowLocal.month, nowLocal.day);
    setState(() {
      _displayedMonth = DateTime(today.year, today.month, 1);
      _selectedKey = formatLocalDateKey(today);
      _monthStream = _watchMonth(today.year, today.month);
    });
  }

  Future<void> _confirmUndo(CompletionRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('撤销完成记录'),
        content: Text(
          '确定撤销“${record.titleSnapshot}”在 ${record.localDate} 的完成记录吗？',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('撤销'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final message = await ref
          .read(reminderServiceProvider)
          .undoCompletionRecord(record);
      if (mounted && message != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
        );
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('撤销失败：$error')));
      }
    }
  }

  static String _formatRecordTime(DateTime utc, tz.Location location) {
    final z = tz.TZDateTime.from(utc.toUtc(), location);
    return '${twoDigits(z.hour)}:${twoDigits(z.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final location = ref.watch(locationProvider);
    final nowLocal = tz.TZDateTime.from(DateTime.now().toUtc(), location);
    final todayKey = formatLocalDateKey(
      DateTime.utc(nowLocal.year, nowLocal.month, nowLocal.day),
    );
    final year = _displayedMonth.year;
    final month = _displayedMonth.month;
    final firstOfMonth = DateTime(year, month, 1);
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final leadingEmpty = firstOfMonth.weekday - 1;

    final selectedParsed = DateTime.parse(_selectedKey);
    final isCurrentMonth = year == nowLocal.year && month == nowLocal.month;

    return Scaffold(
      appBar: AppBar(
        title: const Text('完成日历'),
        actions: <Widget>[
          TextButton(
            onPressed: _goToday,
            child: Text(isCurrentMonth ? '今天' : '回到今天'),
          ),
        ],
      ),
      body: StreamBuilder<List<CompletionRecord>>(
        stream: _monthStream,
        builder: (context, snapshot) {
          final records = snapshot.data ?? const <CompletionRecord>[];
          final byDate = <String, List<CompletionRecord>>{};
          for (final r in records) {
            byDate.putIfAbsent(r.localDate, () => <CompletionRecord>[]).add(r);
          }
          final selectedRecords =
              byDate[_selectedKey] ?? const <CompletionRecord>[];

          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  IconButton(
                    key: const Key('calendar_prev_month'),
                    tooltip: '上一月',
                    onPressed: () => _changeMonth(-1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text(
                    '$year年$month月',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  IconButton(
                    key: const Key('calendar_next_month'),
                    tooltip: '下一月',
                    onPressed: () => _changeMonth(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: <Widget>[
                  for (final label in const <String>[
                    '一',
                    '二',
                    '三',
                    '四',
                    '五',
                    '六',
                    '日',
                  ])
                    Expanded(
                      child: Center(
                        child: Text(
                          label,
                          style: TextStyle(fontSize: 12, color: scheme.outline),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              GridView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisExtent: 52,
                ),
                children: <Widget>[
                  for (var index = 0; index < 42; index++)
                    _buildDayCell(
                      context: context,
                      index: index,
                      leadingEmpty: leadingEmpty,
                      daysInMonth: daysInMonth,
                      byDate: byDate,
                      todayKey: todayKey,
                      scheme: scheme,
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '${selectedParsed.month}月${selectedParsed.day}日 '
                  '${weekdayFullName(selectedParsed.weekday)} · 完成 ${selectedRecords.length} 件事',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 8),
              if (selectedRecords.isEmpty)
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 32,
                      horizontal: 16,
                    ),
                    child: Center(
                      child: Text(
                        '这一天还没有完成记录',
                        style: TextStyle(color: scheme.outline),
                      ),
                    ),
                  ),
                )
              else
                for (final record in selectedRecords)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      title: Text(record.titleSnapshot),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const SizedBox(height: 4),
                          Text(
                            '完成于 ${_formatRecordTime(record.completedAtUtc, location)}'
                            '${record.ruleSummary != null && record.ruleSummary!.isNotEmpty ? ' · ${record.ruleSummary}' : ''}',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.primary,
                            ),
                          ),
                          if (record.noteSnapshot != null &&
                              record.noteSnapshot!.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                record.noteSnapshot!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                      ),
                      trailing: TextButton(
                        key: Key('undo_completion_${record.id}'),
                        onPressed: () => _confirmUndo(record),
                        child: const Text('撤销'),
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDayCell({
    required BuildContext context,
    required int index,
    required int leadingEmpty,
    required int daysInMonth,
    required Map<String, List<CompletionRecord>> byDate,
    required String todayKey,
    required ColorScheme scheme,
  }) {
    final dayNum = index - leadingEmpty + 1;
    if (dayNum < 1 || dayNum > daysInMonth) {
      return const SizedBox.shrink();
    }
    final date = DateTime.utc(
      _displayedMonth.year,
      _displayedMonth.month,
      dayNum,
    );
    final key = formatLocalDateKey(date);
    final count = byDate[key]?.length ?? 0;
    final isSelected = key == _selectedKey;
    final isToday = key == todayKey;

    return InkWell(
      key: Key('cal_day_$key'),
      onTap: () => setState(() => _selectedKey = key),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        decoration: BoxDecoration(
          color: isSelected ? scheme.primaryContainer : null,
          border: isToday
              ? Border.all(color: scheme.primary, width: 1.5)
              : null,
          borderRadius: BorderRadius.circular(10),
        ),
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              '$dayNum',
              style: TextStyle(
                fontSize: 13,
                fontWeight: isToday || isSelected
                    ? FontWeight.w700
                    : FontWeight.normal,
                color: isToday ? scheme.primary : null,
              ),
            ),
            const SizedBox(height: 2),
            if (count > 0)
              Container(
                key: Key('cal_count_$key'),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(fontSize: 9, color: scheme.onPrimary),
                ),
              )
            else
              const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
