import 'dart:developer' as developer;

import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const int kMaintenanceAlarmId = 1900000001;

/// Uses android_alarm_manager_plus only as a periodic maintenance trigger.
/// Its Dart callback immediately schedules a lifecycle-managed native JobService
/// so async database and scheduling work is never cut short by process teardown.
Future<void> initializePeriodicMaintenance() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await AndroidAlarmManager.initialize();
    await AndroidAlarmManager.periodic(
      const Duration(hours: 12),
      kMaintenanceAlarmId,
      reminderMaintenanceAlarmCallback,
      allowWhileIdle: true,
      wakeup: true,
      rescheduleOnReboot: true,
      params: const <String, dynamic>{'kind': 'maintenance'},
    );
  } on Object catch (error, stackTrace) {
    developer.log(
      '初始化周期维护闹钟失败（提醒主路径不受影响）',
      name: 'reminder.maintenance',
      error: error,
      stackTrace: stackTrace,
    );
  }
}

@pragma('vm:entry-point')
void reminderMaintenanceAlarmCallback(int id) {
  WidgetsFlutterBinding.ensureInitialized();
  const MethodChannel('com.moyrn.reminder/native_scheduler').invokeMethod<void>(
    'scheduleMaintenanceSync',
    <String, Object?>{'delayMs': 500},
  );
}
