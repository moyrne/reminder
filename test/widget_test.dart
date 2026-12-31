import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reminder/app.dart';
import 'package:reminder/application/providers.dart';
import 'package:reminder/data/database.dart';
import 'package:reminder/data/reminder_repository.dart';
import 'package:reminder/presentation/settings/diagnostic_log_page.dart';
import 'package:reminder/presentation/settings/settings_page.dart';
import 'package:reminder/domain/recurrence_calculator.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import 'support/test_doubles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late FakeReminderScheduler scheduler;
  late FakeNotificationGateway gateway;
  late SharedPreferences prefs;

  Future<void> pumpHarness(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          locationProvider.overrideWithValue(tz.UTC),
          reminderSchedulerProvider.overrideWithValue(scheduler),
          notificationGatewayProvider.overrideWithValue(gateway),
        ],
        child: const ReminderApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> cleanUp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
    await db.close();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.memory();
    scheduler = FakeReminderScheduler(canExact: true);
    gateway = FakeNotificationGateway(enabled: true);
  });

  testWidgets('空列表、新建一次性提醒与首页展示完整流程', (tester) async {
    await pumpHarness(tester);

    expect(find.text('提醒'), findsWidgets);
    expect(find.text('还没有提醒'), findsOneWidget);

    await tester.tap(find.byKey(const Key('add_reminder_button')));
    await tester.pumpAndSettle();

    expect(find.text('新建提醒'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('reminder_title_field')), '喝水');

    // 空标题校验通过（已有标题），直接保存未来的一次性提醒。
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save_reminder_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save_reminder_button')));
    await tester.pumpAndSettle();

    expect(find.text('新建提醒'), findsNothing);
    expect(find.text('喝水'), findsOneWidget);
    expect(find.textContaining('仅一次'), findsOneWidget);
    expect(scheduler.scheduled, hasLength(1));

    await cleanUp(tester);
  });

  testWidgets('空标题与每周未选星期显示校验错误且不触发权限弹窗', (tester) async {
    gateway.enabled = false;
    await pumpHarness(tester);

    await tester.tap(find.byKey(const Key('add_reminder_button')));
    await tester.pumpAndSettle();

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save_reminder_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save_reminder_button')));
    await tester.pumpAndSettle();
    expect(find.text('标题不能为空'), findsOneWidget);
    expect(gateway.requestCalls, 0);
    expect(find.text('开启提醒通知'), findsNothing);

    await tester.enterText(find.byKey(const Key('reminder_title_field')), '周会');
    await tester.tap(find.byKey(const Key('rule_type_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('每周').last);
    await tester.pumpAndSettle();

    // 取消默认选中的星期。
    final startWeekday = asWallDate(
      DateTime.now().add(const Duration(minutes: 10)),
    ).weekday;
    await tester.ensureVisible(find.byKey(Key('weekday_$startWeekday')));
    await tester.tap(find.byKey(Key('weekday_$startWeekday')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('save_reminder_button')));
    await tester.tap(find.byKey(const Key('save_reminder_button')));
    await tester.pumpAndSettle();

    expect(find.textContaining('星期'), findsWidgets);
    expect(gateway.requestCalls, 0);
    expect(await ReminderRepository(db).getAll(), isEmpty);

    await cleanUp(tester);
  });

  testWidgets('首次保存遇到拒绝通知权限先解释再允许保存，首页显示权限横幅', (tester) async {
    gateway.enabled = false;
    gateway.grantOnRequest = false;
    await pumpHarness(tester);

    await tester.tap(find.byKey(const Key('add_reminder_button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('reminder_title_field')),
      '权限降级提醒',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save_reminder_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save_reminder_button')));
    await tester.pumpAndSettle();

    expect(find.text('开启提醒通知'), findsOneWidget);
    await tester.tap(find.text('继续保存'));
    await tester.pumpAndSettle();

    expect(find.text('权限降级提醒'), findsOneWidget);
    expect(find.text('通知权限未开启，无法收到提醒'), findsOneWidget);
    expect((await ReminderRepository(db).getAll()).single.title, '权限降级提醒');

    await cleanUp(tester);
  });

  testWidgets('首页启停开关和删除确认能同步取消系统闹钟', (tester) async {
    await pumpHarness(tester);
    final now = DateTime.now().toUtc();
    final id = await ReminderRepository(db).insert(
      Reminder(
        title: '可停用提醒',
        startLocal: asWallDate(DateTime.now().add(const Duration(hours: 2))),
        rule: RecurrenceRule.daily(),
        nextTriggerUtc: now.add(const Duration(hours: 2)),
        createdAt: now,
        updatedAt: now,
      ),
    );
    scheduler.scheduled[id] = ScheduledCall(
      id: id,
      title: '可停用提醒',
      note: null,
      triggerInstantsUtc: <DateTime>[now.add(const Duration(hours: 2))],
      exhaustive: false,
      exact: true,
      sound: true,
      vibrate: true,
    );

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.text('可停用提醒'), findsOneWidget);

    await tester.tap(find.byKey(Key('toggle_$id')));
    await tester.pumpAndSettle();
    expect(scheduler.scheduled, isEmpty);
    expect(find.textContaining('已停用'), findsOneWidget);

    // 滑掉删除并确认。
    await tester.drag(find.text('可停用提醒'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('删除提醒'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('可停用提醒'), findsOneWidget);

    await tester.drag(find.text('可停用提醒'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();

    expect(find.text('可停用提醒'), findsNothing);
    expect(await ReminderRepository(db).getById(id), isNull);

    await cleanUp(tester);
  });

  testWidgets('设置页展示权限状态、开关持久化并可进入诊断日志', (tester) async {
    const diagnosticChannel = MethodChannel(
      'com.moyrn.reminder/native_scheduler',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(diagnosticChannel, (call) async {
          if (call.method == 'getDiagnosticState') {
            return <String, Object?>{};
          }
          if (call.method == 'getDiagnosticLogs') {
            return <Map<String, Object?>>[];
          }
          return null;
        });
    await pumpHarness(tester);
    await tester.tap(find.byKey(const Key('open_settings_button')));
    await tester.pumpAndSettle();

    expect(find.text('设置'), findsWidgets);
    expect(find.text('通知权限'), findsOneWidget);

    final settingsList = find
        .descendant(
          of: find.byType(SettingsPage),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.byKey(const Key('refresh_time_tile')),
      200,
      scrollable: settingsList,
    );
    await tester.pumpAndSettle();
    expect(find.text('04:00'), findsOneWidget);
    await tester.tap(find.byKey(const Key('refresh_time_tile')));
    await tester.pumpAndSettle();
    final dialogContext = tester.element(find.byType(TimePickerDialog));
    Navigator.of(dialogContext).pop(const TimeOfDay(hour: 5, minute: 30));
    await tester.pumpAndSettle();
    expect(prefs.getInt('settings_refresh_minutes'), 5 * 60 + 30);
    expect(find.text('05:30'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const Key('sound_switch')),
      200,
      scrollable: settingsList,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sound_switch')));
    await tester.pumpAndSettle();
    expect(prefs.getBool('settings_sound_enabled'), isFalse);

    await tester.scrollUntilVisible(
      find.byKey(const Key('exact_alarm_switch')),
      -200,
      scrollable: settingsList,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('exact_alarm_switch')));
    await tester.pumpAndSettle();
    expect(prefs.getBool('settings_exact_enabled'), isFalse);

    await tester.scrollUntilVisible(
      find.byKey(const Key('open_diagnostic_log_button')),
      250,
      scrollable: settingsList,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open_diagnostic_log_button')));
    await tester.pumpAndSettle();
    expect(find.byType(DiagnosticLogPage), findsOneWidget);

    await cleanUp(tester);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(diagnosticChannel, null);
  });
}
