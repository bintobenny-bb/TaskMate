import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/calendar/screens/calendar_screen.dart';
import '../../features/home/screens/home_screen.dart';
import '../../features/notifications/providers/notification_providers.dart';
import '../../features/notifications/screens/alarm_screen.dart';
import '../../features/notifications/screens/notifications_screen.dart';
import '../../features/notifications/services/android_notification_service.dart';
import '../../features/notifications/services/native_alarm_bridge.dart';
import '../../features/profile/screens/profile_screen.dart';
import '../../features/tasks/models/task_enums.dart';
import '../../features/tasks/providers/task_providers.dart';
import '../../features/tasks/screens/task_details_screen.dart';
import '../../features/tasks/screens/tasks_screen.dart';
import '../providers/navigation_provider.dart';

/// Root 5-tab navigation shell with startup/resume reminder reconciliation
/// and automatic routing to [AlarmScreen] or [TaskDetailsScreen] on alerts.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  static const List<Widget> _pages = [
    HomeScreen(),
    TasksScreen(),
    CalendarScreen(),
    NotificationsScreen(),
    ProfileScreen(),
  ];

  AppLifecycleListener? _lifecycleListener;
  StreamSubscription<String>? _tapSub;
  StreamSubscription<void>? _deliverySub;
  StreamSubscription<Map<dynamic, dynamic>>? _alarmEventSub;
  bool _isAlarmRouteOpen = false;
  Route<dynamic>? _activeAlarmRoute;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onResume: _onAppResumed,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeNotificationPlumbing();
    });
  }

  Future<void> _initializeNotificationPlumbing() async {
    final notifService = ref.read(notificationServiceProvider);
    final bridge = ref.read(nativeAlarmBridgeProvider);

    if (bridge.isSupported) {
      final (active, nativeLaunchTaskId) = await (
        bridge.getActiveAlarm(),
        bridge.consumeLaunchAlarmTaskId(),
      ).wait;
      if (active != null) {
        ref.read(activeAlarmProvider.notifier).setAlarm(active);
      } else if (nativeLaunchTaskId != null && nativeLaunchTaskId.isNotEmpty) {
        ref.read(pendingTapTaskIdProvider.notifier).setTaskId(
              nativeLaunchTaskId,
            );
      }

      _alarmEventSub = bridge.alarmEventsStream.listen((event) {
        final type = event['type'] as String?;
        if (type == 'alarm_started' && event['alarm'] is Map) {
          final payload = NativeAlarmPayload.fromMap(
            event['alarm'] as Map<dynamic, dynamic>,
          );
          ref.read(activeAlarmProvider.notifier).setAlarm(payload);
          ref.read(tasksProvider.notifier).reconcileReminders();
        } else if (type == 'alarm_stopped') {
          ref.read(activeAlarmProvider.notifier).clear();
          _closeAlarmRouteIfOpen();
          ref.read(tasksProvider.notifier).reconcileReminders();
        } else if (type == 'alarm_action') {
          final action = event['action'] as String?;
          final taskId = event['taskId'] as String?;
          if (action == 'open_task' && taskId != null && taskId.isNotEmpty) {
            ref.read(pendingTapTaskIdProvider.notifier).setTaskId(taskId);
            return;
          }
          ref.read(activeAlarmProvider.notifier).clear();
          _closeAlarmRouteIfOpen();
          if (action == 'complete' && taskId != null && taskId.isNotEmpty) {
            ref
                .read(tasksProvider.notifier)
                .setTaskStatus(taskId, TaskStatus.completed);
          }
          ref.read(tasksProvider.notifier).reconcileReminders();
        }
      });
    }

    if (notifService is AndroidNotificationService) {
      await notifService.initialize();

      _tapSub = notifService.onNotificationTapTaskId.listen((taskId) {
        ref.read(pendingTapTaskIdProvider.notifier).setTaskId(taskId);
      });
      _deliverySub = notifService.onDeliveryHistoryChanged.listen((_) {
        ref.read(deliveredHistoryProvider.notifier).refresh();
      });

      final launchTaskId = notifService.consumeInitialLaunchTaskId();
      if (launchTaskId != null && launchTaskId.isNotEmpty) {
        ref.read(pendingTapTaskIdProvider.notifier).setTaskId(launchTaskId);
      }

      // Request notification permission politely on first launch on Android 13+
      final perms = await notifService.checkPermissions();
      if (!perms.canDeliver) {
        await notifService.requestNotificationPermission();
      }
    }

    await ref.read(tasksProvider.notifier).reconcileReminders();
  }

  void _onAppResumed() {
    ref.read(tasksProvider.notifier).reconcileReminders();
  }

  @override
  void dispose() {
    _lifecycleListener?.dispose();
    _tapSub?.cancel();
    _deliverySub?.cancel();
    _alarmEventSub?.cancel();
    super.dispose();
  }

  void _openAlarmRouteIfNeeded(NativeAlarmPayload alarm) {
    if (_isAlarmRouteOpen || !mounted) return;
    _isAlarmRouteOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final route = MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => AlarmScreen(alarm: alarm),
      );
      _activeAlarmRoute = route;
      await Navigator.of(context).push(route);
      if (identical(_activeAlarmRoute, route)) {
        _activeAlarmRoute = null;
      }
      _isAlarmRouteOpen = false;
    });
  }

  void _closeAlarmRouteIfOpen() {
    final route = _activeAlarmRoute;
    if (route == null || !mounted) return;
    if (route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
    _activeAlarmRoute = null;
    _isAlarmRouteOpen = false;
  }

  void _openTappedTask(String taskId) {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      ref.read(pendingTapTaskIdProvider.notifier).clear();
      if (taskId == 'test_alarm_task') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Test Alarm verification — not linked to a saved task.'),
          ),
        );
        return;
      }
      final tasks = await ref.read(tasksProvider.future);
      if (!mounted) return;
      final exists = tasks.any((t) => t.id == taskId);
      if (!exists) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('This task was deleted or is no longer available.'),
          ),
        );
        return;
      }
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => TaskDetailsScreen(taskId: taskId),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentIndex = ref.watch(selectedTabProvider);
    final alertCount = ref.watch(unacknowledgedAlertCountProvider);

    ref.listen<NativeAlarmPayload?>(activeAlarmProvider, (_, next) {
      if (next != null) {
        _openAlarmRouteIfNeeded(next);
      }
    });

    ref.listen<String?>(pendingTapTaskIdProvider, (_, taskId) {
      if (taskId != null && taskId.isNotEmpty) {
        _openTappedTask(taskId);
      }
    });

    return Scaffold(
      body: IndexedStack(
        index: currentIndex,
        children: _pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: currentIndex,
        onDestinationSelected: (index) {
          ref.read(selectedTabProvider.notifier).setTab(index);
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          const NavigationDestination(
            icon: Icon(Icons.check_box_outlined),
            selectedIcon: Icon(Icons.check_box_rounded),
            label: 'Tasks',
          ),
          const NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month_rounded),
            label: 'Calendar',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: alertCount > 0,
              label: Text('$alertCount'),
              child: const Icon(Icons.notifications_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: alertCount > 0,
              label: Text('$alertCount'),
              child: const Icon(Icons.notifications_rounded),
            ),
            label: 'Notifications',
          ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
