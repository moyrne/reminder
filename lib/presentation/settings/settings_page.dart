import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reminder/application/providers.dart';
import 'package:reminder/presentation/settings/diagnostic_log_page.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshPermissions();
  }

  void _refreshPermissions() {
    if (!mounted) return;
    ref.invalidate(notificationPermissionProvider);
    ref.invalidate(exactAlarmPermissionProvider);
  }

  Future<void> _enableNotifications() async {
    final gateway = ref.read(notificationGatewayProvider);
    final granted = await gateway.requestNotificationsPermission();
    ref.invalidate(notificationPermissionProvider);
    if (!granted && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('通知权限尚未开启，可在系统设置中手动允许'),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: '系统设置',
            onPressed: () => unawaited(
              ref.read(reminderSchedulerProvider).openNotificationSettings(),
            ),
          ),
        ),
      );
    }
  }

  Future<void> _setExactEnabled(bool value) async {
    await ref.read(settingsControllerProvider.notifier).setExactEnabled(value);
    ref.invalidate(exactAlarmPermissionProvider);
    if (!value || !mounted) return;
    final canExact = await ref
        .read(reminderSchedulerProvider)
        .canScheduleExactAlarms();
    if (!canExact && mounted) {
      await ref.read(reminderSchedulerProvider).openExactAlarmSettings();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('未开启系统权限，提醒可能延迟'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _pickRefreshTime() async {
    final current = ref.read(settingsControllerProvider).refreshMinutes;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (picked == null || !mounted) return;
    await ref
        .read(settingsControllerProvider.notifier)
        .setRefreshMinutes(picked.hour * 60 + picked.minute);
  }

  String _formatRefreshMinutes(int minutes) {
    final h = (minutes ~/ 60).toString().padLeft(2, '0');
    final m = (minutes % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  Future<void> _showVendorGuide() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('厂商后台与自启动说明'),
        content: const SingleChildScrollView(
          child: Text(
            '部分国产系统会限制后台提醒，建议在系统设置中为本应用开启“自启动”，并将省电策略设为“无限制”。\n\n'
            '• 自启动：在系统设置的应用管理中找到本应用开启，或前往系统自带的手机管家 / 安全中心的自启动管理开启。\n'
            '• 省电策略：在应用详情的电池 / 省电设置中，选择“无限制”或允许后台运行。\n\n'
            '注意：从最近任务卡片滑掉应用不等于“强行停止”；若用户在系统设置中点击“强行停止”，Android 会暂停本应用的闹钟，直到下次手动打开应用。',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('知道了'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              unawaited(
                ref.read(reminderSchedulerProvider).openAppDetailsSettings(),
              );
            },
            child: const Text('打开应用详情'),
          ),
        ],
      ),
    );
  }

  Future<void> _openAutoStart() async {
    final result = await ref
        .read(reminderSchedulerProvider)
        .openAutoStartSettings();
    if (!mounted) return;
    if (result == 'autostart') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已尝试打开自启动管理页，请找到「提醒」并开启自启动'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    // 系统限制直接跳转时先在本应用内展示手动指引（弹窗不会被外部设置页遮挡）。
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('autostart_manual_dialog'),
        title: const Text('手动开启自启动'),
        content: const SingleChildScrollView(
          child: Text(
            '当前系统限制了直接跳转到自启动子页面，请按以下路径手动开启「提醒」：\n\n'
            '• 小米 / 红米（含澎湃 OS）：手机管家 → 应用管理 → 权限 → 自启动管理 → 开启「提醒」；\n'
            '  也可在 设置 → 应用设置 → 应用管理 → 提醒 → 自启动 中开启。\n'
            '• 华为 / 荣耀：设置 → 应用和服务 → 应用启动管理 → 提醒 → 关闭自动管理并允许自启动。\n'
            '• OPPO / 一加 / realme：设置 → 应用 → 应用管理 → 提醒 → 允许自启动。\n'
            '• vivo / iQOO：设置 → 应用与权限 → 权限管理 → 自启动 → 允许「提醒」。',
          ),
        ),
        actions: <Widget>[
          TextButton(
            key: const Key('autostart_dialog_close_button'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('知道了'),
          ),
          FilledButton(
            key: const Key('manual_open_app_details_button'),
            onPressed: () {
              Navigator.of(dialogContext).pop();
              unawaited(
                ref.read(reminderSchedulerProvider).openAppDetailsSettings(),
              );
            },
            child: const Text('打开应用详情'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsControllerProvider);
    final notificationsEnabled =
        ref.watch(notificationPermissionProvider).asData?.value ?? true;
    final exactAllowed =
        ref.watch(exactAlarmPermissionProvider).asData?.value ?? true;

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text('权限状态', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                ListTile(
                  leading: Icon(
                    notificationsEnabled
                        ? Icons.notifications_active_outlined
                        : Icons.notifications_off_outlined,
                    color: notificationsEnabled
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.error,
                  ),
                  title: const Text('通知权限'),
                  subtitle: Text(notificationsEnabled ? '已开启' : '未开启'),
                  trailing: notificationsEnabled
                      ? TextButton(
                          onPressed: () => unawaited(
                            ref
                                .read(reminderSchedulerProvider)
                                .openNotificationSettings(),
                          ),
                          child: const Text('系统设置'),
                        )
                      : FilledButton.tonal(
                          onPressed: _enableNotifications,
                          child: const Text('申请权限'),
                        ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const Key('exact_alarm_switch'),
                  secondary: Icon(
                    exactAllowed ? Icons.alarm_on : Icons.schedule_outlined,
                  ),
                  title: const Text('准点提醒'),
                  subtitle: Text(
                    exactAllowed && settings.exactEnabled
                        ? '已开启'
                        : settings.exactEnabled
                        ? '未授权，提醒可能延迟'
                        : '已关闭',
                  ),
                  value: settings.exactEnabled,
                  onChanged: _setExactEnabled,
                ),
                const Divider(height: 1),
                ListTile(
                  key: const Key('battery_optimization_tile'),
                  leading: const Icon(Icons.battery_saver_outlined),
                  title: const Text('电池优化'),
                  trailing: Wrap(
                    spacing: 0,
                    children: <Widget>[
                      TextButton(
                        key: const Key('open_battery_app_details_button'),
                        onPressed: () => unawaited(
                          ref
                              .read(reminderSchedulerProvider)
                              .openAppDetailsSettings(),
                        ),
                        child: const Text('详情'),
                      ),
                      TextButton(
                        key: const Key('open_battery_optimization_button'),
                        onPressed: () => unawaited(
                          ref
                              .read(reminderSchedulerProvider)
                              .openBatteryOptimizationSettings(),
                        ),
                        child: const Text('去设置'),
                      ),
                    ],
                  ),
                  onTap: () => unawaited(
                    ref
                        .read(reminderSchedulerProvider)
                        .openBatteryOptimizationSettings(),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  key: const Key('open_autostart_tile'),
                  leading: const Icon(Icons.rocket_launch_outlined),
                  title: const Text('厂商自启动管理'),
                  subtitle: const Text('减少后台被清理导致的漏提醒'),
                  trailing: TextButton(
                    key: const Key('open_autostart_button'),
                    onPressed: () => unawaited(_openAutoStart()),
                    child: const Text('去开启'),
                  ),
                  onTap: () => unawaited(_openAutoStart()),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.notifications_outlined),
                  title: const Text('通知横幅与声音设置'),
                  subtitle: const Text('设置横幅、锁屏与提示音'),
                  trailing: TextButton(
                    onPressed: () => unawaited(
                      ref
                          .read(reminderSchedulerProvider)
                          .openNotificationSettings(),
                    ),
                    child: const Text('去设置'),
                  ),
                  onTap: () => unawaited(
                    ref
                        .read(reminderSchedulerProvider)
                        .openNotificationSettings(),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.phone_android_outlined),
                  title: const Text('厂商自启动说明'),
                  subtitle: const Text('部分机型后台设置指引'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => unawaited(_showVendorGuide()),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text('提醒方式', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                ListTile(
                  key: const Key('refresh_time_tile'),
                  leading: const Icon(Icons.schedule_outlined),
                  title: const Text('刷新时间'),
                  subtitle: const Text('每天到点更新首页完成状态'),
                  trailing: Text(
                    _formatRefreshMinutes(settings.refreshMinutes),
                  ),
                  onTap: () => unawaited(_pickRefreshTime()),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const Key('sound_switch'),
                  secondary: const Icon(Icons.volume_up_outlined),
                  title: const Text('提示音'),
                  value: settings.soundEnabled,
                  onChanged: (value) => unawaited(
                    ref
                        .read(settingsControllerProvider.notifier)
                        .setSoundEnabled(value),
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const Key('vibration_switch'),
                  secondary: const Icon(Icons.vibration_outlined),
                  title: const Text('振动'),
                  value: settings.vibrationEnabled,
                  onChanged: (value) => unawaited(
                    ref
                        .read(settingsControllerProvider.notifier)
                        .setVibrationEnabled(value),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              key: const Key('open_diagnostic_log_button'),
              leading: const Icon(Icons.bug_report_outlined),
              title: const Text('诊断日志'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => const DiagnosticLogPage(),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text('关于与隐私', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                '提醒是一款本地离线的个人提醒工具，所有标题、备注与周期规则仅保存在本机，不注册账号、不上传云端。\n\n'
                '支持 Android 8.0 及以上。请勿在系统设置中点击“强行停止”；部分国产机型需额外允许自启动或忽略电池优化。',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
