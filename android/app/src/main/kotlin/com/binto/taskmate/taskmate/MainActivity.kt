package com.binto.taskmate.taskmate

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import com.binto.taskmate.taskmate.alarm.AlarmChannelBridge
import com.binto.taskmate.taskmate.alarm.AlarmForegroundService
import com.binto.taskmate.taskmate.alarm.AlarmNotifications
import com.binto.taskmate.taskmate.alarm.AlarmReceiver
import com.binto.taskmate.taskmate.alarm.AlarmScheduler
import com.binto.taskmate.taskmate.alarm.AlarmStore
import com.binto.taskmate.taskmate.alarm.NativeAlarmSpec
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

class MainActivity : FlutterActivity() {

    private val methodChannelName = "com.binto.taskmate/alarms"
    private val eventChannelName = "com.binto.taskmate/alarm_events"

    @Volatile
    private var pendingLaunchTaskId: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (intent?.hasExtra("openAlarmTaskId") == true || AlarmStore.getActiveAlarm(applicationContext) != null) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                setShowWhenLocked(true)
                setTurnScreenOn(true)
            }
        }
        handleAlarmIntent(intent, emitLive = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleAlarmIntent(intent, emitLive = true)
    }

    private fun handleAlarmIntent(intent: Intent?, emitLive: Boolean) {
        if (intent == null) return
        val taskId = intent.getStringExtra("openAlarmTaskId") ?: return
        if (taskId.isEmpty()) return

        pendingLaunchTaskId = taskId
        val specJson = intent.getStringExtra("openAlarmSpecJson")
        if (specJson != null && AlarmStore.getActiveAlarm(applicationContext) == null) {
            try {
                val spec = NativeAlarmSpec.fromJson(JSONObject(specJson))
                if (emitLive) {
                    AlarmChannelBridge.emitActiveAlarm(spec.toMap())
                }
            } catch (_: Exception) {
            }
        } else if (emitLive) {
            val active = AlarmStore.getActiveAlarm(applicationContext)
            if (active != null) {
                AlarmChannelBridge.emitActiveAlarm(active.toMap())
            } else {
                AlarmChannelBridge.emitAction("open_task", taskId, null)
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AlarmNotifications.ensureChannels(applicationContext)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName)
            .setStreamHandler(
                object : EventChannel.StreamHandler {
                    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                        AlarmChannelBridge.setEventSink(events)
                    }

                    override fun onCancel(arguments: Any?) {
                        AlarmChannelBridge.setEventSink(null)
                    }
                },
            )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "scheduleAlarm" -> {
                        val map = call.arguments as? Map<*, *>
                        if (map == null) {
                            result.error("INVALID_ARGS", "Expected alarm map", null)
                            return@setMethodCallHandler
                        }
                        val spec = NativeAlarmSpec.fromMap(map)
                        val exact = AlarmScheduler.scheduleAlarm(applicationContext, spec)
                        result.success(exact)
                    }

                    "cancelAlarm" -> {
                        val alarmId = (call.arguments as Number).toInt()
                        AlarmScheduler.cancelAlarm(applicationContext, alarmId)
                        result.success(true)
                    }

                    "cancelTaskAlarms" -> {
                        val taskId = call.arguments as String
                        AlarmScheduler.cancelTaskAlarms(applicationContext, taskId)
                        result.success(true)
                    }

                    "cancelAllAlarms" -> {
                        AlarmScheduler.cancelAllAlarms(applicationContext)
                        result.success(true)
                    }

                    "triggerTestAlarm" -> {
                        val map = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                        val taskId = (map["taskId"] as? String) ?: "test_alarm_task"
                        val taskTitle = (map["taskTitle"] as? String) ?: "Test Alarm – TaskMate"
                        val priority = (map["priority"] as? String) ?: "urgent"
                        val dueIso = (map["dueDateTimeIso"] as? String) ?: ""
                        val reason = (map["reason"] as? String) ?: "Settings Alarm Verification"
                        val soundKey = (map["soundKey"] as? String) ?: "pulse_chime"
                        val vibrate = (map["vibrate"] as? Boolean) ?: true

                        AlarmStore.appendDiagnostic(
                            applicationContext,
                            stage = "test_alarm_triggered",
                            taskId = taskId,
                            alarmId = 99999,
                            success = true,
                            detail = "Manual test alarm triggered (sound=$soundKey, vibrate=$vibrate)",
                        )

                        val serviceIntent = Intent(applicationContext, AlarmForegroundService::class.java).apply {
                            action = AlarmForegroundService.ACTION_START_ALARM
                            putExtra(AlarmReceiver.EXTRA_ALARM_ID, 99999)
                            putExtra(AlarmReceiver.EXTRA_TASK_ID, taskId)
                            putExtra(AlarmReceiver.EXTRA_TASK_TITLE, taskTitle)
                            putExtra(AlarmReceiver.EXTRA_PRIORITY, priority)
                            putExtra(AlarmReceiver.EXTRA_DUE_ISO, dueIso)
                            putExtra(AlarmReceiver.EXTRA_REASON, reason)
                            putExtra(AlarmReceiver.EXTRA_SOUND_KEY, soundKey)
                            putExtra(AlarmReceiver.EXTRA_VIBRATE, vibrate)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            applicationContext.startForegroundService(serviceIntent)
                        } else {
                            applicationContext.startService(serviceIntent)
                        }
                        result.success(true)
                    }

                    "stopActiveAlarm" -> {
                        AlarmForegroundService.stop(applicationContext)
                        result.success(true)
                    }

                    "getActiveAlarm" -> {
                        val active = AlarmStore.getActiveAlarm(applicationContext)
                        result.success(active?.toMap())
                    }

                    "consumeLaunchAlarmTaskId" -> {
                        val id = pendingLaunchTaskId
                        pendingLaunchTaskId = null
                        result.success(id)
                    }

                    "consumePendingActions" -> {
                        result.success(AlarmStore.consumePendingActions(applicationContext))
                    }

                    "consumeDeliveredEvents" -> {
                        result.success(AlarmStore.consumeDeliveredEvents(applicationContext))
                    }

                    "getDiagnosticLogs" -> {
                        result.success(AlarmStore.getDiagnostics(applicationContext))
                    }

                    "clearDiagnosticLogs" -> {
                        AlarmStore.clearDiagnostics(applicationContext)
                        result.success(true)
                    }

                    "setSnoozeMinutes" -> {
                        val minutes = (call.arguments as Number).toInt()
                        AlarmStore.setSnoozeMinutes(applicationContext, minutes)
                        result.success(true)
                    }

                    "setAlarmSettings" -> {
                        @Suppress("UNCHECKED_CAST")
                        val map = call.arguments as? Map<String, Any?> ?: emptyMap()
                        val json = JSONObject()
                        map.forEach { (key, value) ->
                            if (value != null) json.put(key, value)
                        }
                        AlarmStore.setAlarmSettings(applicationContext, json.toString())
                        result.success(true)
                    }

                    "consumeRecoveryFlag" -> {
                        result.success(AlarmChannelBridge.consumeRecoveryNeeded(applicationContext))
                    }

                    "getScheduledAlarmKeys" -> {
                        val keys = AlarmStore.getAllScheduled(applicationContext).mapNotNull {
                            if (it.occurrenceKey.isNotEmpty()) it.occurrenceKey else null
                        }
                        result.success(keys)
                    }

                    "canScheduleExactAlarms" -> {
                        result.success(AlarmScheduler.canScheduleExact(applicationContext))
                    }

                    "canUseFullScreenIntent" -> {
                        val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                            nm.canUseFullScreenIntent()
                        } else {
                            true
                        }
                        result.success(allowed)
                    }

                    "openExactAlarmSettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            val intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                                data = Uri.parse("package:$packageName")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                        }
                        result.success(true)
                    }

                    "openFullScreenIntentSettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            val intent = Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {
                                data = Uri.parse("package:$packageName")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                        } else {
                            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = Uri.parse("package:$packageName")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                        }
                        result.success(true)
                    }

                    "openAppNotificationSettings" -> {
                        val intent = Intent().apply {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                action = Settings.ACTION_APP_NOTIFICATION_SETTINGS
                                putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                            } else {
                                action = Settings.ACTION_APPLICATION_DETAILS_SETTINGS
                                data = Uri.parse("package:$packageName")
                            }
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    }

                    "openBatteryOptimizationSettings" -> {
                        val intent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    }

                    "openAppDetailsSettings" -> {
                        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                            data = Uri.parse("package:$packageName")
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }
}
