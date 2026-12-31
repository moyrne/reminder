import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reminder/application/providers.dart';
import 'package:reminder/domain/completion_record.dart';
import 'package:reminder/domain/cycle_state.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:reminder/presentation/calendar/completion_calendar_page.dart';
import 'package:reminder/presentation/detail/reminder_detail_page.dart';
import 'package:reminder/presentation/edit/edit_reminder_page.dart';
import 'package:reminder/presentation/formatters.dart';
import 'package:reminder/presentation/settings/settings_page.dart';
import 'package:timezone/timezone.dart' as tz;

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage>
    with WidgetsBindingObserver {
  final Set<int> _busyIds = <int>{};
  final Set<int> _removedIds = <int>{};
  Timer? _refreshTimer;
  bool _startupSyncStarted = false;
  bool _handlingLaunchIntent = false;
  bool _nativeSyncInFlight = false;
  late Stream<List<Reminder>> _stream;
  late Stream<List<CompletionRecord>> _completionsStream;
  List<Reminder>? _lastItems;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _stream = _newStream();
    _completionsStream = ref
        .read(completionRepositoryProvider)
        .watchAllCompletions();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runStartupSync();
      _checkLaunchReminder();
    });
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _refreshStatuses();
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshStatuses();
      _checkLaunchReminder();
    }
  }

  Future<void> _runStartupSync() async {
    if (_startupSyncStarted || !mounted) return;
    _startupSyncStarted = true;
    try {
      await ref.read(reminderServiceProvider).synchronizeAll();
    } on Object {
      // Startup sync is best-effort; rows with failures remain editable.
    } finally {
      _refreshList();
    }
  }

  Stream<List<Reminder>> _newStream() =>
      ref.read(reminderRepositoryProvider).watchAll();

  void _refreshList() {
    if (!mounted) return;
    setState(() => _stream = _newStream());
  }

  void _refreshStatuses() {
    if (!mounted) return;
    setState(() {
      _stream = _newStream();
    });
    ref.invalidate(notificationPermissionProvider);
    ref.invalidate(exactAlarmPermissionProvider);
    unawaited(_syncNativeSnapshotsIntoDb());
  }

  Future<void> _syncNativeSnapshotsIntoDb() async {
    if (_nativeSyncInFlight) return;
    _nativeSyncInFlight = true;
    try {
      await ref.read(reminderServiceProvider).syncFromNativeSnapshots();
      if (mounted) _refreshList();
    } on Object {
      // 下次刷新重试。
    } finally {
      _nativeSyncInFlight = false;
    }
  }

  Future<void> _checkLaunchReminder() async {
    if (_handlingLaunchIntent) return;
    _handlingLaunchIntent = true;
    try {
      final id = await ref
          .read(reminderSchedulerProvider)
          .consumeLaunchReminderId();
      if (id != null && mounted) {
        await _openDetail(reminderId: id);
      }
    } on Object {
      // Native bridge not available in non-Android previews/tests.
    } finally {
      _handlingLaunchIntent = false;
    }
  }

  Future<void> _openEditor({int? reminderId}) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EditReminderPage(reminderId: reminderId),
      ),
    );
    if (mounted) _refreshStatuses();
  }

  Future<void> _openDetail({required int reminderId}) async {
    final reminderFuture = ref
        .read(reminderRepositoryProvider)
        .getById(reminderId);
    final completionsFuture = ref
        .read(completionRepositoryProvider)
        .getCompletionsForReminder(reminderId);
    final reminder = await reminderFuture;
    final completions = await completionsFuture;
    if (!mounted) return;
    await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ReminderDetailPage(
          reminderId: reminderId,
          initialReminder: reminder,
          initialCompletions: completions,
        ),
      ),
    );
    if (mounted) _refreshStatuses();
  }

  Future<void> _openCalendar() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const CompletionCalendarPage()),
    );
  }

  Future<void> _toggleComplete(Reminder reminder, bool completed) async {
    if (_busyIds.contains(reminder.id)) return;
    setState(() => _busyIds.add(reminder.id));
    try {
      final message = await ref
          .read(reminderServiceProvider)
          .setCurrentCycleCompleted(reminder, completed);
      if (mounted && message != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
        );
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('操作失败：$error'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busyIds.remove(reminder.id));
        _refreshList();
      }
    }
  }

  Future<void> _openSettings() async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));
    _refreshStatuses();
  }

  Future<void> _toggle(Reminder reminder, bool enabled) async {
    if (_busyIds.contains(reminder.id)) return;
    setState(() => _busyIds.add(reminder.id));
    try {
      await ref.read(reminderServiceProvider).setEnabled(reminder, enabled);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString()),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(reminder.id));
    }
  }

  Future<void> _retry(Reminder reminder) async {
    if (_busyIds.contains(reminder.id)) return;
    setState(() => _busyIds.add(reminder.id));
    try {
      final outcome = await ref
          .read(reminderServiceProvider)
          .retrySchedule(reminder.id);
      if (mounted) {
        final text =
            outcome.warning ??
            (outcome.reminder.enabled ? '已重新注册提醒' : '已清理提醒状态');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
        );
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString()),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(reminder.id));
      _refreshList();
    }
  }

  Future<bool> _confirmDelete(Reminder reminder) async {
    return await showDialog<bool>(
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
        ) ??
        false;
  }

  Future<void> _handleDismissed(Reminder reminder) async {
    setState(() => _removedIds.add(reminder.id));
    try {
      await ref.read(reminderServiceProvider).deleteReminder(reminder.id);
    } on Object catch (error) {
      if (mounted) {
        setState(() => _removedIds.remove(reminder.id));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('删除失败：$error'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _enableNotifications() async {
    final gateway = ref.read(notificationGatewayProvider);
    final granted = await gateway.requestNotificationsPermission();
    ref.invalidate(notificationPermissionProvider);
    if (!granted && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('通知权限仍未开启，可在系统设置中手动允许'),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: '系统设置',
            onPressed: () {
              unawaited(
                ref.read(reminderSchedulerProvider).openNotificationSettings(),
              );
            },
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final notificationsEnabled =
        ref.watch(notificationPermissionProvider).asData?.value ?? true;
    final exactEnabled = ref.watch(settingsControllerProvider).exactEnabled;
    final exactAllowed =
        ref.watch(exactAlarmPermissionProvider).asData?.value ?? true;

    return Scaffold(
      appBar: AppBar(
        title: const Text('提醒'),
        actions: <Widget>[
          IconButton(
            key: const Key('open_calendar_button'),
            tooltip: '完成日历',
            onPressed: _openCalendar,
            icon: const Icon(Icons.calendar_month_outlined),
          ),
          IconButton(
            key: const Key('open_settings_button'),
            tooltip: '设置',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        key: const Key('add_reminder_button'),
        tooltip: '新建提醒',
        onPressed: () => _openEditor(),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: <Widget>[
          if (!notificationsEnabled)
            _StatusBanner(
              icon: Icons.notifications_off_outlined,
              message: '通知权限未开启，无法收到提醒',
              actionLabel: '开启通知',
              onAction: _enableNotifications,
              isError: true,
            ),
          if (exactEnabled && !exactAllowed)
            _StatusBanner(
              icon: Icons.schedule_outlined,
              message: '未开启准时提醒权限，提醒可能延迟。',
              actionLabel: '去授权',
              onAction: () => unawaited(
                ref.read(reminderSchedulerProvider).openExactAlarmSettings(),
              ),
            ),
          Expanded(
            child: StreamBuilder<List<Reminder>>(
              stream: _stream,
              initialData: _lastItems,
              builder: (context, snapshot) {
                final all = snapshot.data;
                if (all == null) {
                  if (snapshot.hasError) {
                    return _EmptyOrError(
                      icon: Icons.error_outline,
                      title: '加载提醒失败',
                      message: '${snapshot.error}',
                      onAction: _refreshList,
                      actionLabel: '重新加载',
                    );
                  }
                  return const Center(child: CircularProgressIndicator());
                }
                _lastItems = all;
                final items = all
                    .where((item) => !_removedIds.contains(item.id))
                    .toList(growable: false);
                if (items.isEmpty) {
                  return RefreshIndicator(
                    onRefresh: _runStartupSync,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const <Widget>[
                        SizedBox(height: 140),
                        _EmptyPlaceholder(),
                      ],
                    ),
                  );
                }
                final location = ref.watch(locationProvider);
                return StreamBuilder<List<CompletionRecord>>(
                  stream: _completionsStream,
                  builder: (context, completionSnapshot) {
                    final completedDatesByReminder = <int, Set<String>>{};
                    for (final c
                        in completionSnapshot.data ??
                            const <CompletionRecord>[]) {
                      (completedDatesByReminder[c.reminderId] ??= <String>{})
                          .add(c.localDate);
                    }
                    final refreshMinutes = ref
                        .watch(settingsControllerProvider)
                        .refreshMinutes;
                    final sortedItems = sortCycleItems(
                      items,
                      completedDatesByReminder,
                      nowUtc: DateTime.now().toUtc(),
                      location: location,
                      refreshMinutes: refreshMinutes,
                    );
                    final completedVisibleCount = sortedItems
                        .where((i) => i.cycle.isChecked)
                        .length;
                    return RefreshIndicator(
                      onRefresh: () async {
                        await ref
                            .read(reminderServiceProvider)
                            .synchronizeAll();
                        _refreshStatuses();
                      },
                      child: ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.only(bottom: 96),
                        itemCount: sortedItems.length + 1,
                        itemBuilder: (context, index) {
                          if (index == 0) {
                            return Padding(
                              key: const Key('today_completion_summary'),
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                              child: Text(
                                '本次已完成 $completedVisibleCount 项',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            );
                          }
                          final entry = sortedItems[index - 1];
                          final item = entry.reminder;
                          final busy = _busyIds.contains(item.id);
                          return Dismissible(
                            key: ValueKey<String>('dismiss_${item.id}'),
                            direction: DismissDirection.endToStart,
                            confirmDismiss: (_) => _confirmDelete(item),
                            onDismissed: (_) =>
                                unawaited(_handleDismissed(item)),
                            background: Container(
                              alignment: Alignment.centerRight,
                              margin: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 6,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .errorContainer,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Icon(
                                Icons.delete_outline,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onErrorContainer,
                              ),
                            ),
                            child: _ReminderTile(
                              reminder: item,
                              cycle: entry.cycle,
                              busy: busy,
                              location: location,
                              onToggle: (value) =>
                                  unawaited(_toggle(item, value)),
                              onToggleComplete: (value) =>
                                  unawaited(_toggleComplete(item, value)),
                              onRetry: () => unawaited(_retry(item)),
                              onTap: () => _openDetail(reminderId: item.id),
                            ),
                          );
                        },
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.isError = false,
  });

  final IconData icon;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      color: isError ? scheme.errorContainer : scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message, style: const TextStyle(fontSize: 13)),
            ),
            TextButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }
}

class _ReminderTile extends StatelessWidget {
  const _ReminderTile({
    required this.reminder,
    required this.cycle,
    required this.busy,
    required this.location,
    required this.onToggle,
    required this.onToggleComplete,
    required this.onRetry,
    required this.onTap,
  });

  final Reminder reminder;
  final CycleState cycle;
  final bool busy;
  final tz.Location location;
  final ValueChanged<bool> onToggle;
  final ValueChanged<bool> onToggleComplete;
  final VoidCallback onRetry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasError = reminder.lastError != null;
    final timeText = formatCycleTime(cycle.scheduledUtc, location);
    final nextTimeText = formatCycleTime(cycle.nextNotifyUtc, location);
    final String timeLine;
    final String? nextLine;
    switch (cycle.status) {
      case CycleStatus.firedUnconfirmed:
        timeLine = '$timeText · ${reminder.rule.describe()}';
        nextLine = cycle.nextNotifyUtc != null ? '下次通知：$nextTimeText' : null;
      case CycleStatus.upcoming:
        timeLine = '$timeText · ${reminder.rule.describe()}';
        nextLine = null;
      case CycleStatus.skippedUpcoming:
        timeLine = '$timeText · ${reminder.rule.describe()}';
        nextLine = cycle.nextNotifyUtc != null
            ? '下次通知：$nextTimeText'
            : '后续不再提醒';
      case CycleStatus.completed:
        timeLine = '$timeText · ${reminder.rule.describe()}';
        nextLine = cycle.nextNotifyUtc != null ? '下次通知：$nextTimeText' : null;
      case CycleStatus.disabled:
        timeLine = '已停用 · ${reminder.rule.describe()}';
        nextLine = null;
    }

    final isReminded = cycle.status == CycleStatus.firedUnconfirmed;
    final card = Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      shape: isReminded
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: scheme.primary, width: 1.5),
            )
          : null,
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.fromLTRB(6, 10, 12, 10),
        leading: Checkbox(
          key: Key('complete_${reminder.id}'),
          value: cycle.isChecked,
          onChanged: busy || cycle.status == CycleStatus.disabled
              ? null
              : (value) => onToggleComplete(value ?? false),
        ),
        title: Text(
          reminder.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: reminder.enabled && !cycle.isChecked ? null : scheme.outline,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(timeLine),
              if (nextLine != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    nextLine,
                    style: TextStyle(fontSize: 12, color: scheme.outline),
                  ),
                ),
              if (reminder.note != null && reminder.note!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    reminder.note!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: scheme.outline),
                  ),
                ),
              if (hasError)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    reminder.lastError!,
                    style: TextStyle(fontSize: 12, color: scheme.error),
                  ),
                ),
            ],
          ),
        ),
        trailing: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: <Widget>[
            if (hasError && reminder.enabled)
              TextButton(
                key: Key('retry_${reminder.id}'),
                onPressed: busy ? null : onRetry,
                child: const Text('重试'),
              ),
            busy
                ? const SizedBox(
                    width: 28,
                    height: 28,
                    child: Padding(
                      padding: EdgeInsets.all(6),
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : Switch(
                    key: Key('toggle_${reminder.id}'),
                    value: reminder.enabled,
                    onChanged: onToggle,
                  ),
          ],
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.only(top: isReminded ? 10 : 0),
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          card,
          if (isReminded)
            Positioned(
              left: 38,
              top: -5,
              child: Container(
                key: Key('reminded_badge_${reminder.id}'),
                height: 21,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(11),
                ),
                alignment: Alignment.center,
                child: Text(
                  '已提醒',
                  style: TextStyle(
                    fontSize: 11,
                    height: 1,
                    color: scheme.onPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyPlaceholder extends StatelessWidget {
  const _EmptyPlaceholder();

  @override
  Widget build(BuildContext context) {
    return const _EmptyOrError(
      icon: Icons.notifications_none,
      title: '还没有提醒',
      message: '点击右下角 + 创建第一条提醒',
    );
  }
}

class _EmptyOrError extends StatelessWidget {
  const _EmptyOrError({
    required this.icon,
    required this.title,
    required this.message,
    this.onAction,
    this.actionLabel,
  });

  final IconData icon;
  final String title;
  final String message;
  final VoidCallback? onAction;
  final String? actionLabel;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 56, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center),
            if (onAction != null && actionLabel != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: FilledButton(
                  onPressed: onAction,
                  child: Text(actionLabel!),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
