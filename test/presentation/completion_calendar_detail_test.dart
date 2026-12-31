import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reminder/app.dart';
import 'package:reminder/application/providers.dart';
import 'package:reminder/data/completion_repository.dart';
import 'package:reminder/data/database.dart';
import 'package:reminder/data/reminder_repository.dart';
import 'package:reminder/domain/completion_record.dart';
import 'package:reminder/domain/recurrence_calculator.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:reminder/presentation/detail/reminder_detail_page.dart';
import 'package:reminder/presentation/settings/settings_page.dart';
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
  late int reminderId;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.memory();
    scheduler = FakeReminderScheduler(canExact: true);
    gateway = FakeNotificationGateway(enabled: true);

    final now = DateTime.now().toUtc();
    reminderId = await ReminderRepository(db).insert(
      Reminder(
        title: '每天拉伸',
        note: '拉伸十分钟',
        startLocal: asWallDate(now.add(const Duration(hours: 3))),
        rule: RecurrenceRule.daily(),
        enabled: true,
        nextTriggerUtc: now.add(const Duration(hours: 3)),
        createdAt: now,
        updatedAt: now,
      ),
    );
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
    await tester.pumpAndSettle();
  }

  Future<void> cleanUp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
    await db.close();
  }

  testWidgets('首页勾选完成→日历查看与撤销→详情页勾选与编辑全链路', (tester) async {
    await pumpApp(tester);

    expect(find.byKey(Key('complete_$reminderId')), findsOneWidget);
    expect(find.text('本次已完成 0 项'), findsOneWidget);
    final titleColorBefore = tester
        .widget<Text>(find.text('每天拉伸'))
        .style
        ?.color;

    await tester.tap(find.byKey(Key('complete_$reminderId')));
    await tester.pumpAndSettle();

    expect(find.text('本次已完成 1 项'), findsOneWidget);
    expect(find.text('已跳过本次通知'), findsNothing);
    expect(find.text('已完成'), findsNothing);
    final titleColorAfter = tester.widget<Text>(find.text('每天拉伸')).style?.color;
    expect(titleColorAfter, isNotNull);
    expect(titleColorAfter, isNot(titleColorBefore));

    // 首页点击条目进入详情页而不是编辑页。
    await tester.tap(find.text('每天拉伸'));
    await tester.pumpAndSettle();
    expect(find.text('提醒详情'), findsOneWidget);
    expect(find.byKey(const Key('reminder_title_field')), findsNothing);
    expect(find.text('拉伸十分钟'), findsOneWidget);

    expect(find.text('取消完成'), findsOneWidget);
    expect(find.byKey(const Key('detail_completion_chip')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('detail_completion_chip')),
        matching: find.text('已完成'),
      ),
      findsOneWidget,
    );
    expect(find.text('本次状态'), findsNothing);

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byKey(const Key('detail_more_button')),
      ),
      findsOneWidget,
    );
    // 停用/删除收进右上角下拉菜单，菜单收起时不占用底部布局。
    expect(find.byKey(const Key('detail_toggle_enabled_button')), findsNothing);
    expect(find.byKey(const Key('detail_delete_button')), findsNothing);

    // 详情页取消完成再勾选完成，状态实时更新。
    await tapDetailKey(tester, const Key('detail_complete_button'));
    expect(find.text('完成'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('detail_completion_chip')),
        matching: find.text('未完成'),
      ),
      findsOneWidget,
    );

    await tapDetailKey(tester, const Key('detail_complete_button'));
    expect(find.text('取消完成'), findsOneWidget);

    // 右上角下拉菜单里的停用/启用可用且文案随状态切换。
    await tester.tap(find.byKey(const Key('detail_more_button')));
    await tester.pumpAndSettle();
    expect(find.text('停用'), findsOneWidget);
    await tester.tap(find.byKey(const Key('detail_toggle_enabled_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('detail_more_button')));
    await tester.pumpAndSettle();
    expect(find.text('启用'), findsOneWidget);
    expect(find.text('停用'), findsNothing);
    await tester.tap(find.byKey(const Key('detail_toggle_enabled_button')));
    await tester.pumpAndSettle();
    expect(find.text('启用'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('本次已完成 1 项'), findsOneWidget);

    // 打开日历页查看今天完成记录并撤销。
    await tester.tap(find.byKey(const Key('open_calendar_button')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();

    expect(find.text('完成日历'), findsOneWidget);
    expect(find.textContaining('完成 1 件事'), findsOneWidget);
    expect(find.text('每天拉伸'), findsOneWidget);

    await tester.tap(find.byKey(const Key('calendar_next_month')));
    await tester.pumpAndSettle();
    expect(find.textContaining('完成 0 件事'), findsOneWidget);
    await tester.tap(find.text('回到今天'));
    await tester.pumpAndSettle();
    expect(find.textContaining('完成 1 件事'), findsOneWidget);

    // 等待底部提示 SnackBar 消失，避免遮挡列表底部的撤销按钮。
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    final undoButtons = find.widgetWithText(TextButton, '撤销');
    expect(undoButtons, findsWidgets);
    await tester.ensureVisible(undoButtons.first);
    await tester.pumpAndSettle();
    await tester.tap(undoButtons.first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '撤销'));
    await tester.pumpAndSettle();

    expect(find.text('这一天还没有完成记录'), findsOneWidget);
    expect(find.textContaining('完成 0 件事'), findsOneWidget);

    await cleanUp(tester);
  });

  testWidgets('长备注超出屏幕时详情页底部三个按钮与右上角编辑始终固定可见', (tester) async {
    final now = DateTime.now();
    final longNoteId = await ReminderRepository(db).insert(
      Reminder(
        title: '长备注固定按钮验证',
        note: '这是一段很长的备注内容用来验证底部按钮不需要滚动即可看到。' * 80,
        startLocal: asWallDate(now.add(const Duration(hours: 3))),
        nextTriggerUtc: now.add(const Duration(hours: 3)).toUtc(),
        rule: RecurrenceRule.daily(),
        enabled: true,
        createdAt: now.toUtc(),
        updatedAt: now.toUtc(),
      ),
    );
    expect(longNoteId, isNot(reminderId));

    await pumpApp(tester);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('长备注固定按钮验证'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('长备注固定按钮验证'));
    await tester.pumpAndSettle();

    expect(find.text('提醒详情'), findsOneWidget);
    final screenSize = tester.view.physicalSize / tester.view.devicePixelRatio;
    for (final key in <Key>[
      const Key('detail_complete_button'),
      const Key('detail_more_button'),
    ]) {
      final finder = find.byKey(key);
      expect(finder, findsOneWidget, reason: '$key 应存在于组件树');
      expect(tester.getTopLeft(finder).dy, greaterThanOrEqualTo(0));
      expect(
        tester.getBottomLeft(finder).dy,
        lessThanOrEqualTo(screenSize.height),
        reason: '$key 不应被挤出屏幕底部',
      );
    }
    expect(find.textContaining('勾选将取消本次定时通知'), findsNothing);

    // 不滚动列表，直接点底部完成按钮与右上角菜单中的停用项。
    await tester.tap(find.byKey(const Key('detail_complete_button')));
    await tester.pumpAndSettle();
    expect(find.text('取消完成'), findsOneWidget);

    await tester.tap(find.byKey(const Key('detail_more_button')));
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('停用'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    await tester.tap(find.byKey(const Key('detail_toggle_enabled_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('detail_more_button')));
    await tester.pumpAndSettle();
    expect(find.text('启用'), findsOneWidget);
    await tester.tapAt(const Offset(20, 300));
    await tester.pumpAndSettle();

    await cleanUp(tester);
  });

  testWidgets('点击已删除提醒详情显示不存在提示；设置页自启动回退指引正常', (tester) async {
    scheduler.launchReminderId = 987654321; // 不存在的提醒 ID
    await pumpApp(tester);
    await tester.pumpAndSettle();

    expect(find.text('提醒详情'), findsOneWidget);
    expect(find.text('这条提醒已被删除或不存在'), findsOneWidget);
    await tester.tap(find.text('返回首页'));
    await tester.pumpAndSettle();
    expect(find.text('提醒详情'), findsNothing);

    await tester.tap(find.byKey(const Key('open_settings_button')));
    await tester.pumpAndSettle();

    final settingsScrollable = find
        .descendant(
          of: find.byType(SettingsPage),
          matching: find.byType(Scrollable),
        )
        .first;

    await scrollSettingsToKey(
      tester,
      settingsScrollable,
      const Key('open_battery_optimization_button'),
    );
    await tester.tap(find.byKey(const Key('open_battery_optimization_button')));
    await tester.pumpAndSettle();
    expect(scheduler.openSettingsCalls, contains(3));

    await scrollSettingsToKey(
      tester,
      settingsScrollable,
      const Key('open_autostart_button'),
    );
    await tester.tap(find.byKey(const Key('open_autostart_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('autostart_manual_dialog')), findsOneWidget);
    expect(find.text('手动开启自启动'), findsOneWidget);
    expect(find.textContaining('自启动管理'), findsWidgets);

    await tester.tap(find.byKey(const Key('autostart_dialog_close_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('autostart_manual_dialog')), findsNothing);

    scheduler.autoStartResult = 'autostart';
    await scrollSettingsToKey(
      tester,
      settingsScrollable,
      const Key('open_autostart_button'),
    );
    await tester.tap(find.byKey(const Key('open_autostart_button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('已尝试打开自启动管理页'), findsOneWidget);

    await cleanUp(tester);
  });

  testWidgets('首页与详情页不单设完成状态标签，勾选以勾选框和置灰标题表达', (tester) async {
    final nowUtc = DateTime.now().toUtc();
    final nowWall = asWallDate(nowUtc);
    var startWall = wallDateTime(nowWall.year, nowWall.month, nowWall.day, 4);
    if (nowWall.isBefore(startWall)) {
      final prev = DateTime.utc(nowWall.year, nowWall.month, nowWall.day - 1);
      startWall = wallDateTime(prev.year, prev.month, prev.day, 4);
    }
    final repo = ReminderRepository(db);
    final id = await repo.insert(
      Reminder(
        title: '晨间牛奶',
        startLocal: startWall,
        rule: RecurrenceRule.daily(),
        enabled: true,
        nextTriggerUtc: startWall.add(const Duration(days: 1)),
        createdAt: nowUtc,
        updatedAt: nowUtc,
      ),
    );
    final saved = (await repo.getById(id))!;
    await CompletionRepository(db).markCompleted(
      reminder: saved,
      localDate: formatLocalDateKey(startWall),
      completedAtUtc: nowUtc,
    );

    await pumpApp(tester);
    expect(find.text('已完成'), findsNothing);
    expect(find.text('未完成'), findsNothing);
    expect(find.textContaining('已跳过'), findsNothing);
    expect(find.textContaining('待确认'), findsNothing);
    expect(tester.widget<Text>(find.text('晨间牛奶')).style?.color, isNotNull);
    expect(tester.widget<Text>(find.text('每天拉伸')).style?.color, isNull);

    await tester.tap(find.text('晨间牛奶'));
    await tester.pumpAndSettle();
    expect(find.text('取消完成'), findsOneWidget);
    expect(find.byKey(const Key('detail_completion_chip')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('detail_completion_chip')),
        matching: find.text('已完成'),
      ),
      findsOneWidget,
    );
    expect(find.text('本次状态'), findsNothing);

    await cleanUp(tester);
  });

  testWidgets('首页仅对已提醒未确认项显示已提醒标记，未开始与已勾项不显示', (tester) async {
    final nowUtc = DateTime.now().toUtc();
    final nowWall = asWallDate(nowUtc);
    var firedStart = wallDateTime(nowWall.year, nowWall.month, nowWall.day, 4);
    if (nowWall.isBefore(firedStart)) {
      final prev = DateTime.utc(nowWall.year, nowWall.month, nowWall.day - 1);
      firedStart = wallDateTime(prev.year, prev.month, prev.day, 4);
    }
    final firedId = await ReminderRepository(db).insert(
      Reminder(
        title: '响过还没勾',
        startLocal: firedStart,
        rule: RecurrenceRule.daily(),
        enabled: true,
        nextTriggerUtc: firedStart.add(const Duration(days: 1)),
        createdAt: nowUtc,
        updatedAt: nowUtc,
      ),
    );

    await pumpApp(tester);
    expect(find.text('已提醒'), findsOneWidget);
    expect(find.text('已完成'), findsNothing);
    expect(find.text('未完成'), findsNothing);
    final badge = find.byKey(Key('reminded_badge_$firedId'));
    expect(badge, findsOneWidget);
    final badgeRect = tester.getRect(badge);
    final titleRect = tester.getRect(find.text('响过还没勾'));
    // 骑在卡片顶框线上：位于标题上方但贴近标题（约一个胶囊高度内），且靠左。
    expect(badgeRect.center.dy, lessThan(titleRect.top));
    expect(badgeRect.center.dy, greaterThan(titleRect.top - 30));
    expect(badgeRect.left, lessThan(titleRect.left));

    // 从首页进入详情页：已提醒未勾项的详情页状态 Chip 显示「已提醒」。
    await tester.tap(find.text('响过还没勾'));
    await tester.pumpAndSettle();
    expect(find.text('完成'), findsOneWidget);
    expect(find.text('取消完成'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('detail_completion_chip')),
        matching: find.text('已提醒'),
      ),
      findsOneWidget,
    );
    expect(find.text('本次状态'), findsNothing);

    await cleanUp(tester);
  });

  testWidgets('详情页完成记录首帧未返回前不显示猜测状态，到齐后直接显示已完成', (tester) async {
    final nowUtc = DateTime.now().toUtc();
    final nowWall = asWallDate(nowUtc);
    var startWall = wallDateTime(nowWall.year, nowWall.month, nowWall.day, 4);
    if (nowWall.isBefore(startWall)) {
      final prev = DateTime.utc(nowWall.year, nowWall.month, nowWall.day - 1);
      startWall = wallDateTime(prev.year, prev.month, prev.day, 4);
    }
    final repo = ReminderRepository(db);
    final id = await repo.insert(
      Reminder(
        title: '晚间复盘',
        startLocal: startWall,
        rule: RecurrenceRule.daily(),
        enabled: true,
        nextTriggerUtc: startWall.add(const Duration(days: 1)),
        createdAt: nowUtc,
        updatedAt: nowUtc,
      ),
    );
    final saved = (await repo.getById(id))!;
    await CompletionRepository(db).markCompleted(
      reminder: saved,
      localDate: formatLocalDateKey(startWall),
      completedAtUtc: nowUtc,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          locationProvider.overrideWithValue(tz.UTC),
          reminderSchedulerProvider.overrideWithValue(scheduler),
          notificationGatewayProvider.overrideWithValue(gateway),
          completionRepositoryProvider.overrideWithValue(
            _DelayedCompletionRepository(db, const Duration(milliseconds: 500)),
          ),
        ],
        child: MaterialApp(home: ReminderDetailPage(reminderId: id)),
      ),
    );

    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('detail_completion_chip')), findsNothing);
      expect(find.byKey(const Key('detail_complete_button')), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      expect(find.text('已提醒'), findsNothing);
      expect(find.text('未完成'), findsNothing);
      expect(find.text('完成'), findsNothing);
    }

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('detail_completion_chip')),
        matching: find.text('已完成'),
      ),
      findsOneWidget,
    );
    expect(find.text('取消完成'), findsOneWidget);
    expect(find.text('已提醒'), findsNothing);
    expect(find.text('未完成'), findsNothing);

    await cleanUp(tester);
  });
}

class _DelayedCompletionRepository extends CompletionRepository {
  _DelayedCompletionRepository(super.db, this.delay);

  final Duration delay;

  @override
  Stream<List<CompletionRecord>> watchCompletionsForReminder(int reminderId) {
    final inner = super.watchCompletionsForReminder(reminderId);
    late final StreamController<List<CompletionRecord>> controller;
    StreamSubscription<List<CompletionRecord>>? sub;
    Timer? timer;
    controller = StreamController<List<CompletionRecord>>(
      onListen: () {
        timer = Timer(delay, () {
          sub = inner.listen(
            controller.add,
            onError: controller.addError,
            onDone: controller.close,
          );
        });
      },
      onCancel: () {
        timer?.cancel();
        return sub?.cancel();
      },
    );
    return controller.stream.asBroadcastStream();
  }
}

Future<void> ensureDetailKeyVisible(WidgetTester tester, Key key) async {
  final finder = find.byKey(key);
  if (finder.evaluate().isEmpty) {
    await tester.dragUntilVisible(
      finder,
      find.byType(ListView).first,
      const Offset(0, -160),
    );
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> tapDetailKey(WidgetTester tester, Key key) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
  await ensureDetailKeyVisible(tester, key);
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

Future<void> scrollSettingsToKey(
  WidgetTester tester,
  Finder scrollable,
  Key key,
) async {
  final finder = find.byKey(key);
  if (finder.evaluate().isNotEmpty) {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    return;
  }
  // 优先向下找；找不到再向上找。
  try {
    await tester.scrollUntilVisible(
      finder,
      180,
      scrollable: scrollable,
      maxScrolls: 20,
    );
  } on StateError {
    await tester.scrollUntilVisible(
      finder,
      -180,
      scrollable: scrollable,
      maxScrolls: 30,
    );
  }
  await tester.pumpAndSettle();
}
