package com.binto.taskmate.taskmate.alarm

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * Re-establishes alarms after events that invalidate the OS alarm table.
 *
 * Android drops every `AlarmManager` alarm on reboot, and apps are force-stopped
 * during a package update — but TaskMate persists its alarm specs, so the
 * schedule can be rebuilt from storage. Alarm instants are stored as UTC epoch
 * milliseconds, so a timezone change keeps them absolutely correct while a
 * manual clock change is re-evaluated against the new "now".
 *
 * Delivery reliability after reboot also depends on the device not being in a
 * restrictive battery mode; see the README for OEM-specific caveats.
 */
class BootRecoveryReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Log.i("TaskMateBoot", "Recovery event: ${intent.action}")
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            "android.intent.action.QUICKBOOT_POWERON",
            "com.htc.intent.action.QUICKBOOT_POWERON" -> {
                AlarmNotifications.ensureChannels(context)
                AlarmStore.appendDiagnostic(
                    context,
                    stage = "boot_recovery",
                    taskId = "",
                    alarmId = -1,
                    success = true,
                    detail = "Recovery triggered by ${intent.action}",
                )
                AlarmScheduler.rescheduleAllPersisted(context)
                AlarmChannelBridge.markRecoveryNeeded(context)
            }
            else -> Unit
        }
    }
}
