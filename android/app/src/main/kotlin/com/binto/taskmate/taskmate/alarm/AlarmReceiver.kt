package com.binto.taskmate.taskmate.alarm

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import android.util.Log

/**
 * Receives the AlarmManager broadcast, logs diagnostic receipt, and hands delivery
 * to [AlarmDelivery]. Keeps a 15-second wake lock during handoff; [AlarmForegroundService]
 * also acquires its own handoff lock so the CPU cannot sleep before audio starts.
 */
class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_FIRE_ALARM) return

        val alarmId = intent.getIntExtra(EXTRA_ALARM_ID, 1)
        val taskId = intent.getStringExtra(EXTRA_TASK_ID) ?: return
        val taskTitle = intent.getStringExtra(EXTRA_TASK_TITLE) ?: "Task Deadline Alarm"
        val priority = intent.getStringExtra(EXTRA_PRIORITY) ?: "high"
        val dueIso = intent.getStringExtra(EXTRA_DUE_ISO) ?: ""
        val reason = intent.getStringExtra(EXTRA_REASON) ?: "Approaching deadline"
        val soundKey = intent.getStringExtra(EXTRA_SOUND_KEY) ?: "pulse_chime"
        val vibrate = intent.getBooleanExtra(EXTRA_VIBRATE, true)
        val alertLevel = intent.getStringExtra(EXTRA_ALERT_LEVEL) ?: AlarmDelivery.ALERT_LEVEL_ALARM
        val playSound = intent.getBooleanExtra(EXTRA_PLAY_SOUND, true)
        val fullScreen = intent.getBooleanExtra(EXTRA_FULL_SCREEN, true)
        val maxDuration = intent.getIntExtra(EXTRA_MAX_DURATION, 5)
        val occurrenceKey = intent.getStringExtra(EXTRA_OCCURRENCE_KEY) ?: ""
        val isSnooze = intent.getBooleanExtra(EXTRA_IS_SNOOZE, false)

        val pendingResult = goAsync()

        val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        val wakeLock = pm.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "TaskMate:AlarmHandoff",
        )
        wakeLock.acquire(15_000L)

        try {
            AlarmStore.removeScheduledById(context, alarmId)

            val settings = AlarmStore.getAlarmSettings(context)
            val effectivePlaySound = playSound && (settings?.optBoolean("playSound", true) ?: true)
            val effectiveVibrate = vibrate && (settings?.optBoolean("vibrate", true) ?: true)
            val effectiveTone = settings?.optString("soundKey", soundKey) ?: soundKey

            val spec = NativeAlarmSpec(
                alarmId = alarmId,
                taskId = taskId,
                taskTitle = taskTitle,
                priority = priority,
                dueDateTimeIso = dueIso,
                triggerAtMillis = System.currentTimeMillis(),
                reason = reason,
                soundKey = effectiveTone,
                vibrate = effectiveVibrate,
                occurrenceKey = occurrenceKey,
                alertLevel = alertLevel,
                playSound = effectivePlaySound,
                fullScreen = fullScreen,
                maxDurationMinutes = maxDuration,
                isSnooze = isSnooze,
            )

            Log.i("TaskMateAlarm", "Broadcast received ${spec.occurrenceKey} level=${spec.alertLevel}")
            AlarmStore.appendDiagnostic(
                context,
                stage = "broadcast_received",
                taskId = taskId,
                alarmId = alarmId,
                success = true,
                detail = "AlarmReceiver fired (level=${spec.alertLevel}, playSound=$effectivePlaySound, tone=$effectiveTone)",
            )
            AlarmDelivery.deliver(context, spec)
        } catch (e: Exception) {
            Log.e("TaskMateAlarm", "Failed to deliver alarm", e)
            AlarmStore.appendDiagnostic(
                context,
                stage = "broadcast_delivery_error",
                taskId = taskId,
                alarmId = alarmId,
                success = false,
                detail = "${e.javaClass.simpleName}: ${e.message}",
            )
        } finally {
            if (wakeLock.isHeld) {
                wakeLock.release()
            }
            pendingResult.finish()
        }
    }

    companion object {
        const val ACTION_FIRE_ALARM = "com.binto.taskmate.taskmate.ACTION_FIRE_ALARM"
        const val EXTRA_ALARM_ID = "alarmId"
        const val EXTRA_TASK_ID = "taskId"
        const val EXTRA_TASK_TITLE = "taskTitle"
        const val EXTRA_PRIORITY = "priority"
        const val EXTRA_DUE_ISO = "dueDateTimeIso"
        const val EXTRA_REASON = "reason"
        const val EXTRA_SOUND_KEY = "soundKey"
        const val EXTRA_VIBRATE = "vibrate"
        const val EXTRA_ALERT_LEVEL = "alertLevel"
        const val EXTRA_PLAY_SOUND = "playSound"
        const val EXTRA_FULL_SCREEN = "fullScreen"
        const val EXTRA_MAX_DURATION = "maxDurationMinutes"
        const val EXTRA_OCCURRENCE_KEY = "occurrenceKey"
        const val EXTRA_IS_SNOOZE = "isSnooze"
    }
}
