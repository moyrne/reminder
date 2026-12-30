import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reminder/application/providers.dart';
import 'package:reminder/application/schedule_planner.dart';
import 'package:reminder/domain/completion_record.dart';
import 'package:reminder/domain/cycle_state.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:reminder/presentation/edit/edit_reminder_page.dart';
import 'package:reminder/presentation/formatters.dart';
import 'package:timezone/timezone.dart' as tz;

/// 提醒详情页：从通知点击或首页条目点击进入；修改提醒点击右上角菜单中的「编辑」。
class ReminderDetailPage extends ConsumerStatefulWidget {
  const ReminderDetailPage({super.key, required this.reminderId});

  final int reminderId;

  @override
  ConsumerState<ReminderDetailPage> createState() => _ReminderDetailPageState();
}

class _ReminderDetailPageState extends ConsumerState<ReminderDetailPage> {
  late final Stream<Reminder?> _reminderStream;
  late final Stream<List<CompletionRecord>> _completionsStream;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reminderStream = ref
        .read(reminderRepositoryProvider)
        .watchById(widget.reminderId);
    _completionsStream = ref
        .read(completionRepositoryProvider)
        .watchCompletionsForReminder(widget.reminderId);
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _runBusy(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on Object catch (error) {
      _toast(error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleComplete(Reminder reminder, bool checked) {
    return _runBusy(() async {
      final message = await ref
          .read(reminderServiceProvider)
          .setCurrentCycleCompleted(reminder, !checked);
      if (message != null) _toast(message);
    });
  }

  Future<void> _toggleEnabled(Reminder reminder) {
    return _runBusy(() async {
      await ref
          .read(reminderServiceProvider)
          .setEnabled(reminder, !reminder.enabled);
    });
  }

  Future<void> _openEdit(int reminderId) {
    return _runBusy(() async {
      await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => EditReminderPage(reminderId: reminderId),
        ),
      );
    });
  }

  Future<void> _retrySchedule(Reminder reminder) {
    return _runBusy(() async {
      final outcome = await ref
          .read(reminderServiceProvider)
          .retrySchedule(reminder.id);
      _toast(
        outcome.warning ?? (outcome.reminder.enabled ? '已重新注册提醒' : '已清理提醒状态'),
      );
    });
  }

  Future<void> _confirmDelete(Reminder reminder) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除提醒'),
        content: Text('确定删除“${reminder.title}”吗？'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runBusy(() async {
      await ref.read(reminderServiceProvider).deleteReminder(reminder.id);
      if (!mounted) return;
      final nav = Navigator.of(context);
      if (nav.canPop()) {
        nav.pop(true);
      } else {
        nav.popUntil((route) => route.isFirst);
      }
    });
  }

  static String _formatWallFull(DateTime wall) {
    return '${wall.year}-${twoDigits(wall.month)}-${twoDigits(wall.day)} '
        '${weekdayFullName(wall.weekday)} ${formatWallTime(wall)}';
  }

  static String _formatInstantFull(DateTime? utc, tz.Location location) {
    if (utc == null) return '暂无';
    final z = tz.TZDateTime.from(utc.toUtc(), location);
    return '${z.year}-${twoDigits(z.month)}-${twoDigits(z.day)} '
        '${weekdayFullName(z.weekday)} ${twoDigits(z.hour)}:${twoDigits(z.minute)}';
  }

  static String _formatRecordTime(DateTime utc, tz.Location location) {
    final z = tz.TZDateTime.from(utc.toUtc(), location);
    return '${twoDigits(z.hour)}:${twoDigits(z.minute)}';
  }

  static String _cycleStatusLabel(CycleState cycle, tz.Location location) {
    final time = formatCycleTime(cycle.scheduledUtc, location);
    return switch (cycle.status) {
      CycleStatus.firedUnconfirmed => '已提醒待确认（$time）',
      CycleStatus.upcoming => '未开始（$time）',
      CycleStatus.skippedUpcoming => '已跳过本次通知（原定 $time）',
      CycleStatus.completed => '已完成（$time）',
      CycleStatus.disabled => '已停用',
    };
  }

  @override
  Widget build(BuildContext context) {
    final location = ref.watch(locationProvider);
    final settings = ref.watch(settingsControllerProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('提醒详情'),
        actions: <Widget>[
          StreamBuilder<Reminder?>(
            stream: _reminderStream,
            builder: (context, snapshot) {
              final reminder = snapshot.data;
              if (reminder == null) return const SizedBox.shrink();
              return PopupMenuButton<String>(
                key: const Key('detail_more_button'),
                tooltip: '更多操作',
                icon: const Icon(Icons.more_vert),
                enabled: !_busy,
                onSelected: (value) {
                  switch (value) {
                    case 'edit':
                      _openEdit(reminder.id);
                    case 'toggleEnabled':
                      _toggleEnabled(reminder);
                    case 'delete':
                      _confirmDelete(reminder);
                  }
                },
                itemBuilder: (context) => <PopupMenuEntry<String>>[
                  const PopupMenuItem<String>(
                    key: Key('detail_edit_button'),
                    value: 'edit',
                    child: Text('编辑'),
                  ),
                  PopupMenuItem<String>(
                    key: const Key('detail_toggle_enabled_button'),
                    value: 'toggleEnabled',
                    enabled: !_busy,
                    child: Text(reminder.enabled ? '停用' : '启用'),
                  ),
                  PopupMenuItem<String>(
                    key: const Key('detail_delete_button'),
                    value: 'delete',
                    enabled: !_busy,
                    child: Text('删除', style: TextStyle(color: scheme.error)),
                  ),
                ],
              );
            },
          ),
        ],
      ),
      bottomNavigationBar: StreamBuilder<Reminder?>(
        stream: _reminderStream,
        builder: (context, reminderSnapshot) {
          final reminder = reminderSnapshot.data;
          if (reminder == null) return const SizedBox.shrink();
          return StreamBuilder<List<CompletionRecord>>(
            stream: _completionsStream,
            builder: (context, completionSnapshot) {
              final completedDates = <String>{
                for (final c in completionSnapshot.data ?? const [])
                  c.localDate,
              };
              final cycle = computeCycleState(
                reminder,
                DateTime.now().toUtc(),
                location,
                completedDates,
              );
              return _buildFixedBottomBar(reminder, cycle);
            },
          );
        },
      ),
      body: StreamBuilder<Reminder?>(
        stream: _reminderStream,
        builder: (context, snapshot) {
          if (!snapshot.hasData &&
              snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final reminder = snapshot.data;
          if (reminder == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.info_outline, size: 48, color: scheme.outline),
                    const SizedBox(height: 12),
                    const Text('这条提醒已被删除或不存在', textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton.tonal(
                      onPressed: () => Navigator.of(context).canPop()
                          ? Navigator.of(context).pop()
                          : Navigator.of(context).popUntil((r) => r.isFirst),
                      child: const Text('返回首页'),
                    ),
                  ],
                ),
              ),
            );
          }

          return StreamBuilder<List<CompletionRecord>>(
            stream: _completionsStream,
            builder: (context, completionSnapshot) {
              final records = completionSnapshot.data ?? const [];
              final completedDates = <String>{
                for (final c in records) c.localDate,
              };
              final nowUtc = DateTime.now().toUtc();
              final cycle = computeCycleState(
                reminder,
                nowUtc,
                location,
                completedDates,
              );
              final cycleRecords = cycle.instanceDateKey == null
                  ? const <CompletionRecord>[]
                  : records
                        .where((c) => c.localDate == cycle.instanceDateKey)
                        .toList(growable: false);
              final completedAtText = cycle.isChecked && cycleRecords.isNotEmpty
                  ? _formatRecordTime(
                      cycleRecords.first.completedAtUtc,
                      location,
                    )
                  : '';

              final previewPlan = computeSchedulePlan(
                reminder,
                nowUtc,
                location,
                horizonCount: 3,
                excludedLocalDates: completedDates,
              );
              final previewLocalTimes = previewPlan.instantsUtc
                  .map((t) {
                    final z = tz.TZDateTime.from(t.toUtc(), location);
                    return '${z.year}-${twoDigits(z.month)}-${twoDigits(z.day)} '
                        '${weekdayFullName(z.weekday)} ${twoDigits(z.hour)}:${twoDigits(z.minute)}';
                  })
                  .toList(growable: false);

              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: <Widget>[
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            reminder.title,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: <Widget>[
                              Chip(
                                label: Text(reminder.enabled ? '已启用' : '已停用'),
                                visualDensity: VisualDensity.compact,
                              ),
                              Chip(
                                key: const Key('detail_completion_chip'),
                                label: Text(
                                  cycle.isChecked
                                      ? '本次已完成 $completedAtText'
                                      : '本次未完成',
                                ),
                                backgroundColor: cycle.isChecked
                                    ? scheme.primaryContainer
                                    : scheme.surfaceContainerHighest,
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ),
                          if (!reminder.enabled &&
                              reminder.rule.type.name == 'once' &&
                              reminder.lastTriggerUtc != null) ...<Widget>[
                            const SizedBox(height: 6),
                            Text(
                              '一次性提醒触发后会自动停用',
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.outline,
                              ),
                            ),
                          ],
                          if (reminder.note != null &&
                              reminder.note!.isNotEmpty) ...<Widget>[
                            const Divider(height: 24),
                            Text(
                              '备注',
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(color: scheme.outline),
                            ),
                            const SizedBox(height: 4),
                            Text(reminder.note!),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        children: <Widget>[
                          _InfoRow(
                            label: '重复方式',
                            value: reminder.rule.describe(),
                          ),
                          _InfoRow(
                            label: '下一次提醒',
                            value: reminder.nextTriggerUtc != null
                                ? _formatInstantFull(
                                    reminder.nextTriggerUtc,
                                    location,
                                  )
                                : (cycle.status == CycleStatus.disabled
                                      ? '已停用（开启后按规则计算）'
                                      : '暂无下一次通知'),
                          ),
                          _InfoRow(
                            label: '本次状态',
                            value: _cycleStatusLabel(cycle, location),
                          ),
                          _InfoRow(
                            label: reminder.rule.type.name == 'once'
                                ? '提醒时间'
                                : '周期起始时间',
                            value: _formatWallFull(reminder.startLocal),
                          ),
                          _InfoRow(
                            label: '结束条件',
                            value: reminder.rule.endLocalDate == null
                                ? '永不结束'
                                : '至 ${formatLocalDate(reminder.rule.endLocalDate!)}',
                          ),
                          _InfoRow(
                            label: '提醒方式',
                            value:
                                '${settings.soundEnabled ? '提示音' : '静音'} · '
                                '${settings.vibrationEnabled ? '振动' : '无振动'} · '
                                '${settings.exactEnabled ? '准点' : '可能延迟'}',
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (reminder.lastError != null) ...<Widget>[
                    const SizedBox(height: 12),
                    Card(
                      margin: EdgeInsets.zero,
                      color: scheme.errorContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                reminder.lastError!,
                                style: TextStyle(
                                  color: scheme.onErrorContainer,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _retrySchedule(reminder),
                              child: const Text('重试'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            reminder.enabled ? '接下来 3 次提醒' : '接下来 3 次提醒（启用后）',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(height: 8),
                          if (previewLocalTimes.isEmpty)
                            Text(
                              reminder.rule.type.name == 'once' &&
                                      cycle.isChecked
                                  ? '本次已完成，剩余不再提醒'
                                  : '没有后续提醒时间',
                            )
                          else
                            for (var i = 0; i < previewLocalTimes.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '${i + 1}. ${previewLocalTimes[i]}',
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildFixedBottomBar(Reminder reminder, CycleState cycle) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const Key('detail_complete_button'),
            onPressed: _busy
                ? null
                : () => _toggleComplete(reminder, cycle.isChecked),
            child: Text(cycle.isChecked ? '取消完成' : '完成'),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: TextStyle(color: scheme.outline, fontSize: 13),
            ),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 14))),
        ],
      ),
    );
  }
}
