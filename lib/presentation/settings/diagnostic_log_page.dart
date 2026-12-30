import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reminder/application/providers.dart';
import 'package:reminder/platform/diagnostic_log.dart';
import 'package:reminder/presentation/formatters.dart';

/// 提醒诊断日志页：查看/复制原生排入闹钟、系统投递与快照状态的时间线。
class DiagnosticLogPage extends ConsumerStatefulWidget {
  const DiagnosticLogPage({super.key});

  @override
  ConsumerState<DiagnosticLogPage> createState() => _DiagnosticLogPageState();
}

class _DiagnosticLogPageState extends ConsumerState<DiagnosticLogPage> {
  late final DiagnosticLogService _service;
  List<Map<String, Object?>> _logs = const <Map<String, Object?>>[];
  Map<String, Object?> _state = const <String, Object?>{};
  Timer? _timer;
  bool _initialLoaded = false;

  @override
  void initState() {
    super.initState();
    _service = DiagnosticLogService();
    unawaited(_reload());
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _reload());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    try {
      final results = await Future.wait<Object>([
        _service.getState(),
        _service.getLogs(),
      ]);
      if (!mounted) return;
      setState(() {
        _state = results[0] as Map<String, Object?>;
        _logs = results[1] as List<Map<String, Object?>>;
        _initialLoaded = true;
      });
    } on Object {
      // 读取失败时保留当前已显示数据，下次自动刷新。
      if (mounted && !_initialLoaded) {
        setState(() => _initialLoaded = true);
      }
    }
  }

  String _fmtMs(Object? raw) {
    final ms = (raw as num?)?.toInt() ?? 0;
    if (ms <= 0) return '-';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    return '${twoDigits(dt.month)}-${twoDigits(dt.day)} ${twoDigits(dt.hour)}:${twoDigits(dt.minute)}:${twoDigits(dt.second)}';
  }

  Future<void> _copyAll() async {
    final buffer = StringBuffer();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    buffer.writeln('=== 提醒诊断快照 当前时间 ${_fmtMs(nowMs)} ===');
    buffer.writeln('精确闹钟权限: ${_state['canScheduleExact']}');
    buffer.writeln(
      'AOSP忽略电池优化: ${_state['isIgnoringBatteryOpt']}（HyperOS 可能不准）',
    );
    buffer.writeln(
      '提醒设置-准点开关: ${ref.read(settingsControllerProvider).exactEnabled}',
    );
    final snaps = (_state['snapshots'] as List?) ?? const [];
    for (final item in snaps) {
      if (item is Map) {
        buffer.writeln(
          '快照 id=${item['id']} title=${item['title']} next=${_fmtMs(item['nextMs'])} '
          'last=${_fmtMs(item['lastMs'])} exact=${item['exact']} effectiveExact=${item['effectiveExact']} '
          '队列数=${item['count']} 前3项=[${item['first3']}] autoDisabled=${item['autoDisabled']}',
        );
      }
    }
    buffer.writeln('=== 事件日志（从新到旧）===');
    for (final entry in _logs) {
      buffer.writeln(
        '[${_fmtMs(entry['ts'])}][${entry['tag']}] ${entry['detail']}',
      );
    }
    await Clipboard.setData(ClipboardData(text: buffer.toString()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已复制全部诊断日志与快照状态，可直接粘贴发送'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空诊断日志'),
        content: const Text('清空后方便你重新做一次干净的定时测试。确定清空吗？'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _service.clearLogs();
      await _reload();
    }
  }

  Color _tagColor(String tag, ColorScheme scheme) {
    switch (tag) {
      case 'FIRE':
        return Colors.green.shade700;
      case 'ARM':
        return scheme.primary;
      case 'WARN':
      case 'STALE':
        return scheme.error;
      case 'CATCHUP':
      case 'SKIP':
      case 'CANCEL':
        return Colors.orange.shade800;
      default:
        return scheme.outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final canExact = _state['canScheduleExact'] == true;
    final snaps = (_state['snapshots'] as List?) ?? const [];

    return Scaffold(
      appBar: AppBar(title: const Text('提醒诊断日志')),
      body: Column(
        children: <Widget>[
          Expanded(
            child: !_initialLoaded
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _reload,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 32),
                      children: <Widget>[
                        Card(
                          margin: EdgeInsets.zero,
                          color: scheme.surfaceContainerHighest,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              '怎么测（最重要）\n'
                              '1. 先点下方“清空日志”，再做一次干净测试。\n'
                              '2. 新建一条 2～3 分钟后的提醒并保存，然后按 Home 退回桌面（或从最近任务把 App 划掉），在到点前不要再打开 App。\n'
                              '3. 等通知弹出后（哪怕迟到弹出），再打开 App 进本页点“复制全部日志”发给我。\n'
                              '说明：本页每 2 秒自动刷新，数据只存在本机，不联网不上传。',
                              style: const TextStyle(
                                fontSize: 12.5,
                                height: 1.45,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Card(
                          margin: EdgeInsets.zero,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '当前原生快照与系统状态（实时）',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '系统精确闹钟权限 canScheduleExactAlarms: $canExact',
                                ),
                                Text(
                                  '提醒设置里的准点开关: ${ref.watch(settingsControllerProvider).exactEnabled}',
                                ),
                                Text(
                                  'AOSP 电池优化白名单: ${_state['isIgnoringBatteryOpt']}（HyperOS 上仅供参考）',
                                ),
                                const Divider(height: 16),
                                Text(
                                  '原生持久化快照共 ${snaps.length} 条：',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                for (final item in snaps.take(12))
                                  if (item is Map)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: SelectableText(
                                        'id=${item['id']}「${item['title']}」下次=${_fmtMs(item['nextMs'])} '
                                        '队列=${item['count']} 精确=${item['exact']}/${item['effectiveExact']} '
                                        'auto停=${item['autoDisabled']}',
                                        style: const TextStyle(fontSize: 11.5),
                                      ),
                                    ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '事件日志（从新到旧，共 ${_logs.length} 条）',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 6),
                        if (_logs.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: Text(
                                '暂无日志，先点下方“清空日志”或做一次定时测试',
                                style: TextStyle(color: scheme.outline),
                              ),
                            ),
                          )
                        else
                          for (final entry in _logs)
                            Card(
                              margin: const EdgeInsets.only(bottom: 6),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    SizedBox(
                                      width: 100,
                                      child: Text(
                                        _fmtMs(entry['ts']),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: scheme.outline,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      margin: const EdgeInsets.only(
                                        right: 6,
                                        top: 1,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _tagColor(
                                          entry['tag'].toString(),
                                          scheme,
                                        ).withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        entry['tag'].toString(),
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: _tagColor(
                                            entry['tag'].toString(),
                                            scheme,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: SelectableText(
                                        entry['detail'].toString(),
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('clear_diagnostic_logs_button'),
                      onPressed: _confirmClear,
                      child: const Text('清空日志'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      key: const Key('copy_diagnostic_logs_button'),
                      onPressed: _copyAll,
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('复制全部日志（发给我）'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
