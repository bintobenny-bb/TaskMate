package com.binto.taskmate.taskmate.alarm

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * Handles the Snooze / Dismiss / Mark-Completed actions from the alarm
 * notification and from the in-app alarm screen.
 *
 * The actions are always recorded as *pending actions* so the Flutter layer can
 * reconcile them even if the app was terminated when the user tapped. Completing
 * a task also cancels every remaining alarm for it, which is what stops the
 * alarm when the user marks it done elsewhere.
 */
class AlarmActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val taskId = intent.getStringExtra(AlarmReceiver.EXTRA_TASK_ID) ?: ""
        val alarmId = intent.getIntExtra(AlarmReceiver.EXTRA_ALARM_ID, -1)
        val occurrenceKey = intent.getStringExtra(AlarmReceiver.EXTRA_OCCURRENCE_KEY) ?: ""

        when (intent.action) {
            ACTION_SNOOZE -> {
                if (taskId.isEmpty()) return
                val minutes = intent.getIntExtra(EXTRA_SNOOZE_MINUTES, 0)
                    .takeIf { it > 0 }
                    ?: AlarmStore.getSnoozeMinutes(context)

                AlarmForegroundService.stop(context)
                if (alarmId >= 0) AlarmNotifications.cancelActive(context, alarmId)

                // Re-arm from the persisted spec so the snoozed alarm keeps the
                // original tone/title/level, only the instant moves.
                val original = AlarmStore.getAllScheduled(context)
                    .firstOrNull { occurrenceKey.isNotEmpty() && it.occurrenceKey == occurrenceKey }
                    ?: AlarmStore.getActiveAlarm(context)

                val snoozeSpec = buildSnoozeSpec(context, intent, original, minutes)
                AlarmScheduler.scheduleAlarm(context, snoozeSpec)

                AlarmStore.appendPendingAction(context, "snooze", taskId, snoozeMinutes = minutes)
                AlarmStore.appendDiagnostic(
                    context,
                    stage = "alarm_snoozed",
                    taskId = taskId,
                    alarmId = alarmId,
                    success = true,
                    detail = "Snoozed for $minutes minute(s) -> ${snoozeSpec.alarmId}",
                )
                AlarmChannelBridge.emitAction("snooze", taskId, minutes)
            }

            ACTION_DISMISS -> {
                AlarmForegroundService.stop(context)
                if (alarmId >= 0) AlarmNotifications.cancelActive(context, alarmId)
                AlarmStore.appendPendingAction(context, "dismiss", taskId)
                AlarmStore.appendDiagnostic(
                    context,
                    stage = "alarm_dismissed",
                    taskId = taskId,
                    alarmId = alarmId,
                    success = true,
                    detail = "Alarm dismissed from notification action",
                )
                AlarmChannelBridge.emitAction("dismiss", taskId, null)
            }

            ACTION_COMPLETE -> {
                if (taskId.isEmpty()) return
                AlarmForegroundService.stop(context)
                if (alarmId >= 0) AlarmNotifications.cancelActive(context, alarmId)
                AlarmScheduler.cancelTaskAlarms(context, taskId)
                AlarmStore.appendPendingAction(context, "complete", taskId)
                AlarmStore.appendDiagnostic(
                    context,
                    stage = "alarm_completed",
                    taskId = taskId,
                    alarmId = alarmId,
                    success = true,
                    detail = "Task marked completed from notification action",
                )
                AlarmChannelBridge.emitAction("complete", taskId, null)
            }
        }
    }

    private fun buildSnoozeSpec(
        context: Context,
        intent: Intent,
        original: NativeAlarmSpec?,
        minutes: Int,
    ): NativeAlarmSpec {
        val triggerAt = System.currentTimeMillis() + minutes * 60_000L
        val taskId = intent.getStringExtra(AlarmReceiver.EXTRA_TASK_ID) ?: ""
        val title = original?.taskTitle
            ?: intent.getStringExtra(AlarmReceiver.EXTRA_TASK_TITLE)
            ?: "Task Reminder"
        val priority = original?.priority
            ?: intent.getStringExtra(AlarmReceiver.EXTRA_PRIORITY)
            ?: "high"
        val dueIso = original?.dueDateTimeIso
            ?: intent.getStringExtra(AlarmReceiver.EXTRA_DUE_ISO)
            ?: ""
        val soundKey = original?.soundKey
            ?: intent.getStringExtra(AlarmReceiver.EXTRA_SOUND_KEY)
            ?: "pulse_chime"
        val vibrate = original?.vibrate
            ?: intent.getBooleanExtra(AlarmReceiver.EXTRA_VIBRATE, true)
        val level = original?.alertLevel
            ?: intent.getStringExtra(AlarmReceiver.EXTRA_ALERT_LEVEL)
            ?: AlarmDelivery.ALERT_LEVEL_ALARM
        val playSound = original?.playSound
            ?: intent.getBooleanExtra(AlarmReceiver.EXTRA_PLAY_SOUND, true)

        // Deterministic per (task, minute) so double-tapping snooze cannot create
        // two alarms at the same instant.
        val snoozeKey = "snooze:$taskId:${triggerAt / 60000}"
        val alarmId = stableId(snoozeKey)

        val settings = AlarmStore.getAlarmSettings(context)

        return NativeAlarmSpec(
            alarmId = alarmId,
            taskId = taskId,
            taskTitle = title,
            priority = priority,
            dueDateTimeIso = dueIso,
            triggerAtMillis = triggerAt,
            reason = "Snoozed for $minutes minute(s)",
            soundKey = settings?.optString("soundKey", soundKey) ?: soundKey,
            vibrate = settings?.optBoolean("vibrate", vibrate) ?: vibrate,
            occurrenceKey = snoozeKey,
            alertLevel = level,
            playSound = settings?.optBoolean("playSound", playSound) ?: playSound,
            fullScreen = original?.fullScreen ?: true,
            maxDurationMinutes = original?.maxDurationMinutes ?: 5,
            isSnooze = true,
        )
    }

    companion object {
        const val ACTION_SNOOZE = "com.binto.taskmate.taskmate.ALARM_ACTION_SNOOZE"
        const val ACTION_DISMISS = "com.binto.taskmate.taskmate.ALARM_ACTION_DISMISS"
        const val ACTION_COMPLETE = "com.binto.taskmate.taskmate.ALARM_ACTION_COMPLETE"
        const val EXTRA_SNOOZE_MINUTES = "snoozeMinutes"

        private fun stableId(key: String): Int {
            var hash = -2128831035
            for (c in key) {
                hash = hash xor c.code
                hash *= 16777619
            }
            return if (hash == 0) 1 else hash and 0x7FFFFFFF
        }
    }
}
