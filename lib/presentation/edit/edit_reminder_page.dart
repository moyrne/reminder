import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reminder/application/providers.dart';
import 'package:reminder/application/reminder_service.dart';
import 'package:reminder/domain/recurrence_calculator.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:reminder/presentation/formatters.dart';
import 'package:timezone/timezone.dart' as tz;

class EditReminderPage extends ConsumerStatefulWidget {
  const EditReminderPage({super.key, this.reminderId});

  final int? reminderId;

  @override
  ConsumerState<EditReminderPage> createState() => _EditReminderPageState();
}

class _EditReminderPageState extends ConsumerState<EditReminderPage> {
  final RecurrenceCalculator _calculator = const RecurrenceCalculator();

  late final TextEditingController _titleController;
  late final TextEditingController _noteController;
  late final TextEditingController _intervalController;

  late DateTime _startLocal;
  RecurrenceType _type = RecurrenceType.once;
  Set<int> _weekdays = <int>{};
  int _monthDay = 1;
  bool _lastDayOfMonth = false;
  bool _neverEnd = true;
  DateTime? _endDate;
  bool _enabled = true;

  bool _weekdaysTouched = false;
  bool _monthDayTouched = false;
  bool _loading = false;
  bool _loadFailed = false;
  bool _saving = false;
  bool _promptingPermission = false;
  List<String> _errors = <String>[];

  @override
  void initState() {
    super.initState();
    final now = _nowLocalWall;
    _startLocal = asWallDate(now.add(const Duration(minutes: 10)));
    _weekdays = <int>{_startLocal.weekday};
    _monthDay = _startLocal.day;
    _endDate = _startLocal.add(const Duration(days: 30));
    _titleController = TextEditingController();
    _noteController = TextEditingController();
    _intervalController = TextEditingController(text: '1');

    if (widget.reminderId != null) {
      _loading = true;
      unawaited(_loadExisting());
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _noteController.dispose();
    _intervalController.dispose();
    super.dispose();
  }

  tz.Location get _location => ref.read(locationProvider);

  DateTime get _nowLocalWall {
    final n = tz.TZDateTime.from(DateTime.now().toUtc(), _location);
    return wallDateTime(n.year, n.month, n.day, n.hour, n.minute);
  }

  Future<void> _loadExisting() async {
    try {
      final item = await ref
          .read(reminderRepositoryProvider)
          .getById(widget.reminderId!);
      if (!mounted) return;
      if (item == null) {
        setState(() {
          _loading = false;
          _loadFailed = true;
        });
        return;
      }
      final rule = item.rule;
      setState(() {
        _titleController.text = item.title;
        _noteController.text = item.note ?? '';
        _intervalController.text = rule.interval.toString();
        _startLocal = asWallDate(item.startLocal);
        _type = rule.type;
        _weekdays = Set<int>.of(rule.weekdays);
        _monthDay = rule.monthDay ?? _startLocal.day;
        _lastDayOfMonth = rule.lastDayOfMonth;
        _neverEnd = rule.endLocalDate == null;
        _endDate =
            rule.endLocalDate ??
            asWallDate(_startLocal.add(const Duration(days: 30)));
        _enabled = item.enabled;
        _weekdaysTouched = true;
        _monthDayTouched = true;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
        _errors = <String>['加载提醒失败：$error'];
      });
    }
  }

  RecurrenceRule _buildRule() {
    final interval = int.tryParse(_intervalController.text.trim()) ?? -1;
    final end = _type != RecurrenceType.once && !_neverEnd
        ? (_endDate ?? _startLocal)
        : null;
    return switch (_type) {
      RecurrenceType.once => RecurrenceRule.once(),
      RecurrenceType.daily => RecurrenceRule.daily(
        interval: interval,
        endLocalDate: end,
      ),
      RecurrenceType.weekly => RecurrenceRule.weekly(
        interval: interval,
        weekdays: _weekdays.toList()..sort(),
        endLocalDate: end,
      ),
      RecurrenceType.monthly => RecurrenceRule.monthly(
        interval: interval,
        monthDay: _lastDayOfMonth ? null : _monthDay,
        lastDayOfMonth: _lastDayOfMonth,
        endLocalDate: end,
      ),
    };
  }

  Reminder _buildCandidate() {
    final now = DateTime.now().toUtc();
    return Reminder(
      id: widget.reminderId ?? 0,
      title: _titleController.text.trim(),
      note: _noteController.text.trim().isEmpty
          ? null
          : _noteController.text.trim(),
      startLocal: _startLocal,
      rule: _buildRule(),
      enabled: _enabled,
      createdAt: now,
      updatedAt: now,
    );
  }

  List<String> _validate() {
    final candidate = _buildCandidate();
    final errors = <String>{
      ..._calculator.validate(candidate, _nowLocalWall),
      if (candidate.title.length > 50) '标题最长 50 字',
    }.toList(growable: false);
    return errors;
  }

  Future<void> _pickDate() async {
    final current = DateTime(
      _startLocal.year,
      _startLocal.month,
      _startLocal.day,
    );
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: _type == RecurrenceType.once ? '选择提醒日期' : '选择周期起始日期',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _startLocal = wallDateTime(
        picked.year,
        picked.month,
        picked.day,
        _startLocal.hour,
        _startLocal.minute,
      );
      _syncWeekdayAndMonthDefaults();
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: _startLocal.hour,
        minute: _startLocal.minute,
      ),
      helpText: '选择提醒时间',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _startLocal = wallDateTime(
        _startLocal.year,
        _startLocal.month,
        _startLocal.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  Future<void> _pickEndDate() async {
    final initial = _endDate ?? _startLocal.add(const Duration(days: 30));
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(initial.year, initial.month, initial.day),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: '选择结束日期（当天仍提醒）',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _endDate = wallDateTime(picked.year, picked.month, picked.day);
    });
  }

  void _syncWeekdayAndMonthDefaults() {
    if (!_weekdaysTouched) _weekdays = <int>{_startLocal.weekday};
    if (!_monthDayTouched) _monthDay = _startLocal.day;
  }

  void _onRuleTypeChanged(RecurrenceType? value) {
    if (value == null) return;
    setState(() {
      _type = value;
      if (value == RecurrenceType.weekly && _weekdays.isEmpty) {
        _weekdays = <int>{_startLocal.weekday};
      }
    });
  }

  Future<void> _explainAndRequestNotificationPermission() async {
    final gateway = ref.read(notificationGatewayProvider);
    try {
      if (await gateway.areNotificationsEnabled()) return;
    } on Object {
      return;
    }
    if (!mounted) return;
    final alreadyPrompted = ref
        .read(settingsControllerProvider)
        .notificationPromptShown;
    final goAuthorize = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('开启提醒通知'),
        content: const Text('提醒需要在到达时间发送系统通知。拒绝权限后仍可保存提醒，但将无法收到通知。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('继续保存'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(alreadyPrompted ? '去系统设置开启' : '授权通知'),
          ),
        ],
      ),
    );

    await ref
        .read(settingsControllerProvider.notifier)
        .markNotificationPromptShown();

    if (goAuthorize == true) {
      try {
        if (!alreadyPrompted) {
          await gateway.requestNotificationsPermission();
        } else {
          await ref.read(reminderSchedulerProvider).openNotificationSettings();
        }
      } on Object {
        // Saving is still allowed; home banner explains disabled permissions.
      }
    }
    ref.invalidate(notificationPermissionProvider);
  }

  Future<void> _save() async {
    if (_saving || _promptingPermission) return;
    final errors = _validate();
    if (errors.isNotEmpty) {
      setState(() => _errors = errors);
      return;
    }

    setState(() => _errors = const <String>[]);
    _promptingPermission = true;
    try {
      await _explainAndRequestNotificationPermission();
    } finally {
      _promptingPermission = false;
    }
    if (!mounted) return;

    setState(() => _saving = true);
    try {
      final rule = _buildRule();

      final outcome = await ref
          .read(reminderServiceProvider)
          .saveReminder(
            reminderId: widget.reminderId,
            title: _titleController.text,
            note: _noteController.text,
            startLocal: _startLocal,
            rule: rule,
            enabled: _enabled,
          );

      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(outcome.warning ?? '提醒已保存'),
            duration: Duration(seconds: outcome.warning == null ? 2 : 5),
            behavior: SnackBarBehavior.floating,
          ),
        );
      Navigator.of(context).pop(true);
    } on ReminderValidationException catch (error) {
      if (mounted) setState(() => _errors = error.errors);
    } on Object catch (error) {
      if (mounted) {
        setState(() => _errors = <String>[error.toString()]);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String get _intervalUnit => switch (_type) {
    RecurrenceType.daily => '天',
    RecurrenceType.weekly => '周',
    RecurrenceType.monthly => '个月',
    RecurrenceType.once => '',
  };

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(title: const Text('编辑提醒')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Text('该提醒不存在或已被删除'),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('返回'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final candidate = _buildCandidate();
    final previews = _calculator.nextLocalOccurrences(
      candidate,
      _nowLocalWall,
      3,
    );
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(widget.reminderId == null ? '新建提醒' : '编辑提醒')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              TextField(
                key: const Key('reminder_title_field'),
                controller: _titleController,
                maxLength: 50,
                textInputAction: TextInputAction.next,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: '标题 *',
                  hintText: '例如：喝水、交房租',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('reminder_note_field'),
                controller: _noteController,
                maxLines: 2,
                maxLength: 200,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: '备注',
                  hintText: '通知详情中展示（可选）',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: '重复方式',
                  border: OutlineInputBorder(),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<RecurrenceType>(
                    key: const Key('rule_type_dropdown'),
                    value: _type,
                    isExpanded: true,
                    onChanged: _onRuleTypeChanged,
                    items: const <DropdownMenuItem<RecurrenceType>>[
                      DropdownMenuItem(
                        value: RecurrenceType.once,
                        child: Text('仅一次'),
                      ),
                      DropdownMenuItem(
                        value: RecurrenceType.daily,
                        child: Text('每天'),
                      ),
                      DropdownMenuItem(
                        value: RecurrenceType.weekly,
                        child: Text('每周'),
                      ),
                      DropdownMenuItem(
                        value: RecurrenceType.monthly,
                        child: Text('每月'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                _type == RecurrenceType.once ? '提醒日期与时间' : '周期起始日期与提醒时间',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('start_date_button'),
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_today, size: 18),
                      label: Text(formatLocalDate(_startLocal)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('start_time_button'),
                      onPressed: _pickTime,
                      icon: const Icon(Icons.access_time, size: 18),
                      label: Text(formatWallTime(_startLocal)),
                    ),
                  ),
                ],
              ),
              if (_type != RecurrenceType.once) ...<Widget>[
                const SizedBox(height: 12),
                TextField(
                  key: const Key('interval_field'),
                  controller: _intervalController,
                  keyboardType: TextInputType.number,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: '间隔',
                    helperText:
                        '每 ${_intervalController.text.isEmpty ? '?' : _intervalController.text} $_intervalUnit',
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
              if (_type == RecurrenceType.weekly) ...<Widget>[
                const SizedBox(height: 12),
                Text(
                  '重复星期（至少选择一天）',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: <Widget>[
                    for (int day = 1; day <= 7; day++)
                      FilterChip(
                        key: Key('weekday_$day'),
                        label: Text('周${weekdayShortName(day)}'),
                        selected: _weekdays.contains(day),
                        onSelected: (selected) {
                          setState(() {
                            _weekdaysTouched = true;
                            if (selected) {
                              _weekdays.add(day);
                            } else {
                              _weekdays.remove(day);
                            }
                          });
                        },
                      ),
                  ],
                ),
              ],
              if (_type == RecurrenceType.monthly) ...<Widget>[
                const SizedBox(height: 4),
                SwitchListTile(
                  key: const Key('last_day_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('每月最后一天'),
                  subtitle: const Text('自动适配大小月和闰年'),
                  value: _lastDayOfMonth,
                  onChanged: (value) => setState(() => _lastDayOfMonth = value),
                ),
                if (!_lastDayOfMonth)
                  InputDecorator(
                    decoration: const InputDecoration(
                      labelText: '每月日期（不存在的日期自动跳过该月）',
                      border: OutlineInputBorder(),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        key: const Key('month_day_dropdown'),
                        value: _monthDay,
                        isExpanded: true,
                        items: <DropdownMenuItem<int>>[
                          for (int day = 1; day <= 31; day++)
                            DropdownMenuItem<int>(
                              value: day,
                              child: Text('$day 日'),
                            ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          setState(() {
                            _monthDayTouched = true;
                            _monthDay = value;
                          });
                        },
                      ),
                    ),
                  ),
              ],
              if (_type != RecurrenceType.once) ...<Widget>[
                const SizedBox(height: 8),
                InputDecorator(
                  decoration: const InputDecoration(
                    labelText: '结束条件',
                    border: OutlineInputBorder(),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<bool>(
                      key: const Key('end_condition_dropdown'),
                      value: _neverEnd,
                      isExpanded: true,
                      items: const <DropdownMenuItem<bool>>[
                        DropdownMenuItem<bool>(
                          value: true,
                          child: Text('永不结束'),
                        ),
                        DropdownMenuItem<bool>(
                          value: false,
                          child: Text('指定结束日期（当天仍有效）'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() {
                          _neverEnd = value;
                          _endDate ??= asWallDate(
                            _startLocal.add(const Duration(days: 30)),
                          );
                        });
                      },
                    ),
                  ),
                ),
                if (!_neverEnd)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: OutlinedButton.icon(
                      key: const Key('end_date_button'),
                      onPressed: _pickEndDate,
                      icon: const Icon(Icons.event, size: 18),
                      label: Text(
                        '结束日期：${formatLocalDate(_endDate ?? _startLocal)}',
                      ),
                    ),
                  ),
              ],
              SwitchListTile(
                key: const Key('enabled_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('启用此提醒'),
                value: _enabled,
                onChanged: (value) => setState(() => _enabled = value),
              ),
              const SizedBox(height: 8),
              Card(
                margin: EdgeInsets.zero,
                color: scheme.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '接下来 3 次提醒',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      if (previews.isEmpty)
                        Text('没有后续提醒时间', style: TextStyle(color: scheme.error))
                      else
                        for (var i = 0; i < previews.length; i++)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(
                              '${i + 1}. ${formatPreviewTime(previews[i])}',
                            ),
                          ),
                    ],
                  ),
                ),
              ),
              if (_errors.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Card(
                    margin: EdgeInsets.zero,
                    color: scheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          for (final error in _errors)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Text(
                                error,
                                style: TextStyle(
                                  color: scheme.onErrorContainer,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 20),
              FilledButton.icon(
                key: const Key('save_reminder_button'),
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check),
                label: Text(_saving ? '保存中…' : '保存'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
