import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reminder/app.dart';
import 'package:reminder/application/providers.dart';
import 'package:reminder/data/database.dart';
import 'package:reminder/data/reminder_repository.dart';
import 'package:reminder/domain/recurrence_calculator.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../support/test_doubles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late FakeReminderScheduler scheduler;
  late FakeNotificationGateway gateway;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.memory();
    scheduler = FakeReminderScheduler(canExact: true);
    gateway = FakeNotificationGateway(enabled: true);
  });

  Future<void> pumpApp(WidgetTester tester) async {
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

  Future<void> disposeApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
    await db.close();
  }

  testWidgets('点击通知携带的 reminder_id 打开详情页，点编辑后保存详情与首页同步更新', (tester) async {
    final now = DateTime.now().toUtc();
    final id = await ReminderRepository(db).insert(
      Reminder(
        title: '通知里的提醒',
        note: '原备注',
        startLocal: asWallDate(DateTime.now().add(const Duration(hours: 2))),
        rule: RecurrenceRule.weekly(weekdays: <int>[1, 3, 5]),
        nextTriggerUtc: now.add(const Duration(hours: 2)),
        createdAt: now,
        updatedAt: now,
      ),
    );
    scheduler.launchReminderId = id;

    await pumpApp(tester);
    await tester.pumpAndSettle();

    // 通知点击进入详情页，而不是直接进编辑页。
    expect(find.text('提醒详情'), findsOneWidget);
    expect(find.byKey(const Key('reminder_title_field')), findsNothing);
    expect(find.text('通知里的提醒'), findsOneWidget);
    expect(find.text('原备注'), findsOneWidget);
    expect(find.text('重复方式'), findsOneWidget);

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byKey(const Key('detail_more_button')),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('detail_more_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('detail_edit_button')), findsOneWidget);
    expect(
      find.byKey(const Key('detail_toggle_enabled_button')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('detail_delete_button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('detail_edit_button')));
    await tester.pumpAndSettle();

    expect(find.text('编辑提醒'), findsOneWidget);
    final titleField = tester.widget<TextField>(
      find.byKey(const Key('reminder_title_field')),
    );
    expect(titleField.controller!.text, '通知里的提醒');
    final noteField = tester.widget<TextField>(
      find.byKey(const Key('reminder_note_field')),
    );
    expect(noteField.controller!.text, '原备注');

    await tester.enterText(
      find.byKey(const Key('reminder_title_field')),
      '修改后的深链提醒',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save_reminder_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save_reminder_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('reminder_title_field')), findsNothing);
    expect((await ReminderRepository(db).getById(id))!.title, '修改后的深链提醒');
    await tester.drag(find.byType(ListView).first, const Offset(0, 500));
    await tester.pumpAndSettle();
    expect(find.text('修改后的深链提醒'), findsOneWidget);
    expect(scheduler.scheduled, hasLength(1));
    expect(scheduler.scheduled[id], isNotNull);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('修改后的深链提醒'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('编辑页保留日期框并将重复方式上移到日期行上方', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('add_reminder_button')));
    await tester.pumpAndSettle();

    final dropdownY = tester
        .getTopLeft(find.byKey(const Key('rule_type_dropdown')))
        .dy;
    final dateY = tester
        .getTopLeft(find.byKey(const Key('start_date_button')))
        .dy;
    expect(dropdownY, lessThan(dateY), reason: '重复方式应位于日期选择行上方');
    expect(find.byKey(const Key('start_date_button')), findsOneWidget);
    expect(find.text('提醒日期与时间'), findsOneWidget);

    await tester.tap(find.byKey(const Key('rule_type_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('每天').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('start_date_button')), findsOneWidget);
    expect(find.textContaining('周期起始日期'), findsWidgets);

    await disposeApp(tester);
  });

  testWidgets('切换每周和每月时展示对应配置项，开启每月最后一天隐藏日期选择', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('add_reminder_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('rule_type_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('每月').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('month_day_dropdown')), findsOneWidget);
    expect(find.byKey(const Key('weekday_1')), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('last_day_switch')));
    await tester.tap(find.byKey(const Key('last_day_switch')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('month_day_dropdown')), findsNothing);
    expect(
      tester
          .widget<SwitchListTile>(find.byKey(const Key('last_day_switch')))
          .value,
      isTrue,
    );

    await tester.ensureVisible(find.byKey(const Key('rule_type_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('rule_type_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('每周').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('weekday_1')), findsOneWidget);
    expect(find.byKey(const Key('interval_field')), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('未开启准时权限时首页横幅提示可能延迟', (tester) async {
    scheduler.canExact = false;
    await pumpApp(tester);
    await tester.pumpAndSettle();

    expect(find.text('未开启准时提醒权限，提醒可能延迟。'), findsOneWidget);
    expect(find.text('去授权'), findsOneWidget);
    await tester.tap(find.text('去授权'));
    await tester.pumpAndSettle();
    expect(scheduler.openSettingsCalls, contains(1));

    await disposeApp(tester);
  });
}
