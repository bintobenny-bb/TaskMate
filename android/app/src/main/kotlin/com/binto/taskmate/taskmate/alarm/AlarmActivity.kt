package com.binto.taskmate.taskmate.alarm

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.binto.taskmate.taskmate.MainActivity
import org.json.JSONObject

/**
 * Instant native Android alarm UI launched by fullScreenIntent / active alarm tap.
 *
 * Renders in <50ms alongside [AlarmForegroundService] audio playback, completely
 * eliminating the 3-4 second black screen caused by cold-booting FlutterActivity
 * when TaskMate has been swiped away from Recent Apps.
 */
class AlarmActivity : Activity() {

    private var spec: NativeAlarmSpec? = null

    private val stopReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == ACTION_ALARM_STOPPED) {
                finishAndRemoveTaskCompat()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        configureLockScreenWindow()
        spec = resolveSpec(intent) ?: AlarmStore.getActiveAlarm(this)
        if (spec == null) {
            // Nothing active anymore; open main app gracefully.
            launchMainApp(openTaskId = intent?.getStringExtra("openAlarmTaskId"))
            finish()
            return
        }

        val filter = IntentFilter(ACTION_ALARM_STOPPED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(stopReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(stopReceiver, filter)
        }

        renderUi(spec!!)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val next = resolveSpec(intent) ?: AlarmStore.getActiveAlarm(this)
        if (next != null) {
            spec = next
            renderUi(next)
        }
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(stopReceiver)
        } catch (_: Exception) {
        }
        super.onDestroy()
    }

    private fun configureLockScreenWindow() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.statusBarColor = Color.parseColor("#10131A")
        window.navigationBarColor = Color.parseColor("#10131A")
    }

    private fun resolveSpec(intent: Intent?): NativeAlarmSpec? {
        val json = intent?.getStringExtra("openAlarmSpecJson") ?: return null
        return try {
            NativeAlarmSpec.fromJson(JSONObject(json))
        } catch (_: Exception) {
            null
        }
    }

    private fun renderUi(alarm: NativeAlarmSpec) {
        val dp = { value: Int -> (value * resources.displayMetrics.density).toInt() }
        val accentColor = priorityColor(alarm.priority)
        val snoozeMins = AlarmStore.getSnoozeMinutes(this).coerceIn(1, 120)

        val root = ScrollView(this).apply {
            setBackgroundColor(Color.parseColor("#10131A"))
            isFillViewport = true
        }

        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(24), dp(48), dp(24), dp(32))
        }

        // Priority pill
        val badge = TextView(this).apply {
            text = "${alarm.priority.uppercase()} ALARM"
            setTextColor(accentColor)
            textSize = 13f
            typeface = Typeface.DEFAULT_BOLD
            letterSpacing = 0.08f
            setPadding(dp(16), dp(8), dp(16), dp(8))
            background = roundedRect(
                fillColor = Color.argb(40, Color.red(accentColor), Color.green(accentColor), Color.blue(accentColor)),
                strokeColor = accentColor,
                radiusPx = dp(20).toFloat(),
            )
        }
        container.addView(badge, wrapParams(bottom = dp(24)))

        // App subtitle
        val label = TextView(this).apply {
            text = "TASKMATE DEADLINE REMINDER"
            setTextColor(Color.parseColor("#8B9BB4"))
            textSize = 12f
            letterSpacing = 0.1f
            typeface = Typeface.DEFAULT_BOLD
        }
        container.addView(label, wrapParams(bottom = dp(10)))

        // Task Title
        val titleView = TextView(this).apply {
            text = alarm.taskTitle
            setTextColor(Color.parseColor("#F1F5F9"))
            textSize = 28f
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
        }
        container.addView(titleView, matchWrapParams(bottom = dp(16)))

        // Details card
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), dp(18), dp(20), dp(18))
            background = roundedRect(
                fillColor = Color.parseColor("#1C2230"),
                strokeColor = Color.parseColor("#2C354A"),
                radiusPx = dp(18).toFloat(),
            )
        }

        val reasonText = TextView(this).apply {
            text = alarm.reason.ifBlank { "Approaching task deadline" }
            setTextColor(Color.parseColor("#F1F5F9"))
            textSize = 17f
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
        }
        card.addView(reasonText, matchWrapParams(bottom = dp(8)))

        val dueText = TextView(this).apply {
            text = "Due: ${AlarmNotifications.formatDueIso(alarm.dueDateTimeIso)}"
            setTextColor(Color.parseColor("#8B9BB4"))
            textSize = 14f
            gravity = Gravity.CENTER
        }
        card.addView(dueText, matchWrapParams())
        container.addView(card, matchWrapParams(bottom = dp(32)))

        // Snooze Primary Button
        val snoozeBtn = makeActionButton(
            text = "Snooze $snoozeMins min",
            bgColor = Color.parseColor("#6C63FF"),
            textColor = Color.WHITE,
            radiusPx = dp(16).toFloat(),
            padV = dp(16),
        ) {
            dispatchAlarmAction(AlarmActionReceiver.ACTION_SNOOZE, alarm, snoozeMins)
            finishAndRemoveTaskCompat()
        }
        container.addView(snoozeBtn, matchWrapParams(bottom = dp(12)))

        // Mark Done Button (real tasks only)
        if (alarm.taskId != "test_alarm_task") {
            val doneBtn = makeActionButton(
                text = "Mark Task Completed",
                bgColor = Color.parseColor("#1D3B2B"),
                textColor = Color.parseColor("#22C55E"),
                strokeColor = Color.parseColor("#22C55E"),
                radiusPx = dp(16).toFloat(),
                padV = dp(15),
            ) {
                dispatchAlarmAction(AlarmActionReceiver.ACTION_COMPLETE, alarm)
                finishAndRemoveTaskCompat()
            }
            container.addView(doneBtn, matchWrapParams(bottom = dp(12)))
        }

        // Dismiss Button
        val dismissBtn = makeActionButton(
            text = "Dismiss Alarm",
            bgColor = Color.parseColor("#242B3D"),
            textColor = Color.parseColor("#F1F5F9"),
            strokeColor = Color.parseColor("#2C354A"),
            radiusPx = dp(16).toFloat(),
            padV = dp(15),
        ) {
            dispatchAlarmAction(AlarmActionReceiver.ACTION_DISMISS, alarm)
            finishAndRemoveTaskCompat()
        }
        container.addView(dismissBtn, matchWrapParams(bottom = dp(16)))

        // Open in TaskMate secondary link
        val openAppBtn = makeActionButton(
            text = "Open in TaskMate",
            bgColor = Color.TRANSPARENT,
            textColor = Color.parseColor("#8B9BB4"),
            radiusPx = dp(12).toFloat(),
            padV = dp(10),
        ) {
            launchMainApp(openTaskId = alarm.taskId)
            finish()
        }
        container.addView(openAppBtn, matchWrapParams())

        root.addView(
            container,
            ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ),
        )
        setContentView(root)
    }

    private fun dispatchAlarmAction(
        actionName: String,
        alarm: NativeAlarmSpec,
        snoozeMinutes: Int? = null,
    ) {
        val intent = Intent(this, AlarmActionReceiver::class.java).apply {
            action = actionName
            putExtra(AlarmReceiver.EXTRA_ALARM_ID, alarm.alarmId)
            putExtra(AlarmReceiver.EXTRA_TASK_ID, alarm.taskId)
            putExtra(AlarmReceiver.EXTRA_TASK_TITLE, alarm.taskTitle)
            putExtra(AlarmReceiver.EXTRA_PRIORITY, alarm.priority)
            putExtra(AlarmReceiver.EXTRA_DUE_ISO, alarm.dueDateTimeIso)
            putExtra(AlarmReceiver.EXTRA_SOUND_KEY, alarm.soundKey)
            putExtra(AlarmReceiver.EXTRA_VIBRATE, alarm.vibrate)
            putExtra(AlarmReceiver.EXTRA_ALERT_LEVEL, alarm.alertLevel)
            putExtra(AlarmReceiver.EXTRA_OCCURRENCE_KEY, alarm.occurrenceKey)
            putExtra(AlarmReceiver.EXTRA_PLAY_SOUND, alarm.playSound)
            if (snoozeMinutes != null) {
                putExtra(AlarmActionReceiver.EXTRA_SNOOZE_MINUTES, snoozeMinutes)
            }
        }
        sendBroadcast(intent)
    }

    private fun launchMainApp(openTaskId: String?) {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            if (!openTaskId.isNullOrBlank()) {
                putExtra("openAlarmTaskId", openTaskId)
            }
            spec?.let {
                putExtra("openAlarmSpecJson", it.toJson().toString())
            }
        }
        startActivity(launchIntent)
    }

    private fun finishAndRemoveTaskCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            finishAndRemoveTask()
        } else {
            finish()
        }
    }

    private fun makeActionButton(
        text: String,
        bgColor: Int,
        textColor: Int,
        strokeColor: Int? = null,
        radiusPx: Float,
        padV: Int,
        onClick: () -> Unit,
    ): Button {
        return Button(this).apply {
            this.text = text
            setTextColor(textColor)
            textSize = 16f
            typeface = Typeface.DEFAULT_BOLD
            isAllCaps = false
            setPadding(24, padV, 24, padV)
            background = roundedRect(bgColor, strokeColor, radiusPx)
            setOnClickListener { onClick() }
        }
    }

    private fun roundedRect(
        fillColor: Int,
        strokeColor: Int? = null,
        radiusPx: Float,
    ): GradientDrawable {
        return GradientDrawable().apply {
            setColor(fillColor)
            cornerRadius = radiusPx
            if (strokeColor != null) {
                setStroke((resources.displayMetrics.density * 1.2f).toInt(), strokeColor)
            }
        }
    }

    private fun priorityColor(priority: String): Int {
        return when (priority.lowercase()) {
            "urgent" -> Color.parseColor("#EF4444")
            "high" -> Color.parseColor("#F59E0B")
            "medium" -> Color.parseColor("#3B82F6")
            else -> Color.parseColor("#22C55E")
        }
    }

    private fun wrapParams(bottom: Int = 0): LinearLayout.LayoutParams {
        return LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            LinearLayout.LayoutParams.WRAP_CONTENT,
        ).apply { bottomMargin = bottom }
    }

    private fun matchWrapParams(bottom: Int = 0): LinearLayout.LayoutParams {
        return LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT,
        ).apply { bottomMargin = bottom }
    }

    companion object {
        const val ACTION_ALARM_STOPPED = "com.binto.taskmate.taskmate.ACTION_ALARM_UI_CLOSE"
    }
}
