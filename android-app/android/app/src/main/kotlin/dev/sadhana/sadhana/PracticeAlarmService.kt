package dev.sadhana.sadhana

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.util.Log

internal data class RingingPracticeAlarm(
    val id: String,
    val names: List<String>,
    val russian: Boolean,
    val sound: TimerSound,
    val expiresAt: Long,
    val compositeNames: List<String> = emptyList(),
    /** The session this alarm starts, when it starts exactly one. */
    val sessionId: String? = null
) {
    fun toBundle() = Bundle().apply {
        putString("id", id)
        putStringArrayList("names", ArrayList(names))
        putStringArrayList("compositeNames", ArrayList(compositeNames))
        putBoolean("russian", russian)
        putString("sound", sound.id)
        putLong("expiresAt", expiresAt)
        putString("sessionId", sessionId)
    }

    companion object {
        fun read(bundle: Bundle) = RingingPracticeAlarm(
            requireNotNull(bundle.getString("id")),
            requireNotNull(bundle.getStringArrayList("names")),
            bundle.getBoolean("russian"),
            requireNotNull(TimerSound.find(bundle.getString("sound"))),
            bundle.getLong("expiresAt"),
            bundle.getStringArrayList("compositeNames").orEmpty(),
            bundle.getString("sessionId")
        )
    }
}

class PracticeAlarmService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private val countdown = Runnable { updatePlayback() }
    private val playback by lazy { TimerSoundPlayback(this) }
    private val alarms = linkedMapOf<String, RingingPracticeAlarm>()
    private val reminders = linkedSetOf<String>()
    private val compositeReminders = linkedSetOf<String>()
    private var russian = false
    private var currentSound: TimerSound? = null

    override fun onBind(intent: Intent?): IBinder? = null

    @Suppress("DEPRECATION")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP) {
            endRinging(keepReminder = false)
            return START_NOT_STICKY
        }
        if (intent?.action == SNOOZE) {
            val now = System.currentTimeMillis()
            PracticeAlarmScheduler.snooze(this, alarms.keys, now + SNOOZE_MINUTES * 60_000L)
            endRinging(keepReminder = false)
            return START_NOT_STICKY
        }
        val incoming = intent?.getParcelableArrayListExtra<Bundle>(ALARMS)
            .orEmpty().map(RingingPracticeAlarm::read)
        if (incoming.isEmpty()) {
            if (alarms.isEmpty()) stopSelf(startId)
            return START_NOT_STICKY
        }
        russian = incoming.first().russian
        for (alarm in incoming) {
            alarms[alarm.id] = alarm
            reminders.addAll(alarm.names)
            compositeReminders.addAll(alarm.compositeNames)
        }
        createChannel(this, russian)
        startForeground(NOTIFICATION_ID, notification(ringing = true))
        if (intent?.getBooleanExtra(SILENT, false) == true) {
            // Another session is running: a quiet reminder instead of a ring.
            endRinging(keepReminder = true)
            return START_NOT_STICKY
        }
        updatePlayback()
        // A redelivered command keeps its original elapsed-time deadline.
        return START_REDELIVER_INTENT
    }

    private fun updatePlayback() {
        handler.removeCallbacks(countdown)
        val now = SystemClock.elapsedRealtime()
        alarms.values.removeAll { it.expiresAt <= now }
        val next = alarms.values.minByOrNull { it.expiresAt }
        if (next == null) {
            endRinging(keepReminder = true)
            return
        }
        try {
            // Overlapping reminders share one speaker. The earliest deadline sounds first.
            if (currentSound != next.sound) {
                playback.play(next.sound, loop = true, alarm = true) { endRinging(keepReminder = true) }
                currentSound = next.sound
            }
            handler.postDelayed(countdown, (next.expiresAt - SystemClock.elapsedRealtime()).coerceAtLeast(0))
        } catch (error: RuntimeException) {
            Log.e("PracticeAlarm", "Could not play the alarm", error)
            endRinging(keepReminder = true)
        }
    }

    private fun endRinging(keepReminder: Boolean) {
        closePlayback()
        if (keepReminder) {
            stopForeground(STOP_FOREGROUND_DETACH)
            getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, notification(ringing = false))
        } else {
            stopForeground(STOP_FOREGROUND_REMOVE)
        }
        alarms.clear()
        reminders.clear()
        compositeReminders.clear()
        stopSelf()
    }

    private fun closePlayback() {
        handler.removeCallbacks(countdown)
        playback.close()
        currentSound = null
    }

    override fun onDestroy() {
        closePlayback()
        super.onDestroy()
    }

    @Suppress("DEPRECATION")
    private fun notification(ringing: Boolean): Notification {
        val session = alarms.values.singleOrNull()?.takeIf { it.sessionId != null }
            ?: alarms.values.firstOrNull { it.sessionId != null }
        val title = session?.compositeNames?.firstOrNull() ?: session?.names?.firstOrNull()
            ?: if (russian) "Время для практик" else "Time for your practices"
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this).setPriority(Notification.PRIORITY_HIGH)
        }
        if (ringing && session?.sessionId != null) {
            builder.addAction(
                Notification.Action.Builder(
                    null, if (russian) "Начать" else "Start",
                    PracticeAlarmScheduler.startSession(this, session.sessionId, session.id)
                ).build()
            )
            val snooze = PendingIntent.getService(
                this, 1, Intent(this, PracticeAlarmService::class.java).setAction(SNOOZE),
                PendingIntent.FLAG_IMMUTABLE
            )
            builder.addAction(
                Notification.Action.Builder(
                    null, if (russian) "Отложить на $SNOOZE_MINUTES мин" else "Snooze $SNOOZE_MINUTES min", snooze
                ).build()
            )
        }
        if (ringing) {
            val stop = PendingIntent.getService(
                this, 0, Intent(this, PracticeAlarmService::class.java).setAction(STOP),
                PendingIntent.FLAG_IMMUTABLE
            )
            builder.addAction(
                Notification.Action.Builder(
                    null, if (russian) "Выключить" else "Turn off", stop
                ).build()
            )
            builder.setDeleteIntent(stop)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            }
        }
        val ordered = compositeReminders + reminders
        return builder
            .setSmallIcon(R.drawable.ic_practice_alarm)
            .setCategory(Notification.CATEGORY_ALARM)
            .setContentTitle(title)
            .setContentText(ordered.joinToString(", "))
            .setStyle(Notification.BigTextStyle().bigText(ordered.joinToString("\n")))
            .setContentIntent(PracticeAlarmScheduler.openToday(this, ringing))
            .setOngoing(ringing)
            .setOnlyAlertOnce(true)
            .setAutoCancel(!ringing)
            .build()
    }

    companion object {
        internal const val CHANNEL_ID = "practice_alarm_playback"
        private const val LEGACY_CHANNEL_ID = "practice_alarms"
        internal const val NOTIFICATION_ID = 2
        private const val ALARMS = "alarms"
        private const val STOP = "dev.sadhana.sadhana.STOP_PRACTICE_ALARM"
        private const val SNOOZE = "dev.sadhana.sadhana.SNOOZE_PRACTICE_ALARM"
        private const val SILENT = "silent"
        const val SNOOZE_MINUTES = 10

        internal fun ring(context: Context, alarms: List<RingingPracticeAlarm>, silent: Boolean = false) {
            if (alarms.isEmpty()) return
            val intent = Intent(context, PracticeAlarmService::class.java)
                .putParcelableArrayListExtra(ALARMS, ArrayList(alarms.map { it.toBundle() }))
                .putExtra(SILENT, silent)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
            else context.startService(intent)
        }

        internal fun notificationsEnabled(context: Context, russian: Boolean): Boolean {
            val manager = context.getSystemService(NotificationManager::class.java)
            createChannel(context, russian)
            return manager.areNotificationsEnabled() && (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                manager.getNotificationChannel(CHANNEL_ID).importance != NotificationManager.IMPORTANCE_NONE)
        }

        private fun createChannel(context: Context, russian: Boolean) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager = context.getSystemService(NotificationManager::class.java)
            val name = if (russian) "Будильники для практик" else "Practice alarms"
            val old = manager.getNotificationChannel(LEGACY_CHANNEL_ID)
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, name, old?.importance ?: NotificationManager.IMPORTANCE_HIGH).apply {
                    // The service plays the alarm tone through the alarm audio stream.
                    setSound(null, null)
                }
            )
        }
    }
}
