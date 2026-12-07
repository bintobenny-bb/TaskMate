package com.binto.taskmate.taskmate.alarm

import android.content.Context
import io.flutter.plugin.common.EventChannel

/**
 * Bridges native alarm events to the Flutter UI.
 *
 * When no Flutter engine is attached (app terminated, or stopped by the OS),
 * events are lost from the live stream, so the native side also persists them
 * ([AlarmStore.appendPendingAction] / [appendDeliveredEvent]) and Flutter drains
 * those queues on startup. This keeps the UI correct after termination.
 */                                  
object AlarmChannelBridge {
    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    fun setEventSink(sink: EventChannel.EventSink?) {
        eventSink = sink
    }
    

    fun hasListener(): Boolean = eventSink != null

    fun emitActiveAlarm(alarmMap: Map<String, Any>) {
        safeEmit(
            mapOf(
                "type" to "alarm_started",
                "alarm" to alarmMap,
            ),
        )
    }

    fun emitAlarmStopped(taskId: String?) {
        val payload = mutableMapOf<String, Any?>("type" to "alarm_stopped")
        if (taskId != null) payload["taskId"] = taskId
        safeEmit(payload)
    }

    fun emitDelivered(alarmMap: Map<String, Any>, level: String) {
        safeEmit(
            mapOf(
                "type" to "alarm_delivered",
                "level" to level,
                "alarm" to alarmMap,
            ),
        )
    }

    fun emitAction(action: String, taskId: String, snoozeMinutes: Int?) {
        val payload = mutableMapOf<String, Any?>(
            "type" to "alarm_action",
            "action" to action,
            "taskId" to taskId,
        )
        if (snoozeMinutes != null) {
            payload["snoozeMinutes"] = snoozeMinutes
        }
        safeEmit(payload)
    }

    /**
     * Sets a flag consumed by the Android foreground-UI check on next launch so
     * the app knows to reconcile with native state after a reboot/update.
     */
    fun markRecoveryNeeded(context: Context) {
        context.getSharedPreferences("taskmate_native_alarms_prefs", Context.MODE_PRIVATE)
            .edit()
            .putBoolean("recovery_needed", true)
            .apply()
    }

    fun consumeRecoveryNeeded(context: Context): Boolean {
        val prefs = context.getSharedPreferences("taskmate_native_alarms_prefs", Context.MODE_PRIVATE)
        val needed = prefs.getBoolean("recovery_needed", false)
        if (needed) prefs.edit().putBoolean("recovery_needed", false).apply()
        return needed
    }

    private fun safeEmit(payload: Map<String, Any?>) {
        try {
            eventSink?.success(payload)
        } catch (_: Exception) {
            // Sink can be detached mid-call when the engine is being destroyed.
            eventSink = null
        }
    }
}
