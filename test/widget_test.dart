import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:taskmate/app/app.dart';
import 'package:taskmate/features/notifications/models/delivered_notification.dart';
import 'package:taskmate/features/notifications/models/reminder_rule.dart';
import 'package:taskmate/features/notifications/providers/notification_providers.dart';
import 'package:taskmate/features/notifications/services/native_alarm_bridge.dart';
import 'package:taskmate/features/notifications/services/notification_service.dart';
import 'package:taskmate/features/tasks/models/task_enums.dart';
import 'package:taskmate/features/tasks/providers/task_providers.dart';

class _NoOpNativeAlarmBridge extends NativeAlarmBridge {
  const _NoOpNativeAlarmBridge();

  @override
  bool get isSupported => false;
}

void main() {
  Future<void> pumpTaskMateApp(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          notificationServiceProvider.overrideWithValue(
            InAppNotificationService(prefs),
          ),
          nativeAlarmBridgeProvider.overrideWithValue(
            const _NoOpNativeAlarmBridge(),
          ),
          nowStreamProvider.overrideWith((ref) => Stream.value(DateTime.now())),
        ],
        child: const TaskMateApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('navigates across all 5 bottom navigation sections', (
    tester,
  ) async {
    await pumpTaskMateApp(tester);

    expect(find.text('TaskMate'), findsOneWidget);
    expect(find.text('Welcome to TaskMate'), findsOneWidget);

    await tester.tap(find.text('Tasks'));
    await tester.pumpAndSettle();
    expect(find.text('All Tasks'), findsOneWidget);

    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsOneWidget);

    await tester.tap(find.text('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('No reminder records'), findsOneWidget);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Profile & Settings'), findsOneWidget);
  });

  testWidgets('creates, edits, completes, reopens, and deletes a task', (
    tester,
  ) async {
    await pumpTaskMateApp(tester);

    // Open Quick Add from Home
    await tester.tap(find.text('Quick Add'));
    await tester.pumpAndSettle();

    expect(find.text('New Task'), findsOneWidget);

    // Enter title and save
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Task Title *'),
      'Apply Leave',
    );
    await tester.ensureVisible(find.text('Save Task'));
    await tester.tap(find.text('Save Task'));
    await tester.pumpAndSettle(const Duration(seconds: 5));

    // Task appears on Home Dashboard
    expect(find.text('Apply Leave'), findsWidgets);

    // Open Task Details
    await tester.tap(find.text('Apply Leave').first);
    await tester.pumpAndSettle();
    expect(find.text('Task Details'), findsOneWidget);
    expect(find.text('Mark Completed'), findsOneWidget);

    // Edit Task title
    await tester.tap(find.byTooltip('Edit Task'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Task'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Task Title *'),
      'Apply Annual Leave',
    );
    await tester.ensureVisible(find.text('Save Changes'));
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(find.text('Apply Annual Leave'), findsOneWidget);

    // Mark Completed
    await tester.tap(find.text('Mark Completed'));
    await tester.pumpAndSettle();
    expect(find.text('Reopen Task'), findsOneWidget);

    // Reopen Task
    await tester.tap(find.text('Reopen Task'));
    await tester.pumpAndSettle();
    expect(find.text('Mark Completed'), findsOneWidget);

    // Delete Task with confirmation
    await tester.tap(find.byTooltip('Delete Task'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Task'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Welcome to TaskMate'), findsOneWidget);
  });

  testWidgets('validates missing title on Add Task screen', (tester) async {
    await pumpTaskMateApp(tester);

    await tester.tap(find.text('Quick Add'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Save Task'));
    await tester.tap(find.text('Save Task'));
    await tester.pumpAndSettle();

    expect(find.text('Please enter a task title.'), findsOneWidget);
  });

  testWidgets('switches theme mode from Dark to Light on Profile screen', (
    tester,
  ) async {
    await pumpTaskMateApp(tester);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    // Verify initially dark theme
    MaterialApp appBefore = tester.widget(find.byType(MaterialApp));
    expect(appBefore.themeMode, ThemeMode.dark);

    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();

    MaterialApp appAfter = tester.widget(find.byType(MaterialApp));
    expect(appAfter.themeMode, ThemeMode.light);
  });

  testWidgets('searches and filters tasks on All Tasks screen', (tester) async {
    await pumpTaskMateApp(tester);

    // Create first task
    await tester.tap(find.text('Quick Add'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Task Title *'),
      'Prepare Presentation',
    );
    await tester.tap(find.text('Save Task'));
    await tester.pumpAndSettle();

    // Create second task
    await tester.tap(find.text('Quick Add'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Task Title *'),
      'Buy Groceries',
    );
    await tester.tap(find.text('Save Task'));
    await tester.pumpAndSettle();

    // Switch to Tasks tab
    await tester.tap(find.text('Tasks'));
    await tester.pumpAndSettle();
    expect(find.text('Prepare Presentation'), findsOneWidget);
    expect(find.text('Buy Groceries'), findsOneWidget);

    // Search for "Presentation"
    await tester.enterText(find.byType(TextField), 'Presentation');
    await tester.pumpAndSettle();
    expect(find.text('Prepare Presentation'), findsOneWidget);
    expect(find.text('Buy Groceries'), findsNothing);
  });

  testWidgets('launches Test Alarm screen from Profile and dismisses cleanly', (
    tester,
  ) async {
    await pumpTaskMateApp(tester);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    final testAlarmFinder = find.text('Test Alarm Sound & Screen');
    await tester.drag(
      find.byType(SingleChildScrollView).last,
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(testAlarmFinder);
    await tester.pumpAndSettle();
    await tester.tap(testAlarmFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('TEST ALARM'), findsOneWidget);
    expect(find.text('Test Alarm – TaskMate'), findsOneWidget);
    expect(find.text('Dismiss'), findsOneWidget);
    expect(find.text('Snooze 10m'), findsOneWidget);

    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();

    expect(find.text('Profile & Settings'), findsOneWidget);
  });

  testWidgets('distinguishes Scheduled and Delivered views in Notifications', (
    tester,
  ) async {
    await pumpTaskMateApp(tester);

    await tester.tap(find.text('Notifications'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Scheduled ('), findsOneWidget);
    expect(find.text('Delivered (0)'), findsOneWidget);

    await tester.tap(find.text('Delivered (0)'));
    await tester.pumpAndSettle();

    expect(find.text('No delivered notifications yet'), findsOneWidget);
  });

  testWidgets('renders truthful blocked/fallback status in Delivered History', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = DeliveredNotificationStorage(prefs);
    await storage.append(
      DeliveredNotificationRecord(
        id: 'blocked_1',
        taskId: 't_1',
        taskTitle: 'Background Alarm',
        priority: TaskPriority.urgent,
        dueDateTime: DateTime(2026, 12, 5, 13, 29),
        deliveredAt: DateTime(2026, 12, 5, 13, 19),
        reason: '10 minutes before deadline',
        alertLevel: ReminderAlertLevel.alarm,
        deliveryOutcome: AlarmDeliveryOutcome.blocked,
        stages: const ['broadcast_received', 'alarm_service_blocked'],
        diagnosticNote: 'Foreground service blocked by OEM background policy',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          notificationServiceProvider.overrideWithValue(
            InAppNotificationService(prefs),
          ),
          nativeAlarmBridgeProvider.overrideWithValue(
            const _NoOpNativeAlarmBridge(),
          ),
          nowStreamProvider.overrideWith((ref) => Stream.value(DateTime.now())),
        ],
        child: const TaskMateApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Notifications'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delivered (1)'));
    await tester.pumpAndSettle();

    expect(find.text('Background Alarm'), findsOneWidget);
    expect(find.text('Blocked / Suppressed'), findsOneWidget);
    expect(find.text('Service Blocked'), findsOneWidget);
    expect(
      find.text('Foreground service blocked by OEM background policy'),
      findsOneWidget,
    );

    await tester.tap(find.text('Background Alarm'));
    await tester.pumpAndSettle();

    expect(
      find.text('Task "Background Alarm" is no longer in your task list.'),
      findsOneWidget,
    );
    expect(find.text('This task is no longer available.'), findsNothing);
  });
}
