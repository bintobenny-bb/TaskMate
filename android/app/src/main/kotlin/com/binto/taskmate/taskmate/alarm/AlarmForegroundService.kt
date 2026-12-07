package com.binto.taskmate.taskmate.alarm

import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log

/**
 * Foreground service that owns continuous looping WAV alarm playback & vibration.
 *
 * Truthfully logs every stage into [AlarmStore.appendDiagnostic] and only records
 * a delivered event AFTER verifying what actually ran (foreground service start,
 * notification visibility/permission, audio focus & MediaPlayer start).
 */
class AlarmForegroundService : Service() {

    private var mediaPlayer: MediaPlayer? = null
    private var vibrator: Vibrator? = null
    private var audioFocusRequest: AudioFocusRequest? = null
    private var serviceWakeLock: PowerManager.WakeLock? = null
    private val handler = Handler(Looper.getMainLooper())
    private var currentTaskId: String? = null
    private var currentAlarmId: Int = -1
    private var currentOccurrenceKey: String? = null

    private val safetyStopRunnable = Runnable { stopAlarmAndSelf() }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || intent.action == ACTION_STOP_ALARM) {
            stopAlarmAndSelf()
            return START_NOT_STICKY
        }

        val alarmId = intent.getIntExtra(AlarmReceiver.EXTRA_ALARM_ID, 999)
        val taskId = intent.getStringExtra(AlarmReceiver.EXTRA_TASK_ID) ?: run {
            stopSelf()
            return START_NOT_STICKY
        }
        val taskTitle = intent.getStringExtra(AlarmReceiver.EXTRA_TASK_TITLE) ?: "Task Deadline Alarm"
        val priority = intent.getStringExtra(AlarmReceiver.EXTRA_PRIORITY) ?: "high"
        val dueIso = intent.getStringExtra(AlarmReceiver.EXTRA_DUE_ISO) ?: ""
        val reason = intent.getStringExtra(AlarmReceiver.EXTRA_REASON) ?: "Deadline alarm"
        val soundKey = intent.getStringExtra(AlarmReceiver.EXTRA_SOUND_KEY) ?: "pulse_chime"
        val vibrate = intent.getBooleanExtra(AlarmReceiver.EXTRA_VIBRATE, true)
        val playSound = intent.getBooleanExtra(AlarmReceiver.EXTRA_PLAY_SOUND, true)
        val fullScreen = intent.getBooleanExtra(AlarmReceiver.EXTRA_FULL_SCREEN, true)
        val maxDuration = intent.getIntExtra(AlarmReceiver.EXTRA_MAX_DURATION, 5)
        val occurrenceKey = intent.getStringExtra(AlarmReceiver.EXTRA_OCCURRENCE_KEY) ?: ""
        val isSnooze = intent.getBooleanExtra(AlarmReceiver.EXTRA_IS_SNOOZE, false)

        val alreadyRinging =
            (currentAlarmId == alarmId) ||
                (occurrenceKey.isNotEmpty() && occurrenceKey == currentOccurrenceKey)
        if (alreadyRinging && mediaPlayer != null) {
            AlarmStore.appendDiagnostic(
                this,
                stage = "alarm_service_deduplicated",
                taskId = taskId,
                alarmId = alarmId,
                success = true,
                detail = "Duplicate start ignored while alarm already ringing",
            )
            return START_NOT_STICKY
        }

        acquireHandoffWakeLock()

        currentTaskId = taskId
        currentAlarmId = alarmId
        currentOccurrenceKey = occurrenceKey

        val spec = NativeAlarmSpec(
            alarmId = alarmId,
            taskId = taskId,
            taskTitle = taskTitle,
            priority = priority,
            dueDateTimeIso = dueIso,
            triggerAtMillis = System.currentTimeMillis(),
            reason = reason,
            soundKey = soundKey,
            vibrate = vibrate,
            occurrenceKey = occurrenceKey,
            alertLevel = AlarmDelivery.ALERT_LEVEL_ALARM,
            playSound = playSound,
            fullScreen = fullScreen,
            maxDurationMinutes = maxDuration,
            isSnooze = isSnooze,
        )

        val stages = mutableListOf<String>()
        val notes = mutableListOf<String>()

        AlarmNotifications.ensureChannels(this)
        val notificationsEnabled = AlarmNotifications.areNotificationsEnabled(this)
        val channelEnabled = AlarmNotifications.isChannelEnabled(this, AlarmNotifications.CHANNEL)
        val fsiAllowed = canUseFullScreenIntentCompat()

        if (!notificationsEnabled) {
            notes.add("POST_NOTIFICATIONS disabled by user or OS")
        }
        if (!channelEnabled) {
            notes.add("Alarm notification channel disabled")
        }
        if (!fsiAllowed) {
            notes.add("USE_FULL_SCREEN_INTENT not allowed on Android 14+")
        }

        val notification = AlarmNotifications.buildActiveAlarmNotification(this, spec)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    AlarmNotifications.FOREGROUND_NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
                )
            } else {
                startForeground(AlarmNotifications.FOREGROUND_NOTIFICATION_ID, notification)
            }
            stages.add("alarm_service_started")
            AlarmStore.appendDiagnostic(
                this,
                stage = "alarm_service_started",
                taskId = taskId,
                alarmId = alarmId,
                success = true,
                detail = "startForeground succeeded (notifEnabled=$notificationsEnabled, channelEnabled=$channelEnabled, fsi=$fsiAllowed)",
            )
        } catch (e: Exception) {
            Log.e(TAG, "startForeground failed", e)
            stages.add("alarm_service_blocked")
            notes.add("startForeground blocked: ${e.javaClass.simpleName}: ${e.message ?: "no detail"}")
            AlarmStore.appendDiagnostic(
                this,
                stage = "alarm_service_blocked",
                taskId = taskId,
                alarmId = alarmId,
                success = false,
                detail = "${e.javaClass.simpleName}: ${e.message}",
            )
            AlarmStore.setActiveAlarm(this, null)
            AlarmDeliveryFallback.notifyAlarmOnly(
                context = this,
                spec = spec,
                priorStages = stages,
                priorNotes = notes,
            )
            releaseHandoffWakeLock()
            stopSelf()
            return START_NOT_STICKY
        }

        if (notificationsEnabled && channelEnabled) {
            stages.add("notification_displayed")
            AlarmStore.appendDiagnostic(
                this,
                stage = "notification_displayed",
                taskId = taskId,
                alarmId = alarmId,
                success = true,
                detail = "Foreground alarm notification posted (fsi=$fsiAllowed)",
            )
        } else {
            stages.add("notification_blocked")
            AlarmStore.appendDiagnostic(
                this,
                stage = "notification_blocked",
                taskId = taskId,
                alarmId = alarmId,
                success = false,
                detail = "Notification suppressed (notifEnabled=$notificationsEnabled, channelEnabled=$channelEnabled)",
            )
        }

        AlarmStore.setActiveAlarm(this, spec)

        stopPlaybackResources()
        var audioStarted = false
        if (playSound) {
            val audioResult = startLoopingAlarmSound(soundKey)
            audioStarted = audioResult.first
            if (audioStarted) {
                stages.add("audio_playback_started")
                AlarmStore.appendDiagnostic(
                    this,
                    stage = "audio_playback_started",
                    taskId = taskId,
                    alarmId = alarmId,
                    success = true,
                    detail = audioResult.second,
                )
            } else {
                stages.add("audio_playback_failed")
                notes.add(audioResult.second)
                AlarmStore.appendDiagnostic(
                    this,
                    stage = "audio_playback_failed",
                    taskId = taskId,
                    alarmId = alarmId,
                    success = false,
                    detail = audioResult.second,
                )
            }
        } else {
            notes.add("Alarm sound disabled in user settings")
        }

        if (vibrate) {
            startVibration()
        }

        val outcome = when {
            audioStarted && notificationsEnabled && channelEnabled -> "audio_and_notification"
            audioStarted -> "audio_only"
            notificationsEnabled && channelEnabled -> "notification_only"
            else -> "blocked"
        }

        if (!isSnooze) {
            AlarmStore.appendDeliveredEvent(
                context = this,
                spec = spec,
                eventType = "alarm",
                deliveryOutcome = outcome,
                stages = stages,
                diagnosticNote = notes.joinToString("; "),
            )
        }

        AlarmChannelBridge.emitActiveAlarm(spec.toMap())

        handler.removeCallbacks(safetyStopRunnable)
        val capMillis = maxDuration.coerceIn(1, 30) * 60 * 1000L
        handler.postDelayed(safetyStopRunnable, capMillis)

        releaseHandoffWakeLock()
        return START_NOT_STICKY
    }

    private fun canUseFullScreenIntentCompat(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.canUseFullScreenIntent()
        } else {
            true
        }
    }

    private fun acquireHandoffWakeLock() {
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            if (serviceWakeLock == null) {
                serviceWakeLock = pm.newWakeLock(
                    PowerManager.PARTIAL_WAKE_LOCK,
                    "TaskMate:ServiceHandoff",
                )
            }
            if (serviceWakeLock?.isHeld == false) {
                serviceWakeLock?.acquire(15_000L)
            }
        } catch (_: Exception) {
        }
    }

    private fun releaseHandoffWakeLock() {
        try {
            if (serviceWakeLock?.isHeld == true) {
                serviceWakeLock?.release()
            }
        } catch (_: Exception) {
        }
    }

    private fun startLoopingAlarmSound(soundKey: String): Pair<Boolean, String> {
        val uri = AlarmNotifications.resolveSoundUri(this, soundKey)
            ?: return Pair(false, "No valid alarm sound URI resolved for $soundKey")

        val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val alarmVolume = try {
            audioManager.getStreamVolume(AudioManager.STREAM_ALARM)
        } catch (_: Exception) {
            -1
        }
        val focusGranted = requestAlarmAudioFocus(audioManager)

        return try {
            val player = buildPlayer(uri)
            mediaPlayer = player
            val info = "Playing tone=$soundKey, focusGranted=$focusGranted, alarmStreamVol=$alarmVolume"
            if (alarmVolume == 0) {
                Log.w(TAG, "Alarm stream volume is 0")
                Pair(true, "$info (warning: alarm volume is 0)")
            } else {
                Pair(true, info)
            }
        } catch (e: Exception) {
            Log.w(TAG, "Custom tone failed, trying system alarm tone", e)
            try {
                val fallbackUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                    ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                    ?: throw e
                val player = buildPlayer(fallbackUri)
                mediaPlayer = player
                Pair(true, "Playing system fallback alarm tone (focusGranted=$focusGranted, vol=$alarmVolume)")
            } catch (e2: Exception) {
                Log.e(TAG, "No alarm tone could be played", e2)
                Pair(false, "MediaPlayer failed: ${e2.javaClass.simpleName}: ${e2.message}")
            }
        }
    }

    private fun requestAlarmAudioFocus(audioManager: AudioManager): Boolean {
        return try {
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                    .setAudioAttributes(attrs)
                    .setAcceptsDelayedFocusGain(false)
                    .setOnAudioFocusChangeListener { }
                    .build()
                audioFocusRequest = req
                audioManager.requestAudioFocus(req) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
            } else {
                @Suppress("DEPRECATION")
                audioManager.requestAudioFocus(
                    null,
                    AudioManager.STREAM_ALARM,
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT,
                ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun abandonAlarmAudioFocus() {
        try {
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                audioFocusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
                audioFocusRequest = null
            } else {
                @Suppress("DEPRECATION")
                audioManager.abandonAudioFocus(null)
            }
        } catch (_: Exception) {
        }
    }

    private fun buildPlayer(uri: Uri): MediaPlayer {
        val player = MediaPlayer().apply {
            setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
            setOnErrorListener { _, what, extra ->
                Log.e(TAG, "MediaPlayer error what=$what extra=$extra")
                false
            }
            setDataSource(this@AlarmForegroundService, uri)
            isLooping = true
            prepare()
            start()
        }
        return player
    }

    private fun startVibration() {
        vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
            vm.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }

        val pattern = longArrayOf(0, 500, 350, 500, 700)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator?.vibrate(VibrationEffect.createWaveform(pattern, 0))
            } else {
                @Suppress("DEPRECATION")
                vibrator?.vibrate(pattern, 0)
            }
        } catch (_: Exception) {
        }
    }

    private fun stopPlaybackResources() {
        mediaPlayer?.let {
            try {
                if (it.isPlaying) it.stop()
            } catch (_: Exception) {
            }
            try {
                it.release()
            } catch (_: Exception) {
            }
        }
        mediaPlayer = null
        abandonAlarmAudioFocus()

        try {
            vibrator?.cancel()
        } catch (_: Exception) {
        }
        vibrator = null
    }

    private fun stopAlarmAndSelf() {
        handler.removeCallbacks(safetyStopRunnable)
        releaseHandoffWakeLock()
        stopPlaybackResources()
        AlarmStore.setActiveAlarm(this, null)
        AlarmChannelBridge.emitAlarmStopped(currentTaskId)
        sendBroadcast(
            Intent(AlarmActivity.ACTION_ALARM_STOPPED).setPackage(packageName),
        )
        currentTaskId = null
        currentAlarmId = -1
        currentOccurrenceKey = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    override fun onDestroy() {
        handler.removeCallbacks(safetyStopRunnable)
        releaseHandoffWakeLock()
        stopPlaybackResources()
        super.onDestroy()
    }

    companion object {
        const val TAG = "TaskMateAlarmService"
        const val ACTION_START_ALARM = "com.binto.taskmate.taskmate.ACTION_START_ALARM"
        const val ACTION_STOP_ALARM = "com.binto.taskmate.taskmate.ACTION_STOP_ALARM"

        fun stop(context: Context) {
            AlarmStore.setActiveAlarm(context, null)
            AlarmChannelBridge.emitAlarmStopped(null)
            try {
                context.sendBroadcast(
                    Intent(AlarmActivity.ACTION_ALARM_STOPPED).setPackage(context.packageName),
                )
            } catch (_: Exception) {
            }
            try {
                context.stopService(Intent(context, AlarmForegroundService::class.java))
            } catch (_: Exception) {
            }
        }
    }
}

/**
 * Audible fallback when background [AlarmForegroundService.startForeground] is blocked by OS/OEM.
 * Posts on [AlarmNotifications.CHANNEL_FALLBACK] (with sound + vibration) instead of the silent FGS channel.
 */
object AlarmDeliveryFallback {
    fun notifyAlarmOnly(
        context: Context,
        spec: NativeAlarmSpec,
        priorStages: List<String> = emptyList(),
        priorNotes: List<String> = emptyList(),
    ) {
        AlarmNotifications.ensureChannels(context)
        val notificationsEnabled = AlarmNotifications.areNotificationsEnabled(context)
        val channelEnabled = AlarmNotifications.isChannelEnabled(context, AlarmNotifications.CHANNEL_FALLBACK)

        val stages = priorStages.toMutableList()
        val notes = priorNotes.toMutableList()
        var posted = false

        if (notificationsEnabled && channelEnabled) {
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.notify(spec.alarmId, AlarmNotifications.buildFallbackAlarmNotification(context, spec))
                posted = true
                stages.add("notification_displayed")
                AlarmStore.appendDiagnostic(
                    context,
                    stage = "fallback_notification_displayed",
                    taskId = spec.taskId,
                    alarmId = spec.alarmId,
                    success = true,
                    detail = "Posted audible fallback notification on ${AlarmNotifications.CHANNEL_FALLBACK}",
                )
            } catch (e: Exception) {
                notes.add("Fallback notify failed: ${e.javaClass.simpleName}: ${e.message}")
                AlarmStore.appendDiagnostic(
                    context,
                    stage = "notification_blocked",
                    taskId = spec.taskId,
                    alarmId = spec.alarmId,
                    success = false,
                    detail = "Fallback notify threw ${e.javaClass.simpleName}: ${e.message}",
                )
            }
        } else {
            stages.add("notification_blocked")
            notes.add("Fallback notification blocked (enabled=$notificationsEnabled, channel=$channelEnabled)")
            AlarmStore.appendDiagnostic(
                context,
                stage = "notification_blocked",
                taskId = spec.taskId,
                alarmId = spec.alarmId,
                success = false,
                detail = "Notifications disabled (enabled=$notificationsEnabled, channel=$channelEnabled)",
            )
        }

        val outcome = if (posted) "notification_only" else "blocked"
        AlarmStore.appendDeliveredEvent(
            context = context,
            spec = spec,
            eventType = "alarm_fallback",
            deliveryOutcome = outcome,
            stages = stages,
            diagnosticNote = notes.joinToString("; "),
        )
    }
}
