package com.binto.taskmate.taskmate.alarm

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.binto.taskmate.taskmate.MainActivity
import com.binto.taskmate.taskmate.R

/**
 * Notification-channel constants and builders for active alarms and fallback notifications.
 */
object AlarmNotifications {

    /** Plain reminder notifications (importance default). */
    const val CHANNEL_REMINDER = "taskmate_reminders_v1"

    /** Time-critical alerts (importance high, sound + vibration). */
    const val CHANNEL_ALERT = "taskmate_alerts_v1"

    /**
     * Ongoing foreground service alarm channel (v2).
     * Vibration is enabled on the channel so Android/OEM SystemUI treats it as alerting
     * and shows heads-up pop-up banners, while [AlarmForegroundService] plays WAV audio on USAGE_ALARM.
     */
    const val CHANNEL = "taskmate_alarm_channel_v2"

    /**
     * Audible fallback channel used when background startForeground() is blocked by OS/OEM.
     * Configured with IMPORTANCE_HIGH, alarm sound, and vibration so fallback alerts are NOT silent.
     */
    const val CHANNEL_FALLBACK = "taskmate_alarm_fallback_v2"

    /** Foreground-service notification id (must never collide with alarm ids). */
    const val FOREGROUND_NOTIFICATION_ID = 90001

    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        if (nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "TaskMate Alarms", NotificationManager.IMPORTANCE_HIGH).apply {
                    description = "Ongoing notification for active foreground deadline alarms"
                    lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                    setSound(null, null)
                    enableVibration(true)
                    vibrationPattern = longArrayOf(0, 300, 200, 300)
                    enableLights(true)
                    setBypassDnd(true)
                },
            )
        }

        if (nm.getNotificationChannel(CHANNEL_FALLBACK) == null) {
            val alarmUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            nm.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_FALLBACK,
                    "TaskMate Alarm Alerts (Fallback)",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    description = "Audible alarm alerts when background alarm service is restricted"
                    lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                    enableVibration(true)
                    vibrationPattern = longArrayOf(0, 500, 300, 500, 300, 500)
                    setBypassDnd(true)
                    setSound(
                        alarmUri,
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build(),
                    )
                },
            )
        }

        if (nm.getNotificationChannel(CHANNEL_REMINDER) == null) {
            nm.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_REMINDER,
                    "TaskMate Reminders",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ).apply {
                    description = "Scheduled task deadline reminders"
                    enableVibration(true)
                    setSound(
                        android.provider.Settings.System.DEFAULT_NOTIFICATION_URI,
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build(),
                    )
                },
            )
        }

        if (nm.getNotificationChannel(CHANNEL_ALERT) == null) {
            nm.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ALERT,
                    "TaskMate Alerts",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    description = "Time-critical task reminders with sound and vibration"
                    enableVibration(true)
                    setSound(
                        android.provider.Settings.System.DEFAULT_NOTIFICATION_URI,
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build(),
                    )
                },
            )
        }
    }

    fun areNotificationsEnabled(context: Context): Boolean {
        val nmCompat = NotificationManagerCompat.from(context)
        if (!nmCompat.areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (!nm.areNotificationsEnabled()) return false
        }
        return true
    }

    fun isChannelEnabled(context: Context, channelId: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = nm.getNotificationChannel(channelId) ?: return true
        return channel.importance != NotificationManager.IMPORTANCE_NONE
    }

    /** Builds the ongoing alarm notification posted by [AlarmForegroundService]. */
    fun buildActiveAlarmNotification(context: Context, spec: NativeAlarmSpec): android.app.Notification {
        return buildAlarmNotificationInternal(
            context = context,
            spec = spec,
            channelId = CHANNEL,
            ongoing = true,
            autoCancel = false,
        )
    }

    /**
     * Builds an audible, vibrating fallback notification when [AlarmForegroundService]
     * cannot start in the background (e.g. Android 14/15/16 or OEM FGS restriction).
     */
    fun buildFallbackAlarmNotification(context: Context, spec: NativeAlarmSpec): android.app.Notification {
        return buildAlarmNotificationInternal(
            context = context,
            spec = spec,
            channelId = CHANNEL_FALLBACK,
            ongoing = false,
            autoCancel = true,
        )
    }

    private fun buildAlarmNotificationInternal(
        context: Context,
        spec: NativeAlarmSpec,
        channelId: String,
        ongoing: Boolean,
        autoCancel: Boolean,
    ): android.app.Notification {
        ensureChannels(context)

        val contentTarget = if (ongoing) AlarmActivity::class.java else MainActivity::class.java
        val openIntent = Intent(context, contentTarget).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("openAlarmTaskId", spec.taskId)
            putExtra("openAlarmSpecJson", spec.toJson().toString())
        }
        val openPendingIntent = PendingIntent.getActivity(
            context,
            spec.alarmId + 10000,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val fullScreenIntent = Intent(context, AlarmActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("openAlarmTaskId", spec.taskId)
            putExtra("openAlarmSpecJson", spec.toJson().toString())
        }
        val fullScreenPendingIntent = PendingIntent.getActivity(
            context,
            spec.alarmId + 15000,
            fullScreenIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val snoozeIntent = Intent(context, AlarmActionReceiver::class.java).apply {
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
            putExtra(AlarmReceiver.EXTRA_PLAY_SOUND, spec.playSound)
        }
        val snoozePi = PendingIntent.getBroadcast(
            context,
            spec.alarmId + 20000,
            snoozeIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val dismissIntent = Intent(context, AlarmActionReceiver::class.java).apply {
            action = AlarmActionReceiver.ACTION_DISMISS
            putExtra(AlarmReceiver.EXTRA_ALARM_ID, spec.alarmId)
            putExtra(AlarmReceiver.EXTRA_TASK_ID, spec.taskId)
        }
        val dismissPi = PendingIntent.getBroadcast(
            context,
            spec.alarmId + 30000,
            dismissIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val completeIntent = Intent(context, AlarmActionReceiver::class.java).apply {
            action = AlarmActionReceiver.ACTION_COMPLETE
            putExtra(AlarmReceiver.EXTRA_ALARM_ID, spec.alarmId)
            putExtra(AlarmReceiver.EXTRA_TASK_ID, spec.taskId)
        }
        val completePi = PendingIntent.getBroadcast(
            context,
            spec.alarmId + 40000,
            completeIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("${spec.priority.uppercase()} ALARM: ${spec.taskTitle}")
            .setContentText(spec.reason)
            .setStyle(
                NotificationCompat.BigTextStyle().bigText(
                    "${spec.priority.uppercase()} priority deadline alarm\n${spec.reason}",
                ),
            )
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(ongoing)
            .setAutoCancel(autoCancel)
            .setContentIntent(openPendingIntent)
            .addAction(0, "Snooze", snoozePi)
            .addAction(0, "Dismiss", dismissPi)
            .addAction(0, "Mark Done", completePi)

        if (spec.fullScreen) {
            builder.setFullScreenIntent(fullScreenPendingIntent, true)
        }

        if (channelId == CHANNEL_FALLBACK) {
            val toneUri = resolveSoundUri(context, spec.soundKey)
            if (spec.playSound && toneUri != null) {
                builder.setSound(toneUri, android.media.AudioManager.STREAM_ALARM)
            }
            if (spec.vibrate) {
                builder.setVibrate(longArrayOf(0, 500, 300, 500, 300, 500))
            }
        }

        return builder.build()
    }

    fun cancelActive(context: Context, alarmId: Int) {
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(alarmId)
            nm.cancel(FOREGROUND_NOTIFICATION_ID)
        } catch (_: Exception) {
        }
    }

    fun formatDueIso(iso: String): String {
        if (iso.isBlank()) return "Soon"
        return try {
            val instant = java.time.Instant.parse(iso)
            val local = instant.atZone(java.time.ZoneId.systemDefault()).toLocalDateTime()
            java.time.format.DateTimeFormatter
                .ofPattern("d MMM yyyy, h:mm a")
                .format(local)
        } catch (_: Exception) {
            try {
                val local = java.time.LocalDateTime.parse(iso)
                java.time.format.DateTimeFormatter
                    .ofPattern("d MMM yyyy, h:mm a")
                    .format(local)
            } catch (_: Exception) {
                iso
            }
        }
    }

    fun resolveSoundUri(context: Context, soundKey: String): Uri? {
        val resId = context.resources.getIdentifier(soundKey, "raw", context.packageName)
        if (resId != 0) {
            return Uri.parse("android.resource://${context.packageName}/$resId")
        }
        return RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
    }
}
