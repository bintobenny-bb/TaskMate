# TaskMate – Smart Task & Reminder

A modern, offline-capable Flutter & Android productivity application built with **Material Design 3**, **Riverpod**, **local persistence**, **Android local notifications**, and a **native Kotlin deadline alarm system**.

> **Current Milestone: Phase 2 (Smart Reminder Engine, Android Notifications & Alarm System)**
> Phase 2 adds configurable priority-based reminder scheduling, exact/relative custom reminders, real Android notifications (`flutter_local_notifications` + `timezone`), continuous audible alarms via a native Android foreground service (`AlarmForegroundService`), a dedicated `AlarmScreen` with Snooze/Dismiss/Mark Completed, reboot/timezone recovery, genuine delivered notification history, and a debug APK (`build/app/outputs/flutter-apk/app-debug.apk`).

---

## Implemented Phase 2 Features

### 1. Smart Automatic Reminder Engine
- Pure, testable planning layer (`ReminderPlanner` & `ReminderEngineService`) driven by `ReminderScheduleConfig`.
- **Default Priority Cadences (Configurable in Profile & Settings)**:
  - **Low**: 24 hours, 1 hour before deadline
  - **Medium**: 24 hours, 6 hours, 1 hour before deadline
  - **High**: 48 hours, 24 hours, 6 hours, 1 hour, 30 minutes, 10 minutes before deadline
  - **Urgent**: 48 hours, 24 hours, 12 hours, 6 hours, 1 hour, 30 minutes, 10 minutes, 5 minutes before deadline
- Automatically skips past reminder timestamps, handles tasks created shortly before deadlines, deduplicates overlapping timestamps, and derives stable 31-bit notification IDs (`taskmateNotificationId`) so edits/reconciliations never create duplicates.

### 2. Custom Reminder System
- Modes: **Automatic (Smart)**, **Custom**, **Auto + Custom**, or **No Reminders**.
- Custom reminders support:
  - **Relative offsets** in Minutes, Hours, or Days before the deadline (add, edit, delete).
  - **Exact date & time** pinned via native date and time pickers (add, edit, delete).
- Duplicate timestamps/offsets are deduplicated automatically.

### 3. Android Local Notifications & Native Alarm Engine
- **Standard & Alert Reminders** (`AndroidNotificationService` via `flutter_local_notifications` + `timezone` + `flutter_timezone`):
  - Priority-specific Android notification channels (`taskmate_low`, `taskmate_medium`, `taskmate_high`, `taskmate_urgent`).
  - Tap-to-open `TaskDetailsScreen` (including cold app launch via `getNotificationAppLaunchDetails()`).
  - Exact scheduling (`AndroidScheduleMode.exactAllowWhileIdle`) when permitted, with safe inexact fallback (`AndroidScheduleMode.inexactAllowWhileIdle`) if exact-alarm permission is denied.
- **Continuous Audible Deadline Alarms** (Native Kotlin `AlarmScheduler`, `AlarmReceiver`, `AlarmForegroundService`, `AlarmActionReceiver`):
  - Scheduled via `AlarmManager.setAlarmClock` (strongest Doze-resistant user-facing alarm mechanism on Android; falls back safely to `setAndAllowWhileIdle` if exact-alarm permission is denied).
  - Plays bundled WAV tones (`pulse_chime`, `crystal_bell`, `urgent_beacon`, `soft_horizon` in `android/app/src/main/res/raw/`) on `AudioAttributes.USAGE_ALARM` with explicit `AudioFocusRequest` in a `mediaPlayback` foreground service, with optional waveform vibration and 5-minute battery-safety cap.
  - Ongoing full-screen notification (`taskmate_alarm_channel_v1`) with quick **Snooze**, **Dismiss**, and **Mark Done** actions, plus an audible high-importance fallback channel (`taskmate_alarm_fallback_v2`) if background foreground-service start is restricted by Android/OEM policy.

### 4. Dedicated Alarm Screen & Task Lifecycle Integration
- **`AlarmScreen`**: Displays task title, priority badge, final deadline, live countdown, reminder reason, snooze presets (`5m`, `10m`, `15m`, `30m`, plus custom duration), **Dismiss** (without completing the task), and **Mark Completed**.
- **Lifecycle Hooks** (`TasksNotifier`):
  - Creating/editing a task cancels obsolete schedules and reschedules valid future reminders.
  - Completing or deleting a task cancels all pending notifications/alarms and stops any active alarm playback.
  - Reopening a task recalculates and schedules future reminders if the deadline is still in the future.

### 5. Reboot, Timezone & Startup Recovery
- Native `BootRecoveryReceiver` listens for `BOOT_COMPLETED`, `MY_PACKAGE_REPLACED`, `TIME_SET`, `TIMEZONE_CHANGED`, and `QUICKBOOT_POWERON`, re-arming persisted native alarms from `AlarmStore`.
- `ScheduledNotificationBootReceiver` restores scheduled `flutter_local_notifications` entries.
- On app launch and resume (`AppShell` + `TasksNotifier.reconcileReminders`), TaskMate refreshes local timezone, ingests delivered native alarm events and notification-shade actions, removes obsolete IDs, and reconciles active schedules without creating duplicates.

### 6. Extended Notification History & Settings
- **Notifications Screen**: Separates **Scheduled** plans (Upcoming / Due Soon / Overdue / Completed) from **Delivered** history (`DeliveredNotificationStorage`), which truthfully distinguishes delivery outcomes (`Audible Alarm`, `Audio Only`, `Notification Only`, `Blocked / Suppressed`, `User Action`) and stage traces, and provides an **Alarm pipeline diagnostics** inspector.
- **Profile & Settings Screen**: Displays live Notification, Exact Alarm, and Full-Screen Alarm Display (`USE_FULL_SCREEN_INTENT`) permission statuses with explanations, buttons to grant permissions or open Android Notification / Exact Alarm / Full-Screen Intent / Battery Optimization / App Info settings, **iQOO / Vivo Background & OEM Power** guidance, **Test Alarm Sound & Screen** button, tone & vibration settings, default snooze duration, and editable priority reminder intervals.

---

## Android Permissions & OS Limitations

Declared in `android/app/src/main/AndroidManifest.xml`:
- `POST_NOTIFICATIONS`: Required on Android 13+ to show reminder notifications and alarm controls.
- `SCHEDULE_EXACT_ALARM`: Required on Android 12+/14+ for exact alarm timing through Doze mode.
- `RECEIVE_BOOT_COMPLETED`: Restores scheduled notifications and alarms after device reboot or app update.
- `WAKE_LOCK`: Briefly held by `AlarmReceiver` only to hand off cleanly to `AlarmForegroundService`.
- `VIBRATE`: Enables tactile alarm vibration when turned on in settings.
- `USE_FULL_SCREEN_INTENT`: Allows presenting `AlarmScreen` over the lock screen for active alarms (subject to Android 14+ user/system allowance).
- `FOREGROUND_SERVICE` & `FOREGROUND_SERVICE_MEDIA_PLAYBACK`: Required on Android 14+ to sustain continuous alarm sound playback in `AlarmForegroundService`.

**Operating System Limitations**: Android Doze mode, revoked notification or exact-alarm permissions, full-screen-intent restrictions on Android 14+, and aggressive OEM battery savers (e.g., Xiaomi, Samsung, Huawei, Oppo/Vivo) can delay or suppress background alarms if the user restricts background execution. Use **Profile & Settings → Battery Optimization** to set TaskMate to *Unrestricted* on strict devices.

---

## Tech Stack & Dependencies

- **Flutter** `3.50.1` / **Dart** `3.14.0`
- `material_ui: ^1.1.0`
- `flutter_riverpod: ^3.5.0`
- `shared_preferences: ^2.5.6`
- `intl: ^0.20.3`
- `flutter_local_notifications: ^23.0.4`
- `timezone: ^0.11.2`
- `flutter_timezone: ^5.1.1`

---

## Verification, Debug APK & Installation

### Automated Checks
```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

### Installing the Debug APK on an Android Device
The compiled debug APK is generated at:
`build/app/outputs/flutter-apk/app-debug.apk`

Install over USB debugging (`adb`):
```bash
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```
Or copy `app-debug.apk` onto your Android phone and open it to install (allow installing unknown apps if prompted).

### Physical Device Verification Checklist
1. Open **Profile & Settings** and verify **Notification Permission**, **Exact Alarm Permission**, and **Full-Screen Alarm Display** are enabled.
2. On **iQOO / Vivo (Funtouch OS)** or similar OEM devices, tap **Battery** → set **Background power usage** to **Unrestricted / Don't optimize**, and tap **App Info** → enable **Autostart / Background app launch** and lock-screen/floating notifications.
3. Tap **Test Alarm Sound & Screen** to confirm continuous alarm playback, vibration, and `Snooze` / `Dismiss`.
4. Create an **Urgent** or **High** priority task due in ~12 minutes, swipe TaskMate away from Recent Apps, and verify reminders fire with audible alarm/fallback and appear accurately under **Notifications → Delivered** and **Notifications → Diagnostics** (or via `adb logcat -s TaskMateAlarm TaskMateDelivery TaskMateAlarmService TaskMateScheduler`).
5. Reboot the phone and confirm future alarms still fire and appear under **Notifications → Delivered**.
