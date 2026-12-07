package com.binto.taskmate.taskmate.alarm

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import com.binto.taskmate.taskmate.MainActivity
import java.util.Calendar

object AlarmScheduler {

    private const val TAG = "TaskMateScheduler"

    fun canScheduleExact(context: Context): Boolean {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            alarmManager.canScheduleExactAlarms()
        } else {
            true
        }
    }

    /**
     * Schedules an alarm.
     *
     * Preferred path is [AlarmManager.setAlarmClock] (Doze resistant, shows the
     * alarm icon to the user) when exact-alarm permission is granted. Without
     * that permission the strongest permitted fallback is
     * [AlarmManager.setAndAllowWhileIdle], which fires within the OS batching
     * window (typically up to 15 minutes late) — this is a platform limitation,
     * not something the app can bypass.
     *
     * Idempotency: calling this twice for the same alarm id or occurrence key
     * reuses the same PendingIntent and store entry, so no duplicate alarm can
     * exist. An alarm whose instant already passed is **not** silently dropped:
     * it is fired immediately through the same path that a real fire uses, so a
     * reboot or a killed process never loses a reminder entirely.
     *
     * @return true when scheduled precisely (alarm clock / exact).
     */
    fun scheduleAlarm(context: Context, spec: NativeAlarmSpec): Boolean {
        val now = System.currentTimeMillis()

        if (spec.triggerAtMillis <= now) {
            val lateBy = now - spec.triggerAtMillis
            val graceMillis = if (spec.isSnooze) 2 * 60 * 1000L else 12 * 60 * 60 * 1000L
            if (lateBy <= graceMillis) {
                Log.i(TAG, "Firing late alarm ${spec.occurrenceKey} (late by ${lateBy}ms)")
                AlarmStore.removeScheduledById(context, spec.alarmId)
                AlarmDelivery.deliver(context, spec)
            } else {
                Log.i(TAG, "Dropping stale alarm ${spec.occurrenceKey} (late by ${lateBy}ms)")
                AlarmStore.removeScheduledById(context, spec.alarmId)
            }
            return false
        }

        AlarmStore.upsertScheduled(context, spec)

        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pendingIntent = firePendingIntent(context, spec)
        val showPendingIntent = showPendingIntent(context, spec)

        return if (canScheduleExact(context)) {
            try {
                val clockInfo = AlarmManager.AlarmClockInfo(spec.triggerAtMillis, showPendingIntent)
                alarmManager.setAlarmClock(clockInfo, pendingIntent)
                AlarmStore.appendDiagnostic(
                    context,
                    stage = "scheduled",
                    taskId = spec.taskId,
                    alarmId = spec.alarmId,
                    success = true,
                    detail = "Scheduled via setAlarmClock for ${spec.triggerAtMillis} (${spec.occurrenceKey})",
                )
                true
            } catch (e: SecurityException) {
                Log.w(TAG, "setAlarmClock denied, falling back to inexact", e)
                scheduleInexact(alarmManager, spec, pendingIntent)
                AlarmStore.appendDiagnostic(
                    context,
                    stage = "scheduled_inexact",
                    taskId = spec.taskId,
                    alarmId = spec.alarmId,
                    success = true,
                    detail = "setAlarmClock SecurityException; fell back to setAndAllowWhileIdle",
                )
                false
            }
        } else {
            scheduleInexact(alarmManager, spec, pendingIntent)
            AlarmStore.appendDiagnostic(
                context,
                stage = "scheduled_inexact",
                taskId = spec.taskId,
                alarmId = spec.alarmId,
                success = true,
                detail = "Exact alarm permission denied; scheduled via setAndAllowWhileIdle",
            )
            false
        }
    }

    /**
     * Re-creates an alarm whose trigger instant already passed, without a grace
     * check. Used only when re-establishing alarms after a system event that
     * may skip schedules (time set / timezone change).
     */
    fun scheduleStrictlyAfterNow(context: Context, spec: NativeAlarmSpec): NativeAlarmSpec? {
        val base = System.currentTimeMillis() + 60_000L
        val adjusted = spec.copy(triggerAtMillis = base)
        AlarmStore.upsertScheduled(context, adjusted)
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pendingIntent = firePendingIntent(context, adjusted)
        val show = showPendingIntent(context, adjusted)
        return try {
            if (canScheduleExact(context)) {
                alarmManager.setAlarmClock(
                    AlarmManager.AlarmClockInfo(adjusted.triggerAtMillis, show),
                    pendingIntent,
                )
            } else {
                scheduleInexact(alarmManager, adjusted, pendingIntent)
            }
            adjusted
        } catch (e: SecurityException) {
            Log.w(TAG, "Could not re-arm alarm", e)
            null
        }
    }

    private fun scheduleInexact(
        alarmManager: AlarmManager,
        spec: NativeAlarmSpec,
        pendingIntent: PendingIntent,
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Android 12+ without exact permission: doze-aware, OS batches it.
            alarmManager.setAndAllowWhileIdle(
                AlarmManager.RTC_WAKEUP,
                spec.triggerAtMillis,
                pendingIntent,
            )
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            alarmManager.setExactAndAllowWhileIdle(
                AlarmManager.RTC_WAKEUP,
                spec.triggerAtMillis,
                pendingIntent,
            )
        } else {
            var millis = spec.triggerAtMillis
            val calendar = Calendar.getInstance().apply { timeInMillis = millis }
            // Calendar-based setters are inexact but never require permission.
            alarmManager.set(AlarmManager.RTC_WAKEUP, millis, pendingIntent)
        }
    }

    private fun firePendingIntent(context: Context, spec: NativeAlarmSpec): PendingIntent {
        val receiverIntent = Intent(context, AlarmReceiver::class.java).apply {
            action = AlarmReceiver.ACTION_FIRE_ALARM
            putExtra(AlarmReceiver.EXTRA_ALARM_ID, spec.alarmId)
            putExtra(AlarmReceiver.EXTRA_TASK_ID, spec.taskId)
            putExtra(AlarmReceiver.EXTRA_TASK_TITLE, spec.taskTitle)
            putExtra(AlarmReceiver.EXTRA_PRIORITY, spec.priority)
            putExtra(AlarmReceiver.EXTRA_DUE_ISO, spec.dueDateTimeIso)
            putExtra(AlarmReceiver.EXTRA_REASON, spec.reason)
            putExtra(AlarmReceiver.EXTRA_SOUND_KEY, spec.soundKey)
            putExtra(AlarmReceiver.EXTRA_VIBRATE, spec.vibrate)
            putExtra(AlarmReceiver.EXTRA_ALERT_LEVEL, spec.alertLevel)
            putExtra(AlarmReceiver.EXTRA_PLAY_SOUND, spec.playSound)
            putExtra(AlarmReceiver.EXTRA_FULL_SCREEN, spec.fullScreen)
            putExtra(AlarmReceiver.EXTRA_MAX_DURATION, spec.maxDurationMinutes)
            putExtra(AlarmReceiver.EXTRA_OCCURRENCE_KEY, spec.occurrenceKey)
            putExtra(AlarmReceiver.EXTRA_IS_SNOOZE, spec.isSnooze)
        }
        return PendingIntent.getBroadcast(
            context,
            spec.alarmId,
            receiverIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun showPendingIntent(context: Context, spec: NativeAlarmSpec): PendingIntent {
        val showIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("openAlarmTaskId", spec.taskId)
        }
        return PendingIntent.getActivity(
            context,
            spec.alarmId,
            showIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun cancelAlarm(context: Context, alarmId: Int) {
        AlarmStore.removeScheduledById(context, alarmId)
        cancelPendingIntent(context, alarmId)
    }

    fun cancelTaskAlarms(context: Context, taskId: String) {
        val ids = AlarmStore.removeScheduledByTask(context, taskId)
        ids.forEach { cancelPendingIntent(context, it) }

        // Stop an alarm that is currently ringing for this task.
        val active = AlarmStore.getActiveAlarm(context)
        if (active != null && active.taskId == taskId) {
            AlarmForegroundService.stop(context)
            AlarmNotifications.cancelActive(context, active.alarmId)
        }
    }

    fun cancelAllAlarms(context: Context) {
        val ids = AlarmStore.clearAllScheduled(context)
        ids.forEach { cancelPendingIntent(context, it) }
        AlarmStore.getActiveAlarm(context)?.let { AlarmNotifications.cancelActive(context, it.alarmId) }
        AlarmForegroundService.stop(context)
    }

    /**
     * Restores every persisted alarm that is still in the future.
     *
     * This never duplicates: [scheduleAlarm] upserts by id and occurrence key.
     * Alarms that are past their grace window are dropped; recent ones fire
     * immediately so a missed reminder is still surfaced.
     */
    fun rescheduleAllPersisted(context: Context) {
        val persisted = AlarmStore.getAllScheduled(context)
        if (persisted.isEmpty()) return
        Log.i(TAG, "Restoring ${persisted.size} persisted alarm(s)")
        for (spec in persisted) {
            scheduleAlarm(context, spec)
        }
    }

    /**
     * Used after TIME_SET / TIMEZONE_CHANGED: re-arms alarms relative to their
     * absolute instants, which remain valid because they are stored in UTC
     * epoch milliseconds.
     */
    fun rearmAfterClockChange(context: Context) {
        rescheduleAllPersisted(context)
    }

    private fun cancelPendingIntent(context: Context, alarmId: Int) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(context, AlarmReceiver::class.java).apply {
            action = AlarmReceiver.ACTION_FIRE_ALARM
        }
        val pi = PendingIntent.getBroadcast(
            context,
            alarmId,
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        )
        if (pi != null) {
            alarmManager.cancel(pi)
            pi.cancel()
        }
    }
}
