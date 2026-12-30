import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reminder/application/providers.dart';
import 'package:reminder/data/database.dart';
import 'package:reminder/data/reminder_repository.dart';
import 'package:reminder/domain/recurrence_calculator.dart';
import 'package:reminder/domain/recurrence_rule.dart';
import 'package:reminder/domain/reminder.dart';
import 'package:reminder/presentation/home/home_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../support/test_doubles.dart';

void main() {
  testWidgets('首页多次切后台再回前台重建订阅时不丢数据也不卡 loading', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.memory();
    final now = DateTime.now().toUtc();
    await ReminderRepository(db).insert(
      Reminder(
        title: '常驻提醒',
        startLocal: wallDateTime(2027, 1, 1, 8),
        rule: RecurrenceRule.daily(),
        nextTriggerUtc: now.add(const Duration(hours: 1)),
        createdAt: now,
        updatedAt: now,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          locationProvider.overrideWithValue(tz.UTC),
          reminderSchedulerProvider.overrideWithValue(FakeReminderScheduler()),
          notificationGatewayProvider.overrideWithValue(
            FakeNotificationGateway(),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: const HomePage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('常驻提醒'), findsOneWidget);

    for (var round = 0; round < 4; round++) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(milliseconds: 50));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      // 立即刷新的一帧里也应保留旧数据，而不是显示加载转圈。
      expect(find.text('常驻提醒'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('常驻提醒'), findsOneWidget);
    }

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });
}
