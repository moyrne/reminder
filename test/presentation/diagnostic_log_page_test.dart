import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reminder/application/providers.dart';
import 'package:reminder/presentation/settings/diagnostic_log_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.moyrn.reminder/native_scheduler');
  var clearCalls = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    clearCalls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'getDiagnosticState':
              return <String, Object?>{
                'nowMs': 1798536000000,
                'canScheduleExact': true,
                'isIgnoringBatteryOpt': false,
                'snapshots': <Map<String, Object?>>[
                  <String, Object?>{
                    'id': 3,
                    'title': '测试提醒',
                    'nextMs': 1798535880000,
                    'count': 1,
                    'exact': true,
                    'effectiveExact': true,
                    'autoDisabled': false,
                  },
                ],
              };
            case 'getDiagnosticLogs':
              return <Map<String, Object?>>[
                <String, Object?>{
                  'ts': 1798535880120,
                  'tag': 'FIRE',
                  'detail': '正常闹钟接收器已执行 id=3 比计划晚=120ms 已调用系统通知接口',
                },
                <String, Object?>{
                  'ts': 1798535700000,
                  'tag': 'ARM',
                  'detail': '排入精确闹钟 id=3 方式=setExactAndAllowWhileIdle',
                },
              ];
            case 'clearDiagnosticLogs':
              clearCalls++;
              return true;
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets('诊断日志页展示快照状态与事件日志，清空后重新加载', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsControllerProvider.overrideWith(SettingsController.new),
        ],
        child: const MaterialApp(home: DiagnosticLogPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('提醒诊断日志'), findsWidgets);
    expect(find.textContaining('正常闹钟接收器已执行'), findsOneWidget);
    expect(find.textContaining('排入精确闹钟'), findsOneWidget);
    expect(find.textContaining('id=3「测试提醒」'), findsOneWidget);

    await tester.tap(find.byKey(const Key('clear_diagnostic_logs_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '清空'));
    await tester.pumpAndSettle();
    expect(clearCalls, 1);
  });
}
