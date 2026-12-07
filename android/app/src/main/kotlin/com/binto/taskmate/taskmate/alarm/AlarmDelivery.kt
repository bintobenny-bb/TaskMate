package com.binto.taskmate.taskmate.alarm

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.binto.taskmate.taskmate.MainActivity
import com.binto.taskmate.taskmate.R

/**
 * Turns a fired [NativeAlarmSpec] into an active foreground alarm or notification,
 * falling back to an audible, vibrating fallback notification if background FGS is blocked.
 */
object AlarmDelivery {

    const val ALERT_LEVEL_ALARM = "alarm"
    const val ALERT_LEVEL_ALERT = "alert"
    const val ALERT_LEVEL_NOTIFICATION = "notification"
    private const val TAG = "TaskMateDelivery"

    fun deliver(context: Context, spec: NativeAlarmSpec) {
        val level = spec.alertLevel.lowercase()
        if (level == ALERT_LEVEL_ALARM) {
            deliverAlarm(context, spec)
        } else {
            deliverNotification(context, spec, level)
        }
    }

    private fun deliverAlarm(context: Context, spec: NativeAlarmSpec) {
        val serviceIntent = Intent(context, AlarmForegroundService::class.java).apply {
            action = AlarmForegroundService.ACTION_START_ALARM
            putExtra(AlarmReceiver.EXTRA_ALARM_ID, spec.alarmId)
            putExtra(AlarmReceiver.EXTRA_TASK_ID, spec.taskId)
            putExtra(AlarmReceiver.EXTRA_TASK_TITLE, spec.taskTitle)
            putExtra(AlarmReceiver.EXTRA_PRIORITY, spec.priority)
            putExtra(AlarmReceiver.EXTRA_DUE_ISO, spec.dueDateTimeIso)
            putExtra(AlarmReceiver.EXTRA_REASON, spec.reason)
            putExtra(AlarmReceiver.EXTRA_SOUND_KEY, spec.soundKey)
            putExtra(AlarmReceiver.EXTRA_VIBRATE, spec.vibrate)
            putExtra(AlarmReceiver.EXTRA_PLAY_SOUND, spec.playSound)
            putExtra(AlarmReceiver.EXTRA_FULL_SCREEN, spec.fullScreen)
            putExtra(AlarmReceiver.EXTRA_MAX_DURATION, spec.maxDurationMinutes)
            putExtra(AlarmReceiver.EXTRA_OCCURRENCE_KEY, spec.occurrenceKey)
            putExtra(AlarmReceiver.EXTRA_IS_SNOOZE, spec.isSnooze)
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(serviceIntent)
            } else {
                context.startService(serviceIntent)
            }
            AlarmStore.appendDiagnostic(
                context,
                stage = "service_start_requested",
                taskId = spec.taskId,
                alarmId = spec.alarmId,
                success = true,
                detail = "startForegroundService dispatched",
            )
        } catch (e: Exception) {
            // Android 12-16 ForegroundServiceStartNotAllowedException or OEM background block
            Log.e(TAG, "startForegroundService blocked from background", e)
            AlarmStore.appendDiagnostic(
                context,
                stage = "alarm_service_blocked",
                taskId = spec.taskId,
                alarmId = spec.alarmId,
                success = false,
                detail = "startForegroundService threw ${e.javaClass.simpleName}: ${e.message}",
            )
            AlarmDeliveryFallback.notifyAlarmOnly(
                context = context,
                spec = spec,
                priorStages = listOf("broadcast_received", "alarm_service_blocked"),
                priorNotes = listOf("startForegroundService blocked: ${e.javaClass.simpleName}"),
            )
        }
    }

    private fun deliverNotification(context: Context, spec: NativeAlarmSpec, level: String) {
        ensureNotificationChannel(context, level)

        val channelId = if (level == ALERT_LEVEL_ALERT) {
            AlarmNotifications.CHANNEL_ALERT
        } else {
            AlarmNotifications.CHANNEL_REMINDER
        }
        val notificationsEnabled = AlarmNotifications.areNotificationsEnabled(context)
        val channelEnabled = AlarmNotifications.isChannelEnabled(context, channelId)

        val openIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("openAlarmTaskId", spec.taskId)
        }
        val openPendingIntent = PendingIntent.getActivity(
            context,
            spec.alarmId,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val snoozePi = PendingIntent.getBroadcast(
            context,
            spec.alarmId + 20000,
            Intent(context, AlarmActionReceiver::class.java).apply {
                action = AlarmActionReceiver.ACTION_SNOOZE
                putExtra(AlarmReceiver.EXTRA_ALARM_ID, spec.alarmId)
                putExtra(AlarmReceiver.EXTRA_TASK_ID, spec.taskId)
                putExtra(AlarmReceiver.EXTRA_TASK_TITLE, spec.taskTitle)
                putExtra(AlarmReceiver.EXTRA_PRIORITY, spec.priority)
                putExtra(AlarmReceiver.EXTRA_DUE_ISO, spec.dueDateTimeIso)
                putExtra(AlarmReceiver.EXTRA_SOUND_KEY, spec.soundKey)
                putExtra(AlarmReceiver.EXTRA_VIBRATE, spec.vibrate)
                putExtra(AlarmReceiver.EXTRA_ALERT_LEVEL, spec.alertLevel)
                putExtra(AlarmReceiver.EXTRA_OCCURRENCE_KEY, spec.occurrenceKey)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val completePi = PendingIntent.getBroadcast(
            context,
            spec.alarmId + 40000,
            Intent(context, AlarmActionReceiver::class.java).apply {
                action = AlarmActionReceiver.ACTION_COMPLETE
                putExtra(AlarmReceiver.EXTRA_ALARM_ID, spec.alarmId)
                putExtra(AlarmReceiver.EXTRA_TASK_ID, spec.taskId)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(spec.taskTitle)
            .setContentText("${spec.priority.uppercase()} • ${spec.reason}")
            .setStyle(
                NotificationCompat.BigTextStyle().bigText(
                    "${spec.priority.uppercase()} priority task\n${spec.reason}\n" +
                        "Deadline: ${formatDue(spec.dueDateTimeIso)}",
                ),
            )
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setPriority(
                if (level == ALERT_LEVEL_ALERT) NotificationCompat.PRIORITY_HIGH
                else NotificationCompat.PRIORITY_DEFAULT,
            )
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setContentIntent(openPendingIntent)
            .addAction(0, "Snooze", snoozePi)
            .addAction(0, "Mark Done", completePi)

        var posted = false
        var errorNote = ""
        if (notificationsEnabled && channelEnabled) {
            try {
                NotificationManagerCompat.from(context).notify(spec.alarmId, builder.build())
                posted = true
                AlarmStore.appendDiagnostic(
                    context,
                    stage = "notification_displayed",
                    taskId = spec.taskId,
                    alarmId = spec.alarmId,
                    success = true,
                    detail = "Reminder notification posted on $channelId",
                )
            } catch (e: SecurityException) {
                errorNote = "POST_NOTIFICATIONS denied: ${e.message}"
                AlarmStore.appendDiagnostic(
                    context,
                    stage = "notification_blocked",
                    taskId = spec.taskId,
                    alarmId = spec.alarmId,
                    success = false,
                    detail = errorNote,
                )
            }
        } else {
            errorNote = "Notifications disabled (enabled=$notificationsEnabled, channel=$channelEnabled)"
            AlarmStore.appendDiagnostic(
                context,
                stage = "notification_blocked",
                taskId = spec.taskId,
                alarmId = spec.alarmId,
                success = false,
                detail = errorNote,
            )
        }

        AlarmStore.appendDeliveredEvent(
            context = context,
            spec = spec,
            eventType = level,
            deliveryOutcome = if (posted) "notification_only" else "blocked",
            stages = listOf(
                "broadcast_received",
                if (posted) "notification_displayed" else "notification_blocked",
            ),
            diagnosticNote = errorNote,
        )
        AlarmChannelBridge.emitDelivered(spec.toMap(), level)
    }

    private fun ensureNotificationChannel(context: Context, level: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = if (level == ALERT_LEVEL_ALERT) {
            AlarmNotifications.CHANNEL_ALERT
        } else {
            AlarmNotifications.CHANNEL_REMINDER
        }
        if (nm.getNotificationChannel(channelId) != null) return

        val channel = NotificationChannel(
            channelId,
            if (level == ALERT_LEVEL_ALERT) "TaskMate Alerts" else "TaskMate Reminders",
            if (level == ALERT_LEVEL_ALERT) NotificationManager.IMPORTANCE_HIGH
            else NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = if (level == ALERT_LEVEL_ALERT) {
                "Time-critical task reminders with sound and vibration"
            } else {
                "Scheduled task deadline reminders"
            }
            enableVibration(true)
            setSound(
                android.provider.Settings.System.DEFAULT_NOTIFICATION_URI,
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
        }
        nm.createNotificationChannel(channel)
    }

    private fun formatDue(iso: String): String {
        if (iso.isEmpty()) return "—"
        return try {
            val instant = java.time.Instant.parse(iso)
            val local = instant.atZone(java.time.ZoneId.systemDefault())
            java.time.format.DateTimeFormatter
                .ofPattern("d MMM yyyy, h:mm a")
                .format(local)
        } catch (_: Exception) {
            iso
        }
    }
}
