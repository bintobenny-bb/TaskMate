package com.binto.taskmate.taskmate.alarm

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/**
 * A single native alarm as persisted by TaskMate.
 */
data class NativeAlarmSpec(
    val alarmId: Int,
    val taskId: String,
    val taskTitle: String,
    val priority: String,
    val dueDateTimeIso: String,
    val triggerAtMillis: Long,
    val reason: String,
    val soundKey: String,
    val vibrate: Boolean,
    val occurrenceKey: String = "",
    val alertLevel: String = "alarm",
    val playSound: Boolean = true,
    val fullScreen: Boolean = true,
    val maxDurationMinutes: Int = 5,
    val isSnooze: Boolean = false,
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("alarmId", alarmId)
        put("taskId", taskId)
        put("taskTitle", taskTitle)
        put("priority", priority)
        put("dueDateTimeIso", dueDateTimeIso)
        put("triggerAtMillis", triggerAtMillis)
        put("reason", reason)
        put("soundKey", soundKey)
        put("vibrate", vibrate)
        put("occurrenceKey", occurrenceKey)
        put("alertLevel", alertLevel)
        put("playSound", playSound)
        put("fullScreen", fullScreen)
        put("maxDurationMinutes", maxDurationMinutes)
        put("isSnooze", isSnooze)
    }

    fun toMap(): Map<String, Any> = mapOf(
        "alarmId" to alarmId,
        "taskId" to taskId,
        "taskTitle" to taskTitle,
        "priority" to priority,
        "dueDateTimeIso" to dueDateTimeIso,
        "triggerAtMillis" to triggerAtMillis,
        "reason" to reason,
        "soundKey" to soundKey,
        "vibrate" to vibrate,
        "occurrenceKey" to occurrenceKey,
        "alertLevel" to alertLevel,
        "playSound" to playSound,
        "fullScreen" to fullScreen,
        "maxDurationMinutes" to maxDurationMinutes,
        "isSnooze" to isSnooze,
    )

    companion object {
        fun fromJson(obj: JSONObject): NativeAlarmSpec = NativeAlarmSpec(
            alarmId = obj.getInt("alarmId"),
            taskId = obj.getString("taskId"),
            taskTitle = obj.optString("taskTitle", "Task Reminder"),
            priority = obj.optString("priority", "high"),
            dueDateTimeIso = obj.optString("dueDateTimeIso", ""),
            triggerAtMillis = obj.getLong("triggerAtMillis"),
            reason = obj.optString("reason", "Deadline reminder"),
            soundKey = obj.optString("soundKey", "pulse_chime"),
            vibrate = obj.optBoolean("vibrate", true),
            occurrenceKey = obj.optString("occurrenceKey", ""),
            alertLevel = obj.optString("alertLevel", "alarm"),
            playSound = obj.optBoolean("playSound", true),
            fullScreen = obj.optBoolean("fullScreen", true),
            maxDurationMinutes = obj.optInt("maxDurationMinutes", 5),
            isSnooze = obj.optBoolean("isSnooze", false),
        )

        fun fromMap(map: Map<*, *>): NativeAlarmSpec = NativeAlarmSpec(
            alarmId = (map["alarmId"] as Number).toInt(),
            taskId = map["taskId"] as String,
            taskTitle = (map["taskTitle"] as? String) ?: "Task Reminder",
            priority = (map["priority"] as? String) ?: "high",
            dueDateTimeIso = (map["dueDateTimeIso"] as? String) ?: "",
            triggerAtMillis = (map["triggerAtMillis"] as Number).toLong(),
            reason = (map["reason"] as? String) ?: "Deadline reminder",
            soundKey = (map["soundKey"] as? String) ?: "pulse_chime",
            vibrate = (map["vibrate"] as? Boolean) ?: true,
            occurrenceKey = (map["occurrenceKey"] as? String) ?: "",
            alertLevel = (map["alertLevel"] as? String) ?: "alarm",
            playSound = (map["playSound"] as? Boolean) ?: true,
            fullScreen = (map["fullScreen"] as? Boolean) ?: true,
            maxDurationMinutes = (map["maxDurationMinutes"] as? Number)?.toInt() ?: 5,
            isSnooze = (map["isSnooze"] as? Boolean) ?: false,
        )
    }
}

/**
 * Native alarm persistence + pipeline diagnostic trail.
 */
object AlarmStore {
    private const val PREFS_NAME = "taskmate_native_alarms_prefs"
    private const val KEY_SCHEDULED = "scheduled_alarms_v1"
    private const val KEY_ACTIVE = "active_alarm_spec_v1"
    private const val KEY_PENDING_ACTIONS = "pending_actions_v1"
    private const val KEY_DELIVERED_EVENTS = "delivered_events_v1"
    private const val KEY_SNOOZE_MINUTES = "default_snooze_minutes"
    private const val KEY_ALARM_SETTINGS = "alarm_settings_v1"
    private const val KEY_DIAGNOSTICS = "alarm_diagnostics_v1"
    private const val MAX_DIAGNOSTICS = 120

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    // ---------------------------------------------------------------------
    // Scheduled alarms
    // ---------------------------------------------------------------------

    @Synchronized
    fun getAllScheduled(context: Context): List<NativeAlarmSpec> {
        val raw = prefs(context).getString(KEY_SCHEDULED, "[]") ?: "[]"
        return try {
            val arr = JSONArray(raw)
            buildList {
                for (i in 0 until arr.length()) {
                    add(NativeAlarmSpec.fromJson(arr.getJSONObject(i)))
                }
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    @Synchronized
    fun contains(context: Context, alarmId: Int, occurrenceKey: String): Boolean {
        return getAllScheduled(context).any {
            it.alarmId == alarmId ||
                (occurrenceKey.isNotEmpty() && it.occurrenceKey == occurrenceKey)
        }
    }

    @Synchronized
    fun upsertScheduled(context: Context, spec: NativeAlarmSpec) {
        val list = getAllScheduled(context)
            .filterNot { it.alarmId == spec.alarmId }
            .filterNot { spec.occurrenceKey.isNotEmpty() && it.occurrenceKey == spec.occurrenceKey }
            .toMutableList()
        list.add(spec)
        saveScheduled(context, list)
    }

    @Synchronized
    fun removeScheduledById(context: Context, alarmId: Int) {
        val list = getAllScheduled(context).filterNot { it.alarmId == alarmId }
        saveScheduled(context, list)
    }

    @Synchronized
    fun removeScheduledByTask(context: Context, taskId: String): List<Int> {
        val current = getAllScheduled(context)
        val removedIds = current.filter { it.taskId == taskId }.map { it.alarmId }
        val remaining = current.filterNot { it.taskId == taskId }
        saveScheduled(context, remaining)
        return removedIds
    }

    @Synchronized
    fun clearAllScheduled(context: Context): List<Int> {
        val ids = getAllScheduled(context).map { it.alarmId }
        saveScheduled(context, emptyList())
        return ids
    }

    private fun saveScheduled(context: Context, list: List<NativeAlarmSpec>) {
        val arr = JSONArray()
        list.forEach { arr.put(it.toJson()) }
        prefs(context).edit().putString(KEY_SCHEDULED, arr.toString()).apply()
    }

    // ---------------------------------------------------------------------
    // Currently ringing alarm
    // ---------------------------------------------------------------------

    @Synchronized
    fun setActiveAlarm(context: Context, spec: NativeAlarmSpec?) {
        val edit = prefs(context).edit()
        if (spec == null) {
            edit.remove(KEY_ACTIVE)
        } else {
            edit.putString(KEY_ACTIVE, spec.toJson().toString())
        }
        edit.apply()
    }

    @Synchronized
    fun getActiveAlarm(context: Context): NativeAlarmSpec? {
        val raw = prefs(context).getString(KEY_ACTIVE, null) ?: return null
        return try {
            NativeAlarmSpec.fromJson(JSONObject(raw))
        } catch (_: Exception) {
            null
        }
    }

    // ---------------------------------------------------------------------
    // Snooze / alarm settings mirrored from Flutter
    // ---------------------------------------------------------------------

    @Synchronized
    fun getSnoozeMinutes(context: Context): Int =
        prefs(context).getInt(KEY_SNOOZE_MINUTES, 10).coerceIn(1, 120)

    @Synchronized
    fun setSnoozeMinutes(context: Context, minutes: Int) {
        prefs(context).edit().putInt(KEY_SNOOZE_MINUTES, minutes.coerceIn(1, 120)).apply()
    }

    @Synchronized
    fun setAlarmSettings(context: Context, json: String) {
        prefs(context).edit().putString(KEY_ALARM_SETTINGS, json).apply()
    }

    @Synchronized
    fun getAlarmSettings(context: Context): JSONObject? {
        val raw = prefs(context).getString(KEY_ALARM_SETTINGS, null) ?: return null
        return try {
            JSONObject(raw)
        } catch (_: Exception) {
            null
        }
    }

    // ---------------------------------------------------------------------
    // Actions taken while the app was not running
    // ---------------------------------------------------------------------

    @Synchronized
    fun appendPendingAction(
        context: Context,
        action: String,
        taskId: String,
        snoozeMinutes: Int? = null,
    ) {
        val raw = prefs(context).getString(KEY_PENDING_ACTIONS, "[]") ?: "[]"
        val arr = try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }
        val obj = JSONObject().apply {
            put("action", action)
            put("taskId", taskId)
            put("timestampMillis", System.currentTimeMillis())
            if (snoozeMinutes != null) put("snoozeMinutes", snoozeMinutes)
        }
        arr.put(obj)
        prefs(context).edit().putString(KEY_PENDING_ACTIONS, arr.toString()).apply()
    }

    @Synchronized
    fun consumePendingActions(context: Context): List<Map<String, Any>> {
        val raw = prefs(context).getString(KEY_PENDING_ACTIONS, "[]") ?: "[]"
        prefs(context).edit().putString(KEY_PENDING_ACTIONS, "[]").apply()
        return try {
            val arr = JSONArray(raw)
            buildList {
                for (i in 0 until arr.length()) {
                    val o = arr.getJSONObject(i)
                    val map = mutableMapOf<String, Any>(
                        "action" to o.getString("action"),
                        "taskId" to o.getString("taskId"),
                        "timestampMillis" to o.getLong("timestampMillis"),
                    )
                    if (o.has("snoozeMinutes")) {
                        map["snoozeMinutes"] = o.getInt("snoozeMinutes")
                    }
                    add(map)
                }
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    // ---------------------------------------------------------------------
    // Truthful delivered events (with verified outcome & pipeline stages)
    // ---------------------------------------------------------------------

    /**
     * Records a delivery attempt AFTER actual OS execution, distinguishing:
     * - [deliveryOutcome]: "audio_and_notification", "notification_only", "blocked", or "acted"
     * - [stages]: verified pipeline steps completed
     * - [diagnosticNote]: detail on any failure/degradation
     */
    @Synchronized
    fun appendDeliveredEvent(
        context: Context,
        spec: NativeAlarmSpec,
        eventType: String,
        deliveryOutcome: String = "notification_only",
        stages: List<String> = emptyList(),
        diagnosticNote: String = "",
    ) {
        val raw = prefs(context).getString(KEY_DELIVERED_EVENTS, "[]") ?: "[]"
        val arr = try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }
        val key = if (spec.occurrenceKey.isNotEmpty()) spec.occurrenceKey else "${spec.alarmId}"
        val dedupeEventKey = "$key:$eventType"
        for (i in 0 until arr.length()) {
            val existing = arr.optJSONObject(i) ?: continue
            val existingKey = existing.optString("dedupeEventKey", "")
            if (existingKey.isNotEmpty() && existingKey == dedupeEventKey) {
                return
            }
        }
        val stagesArr = JSONArray().apply { stages.forEach { put(it) } }
        val obj = JSONObject().apply {
            put("alarmId", spec.alarmId)
            put("occurrenceKey", key)
            put("dedupeEventKey", dedupeEventKey)
            put("taskId", spec.taskId)
            put("taskTitle", spec.taskTitle)
            put("priority", spec.priority)
            put("dueDateTimeIso", spec.dueDateTimeIso)
            put("reason", spec.reason)
            put("alertLevel", spec.alertLevel)
            put("eventType", eventType)
            put("deliveryOutcome", deliveryOutcome)
            put("stages", stagesArr)
            put("diagnosticNote", diagnosticNote)
            put("deliveredAtMillis", System.currentTimeMillis())
        }
        arr.put(obj)
        prefs(context).edit().putString(KEY_DELIVERED_EVENTS, arr.toString()).apply()
    }

    @Synchronized
    fun consumeDeliveredEvents(context: Context): List<Map<String, Any>> {
        val raw = prefs(context).getString(KEY_DELIVERED_EVENTS, "[]") ?: "[]"
        prefs(context).edit().putString(KEY_DELIVERED_EVENTS, "[]").apply()
        return try {
            val arr = JSONArray(raw)
            buildList {
                for (i in 0 until arr.length()) {
                    val o = arr.getJSONObject(i)
                    val stagesJson = o.optJSONArray("stages")
                    val stageList = buildList {
                        if (stagesJson != null) {
                            for (j in 0 until stagesJson.length()) {
                                add(stagesJson.optString(j))
                            }
                        }
                    }
                    add(
                        mapOf(
                            "alarmId" to o.getInt("alarmId"),
                            "occurrenceKey" to o.optString("occurrenceKey", ""),
                            "taskId" to o.getString("taskId"),
                            "taskTitle" to o.optString("taskTitle", "Task Reminder"),
                            "priority" to o.optString("priority", "high"),
                            "dueDateTimeIso" to o.optString("dueDateTimeIso", ""),
                            "reason" to o.optString("reason", "Alarm fired"),
                            "alertLevel" to o.optString("alertLevel", "alarm"),
                            "eventType" to o.optString("eventType", "alarm"),
                            "deliveryOutcome" to o.optString("deliveryOutcome", "notification_only"),
                            "stages" to stageList,
                            "diagnosticNote" to o.optString("diagnosticNote", ""),
                            "deliveredAtMillis" to o.getLong("deliveredAtMillis"),
                        ),
                    )
                }
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    // ---------------------------------------------------------------------
    // Stage-by-stage persistent diagnostics log
    // ---------------------------------------------------------------------

    @Synchronized
    fun appendDiagnostic(
        context: Context,
        stage: String,
        taskId: String,
        alarmId: Int,
        success: Boolean,
        detail: String,
    ) {
        val raw = prefs(context).getString(KEY_DIAGNOSTICS, "[]") ?: "[]"
        val arr = try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }
        val entry = JSONObject().apply {
            put("timestampMillis", System.currentTimeMillis())
            put("stage", stage)
            put("taskId", taskId)
            put("alarmId", alarmId)
            put("success", success)
            put("detail", detail)
        }
        arr.put(entry)
        val trimmed = JSONArray()
        val start = maxOf(0, arr.length() - MAX_DIAGNOSTICS)
        for (i in start until arr.length()) {
            trimmed.put(arr.get(i))
        }
        prefs(context).edit().putString(KEY_DIAGNOSTICS, trimmed.toString()).apply()
    }

    @Synchronized
    fun getDiagnostics(context: Context): List<Map<String, Any>> {
        val raw = prefs(context).getString(KEY_DIAGNOSTICS, "[]") ?: "[]"
        return try {
            val arr = JSONArray(raw)
            buildList {
                for (i in arr.length() - 1 downTo 0) {
                    val o = arr.getJSONObject(i)
                    add(
                        mapOf(
                            "timestampMillis" to o.getLong("timestampMillis"),
                            "stage" to o.optString("stage", ""),
                            "taskId" to o.optString("taskId", ""),
                            "alarmId" to o.optInt("alarmId", -1),
                            "success" to o.optBoolean("success", true),
                            "detail" to o.optString("detail", ""),
                        ),
                    )
                }
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    @Synchronized
    fun clearDiagnostics(context: Context) {
        prefs(context).edit().remove(KEY_DIAGNOSTICS).apply()
    }
}
