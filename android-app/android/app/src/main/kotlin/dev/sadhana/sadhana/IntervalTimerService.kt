package dev.sadhana.sadhana

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log

class IntervalTimerService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private val practiceTimer by lazy { PracticeTimer(applicationContext) }
    private var mediaSession: MediaSession? = null
    private var playback: IntervalTickAudio? = null
    private var startedAt = 0L
    private var intervalSeconds = 0L

    private val retryPlayback = Runnable { startPlayback() }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val start = intent?.getLongExtra("startedAt", -1L) ?: -1L
        val interval = intent?.getLongExtra("intervalSeconds", 0L) ?: 0L
        try {
            startForeground(NOTIFICATION_ID, notification(intent?.getBooleanExtra("russian", false) == true))
            if (start != practiceTimer.startedAt() || interval !in 1..IntervalTickWave.MAX_INTERVAL_SECONDS) {
                if (playback == null) stopSelf(startId)
                return START_NOT_STICKY
            }
            if (playback == null || startedAt != start || intervalSeconds != interval) {
                startedAt = start
                intervalSeconds = interval
                startPlayback()
            }
        } catch (exception: RuntimeException) {
            Log.e(TAG, "Could not start the interval timer", exception)
            stopSelf(startId)
            return START_NOT_STICKY
        }
        // Redelivery preserves the original start and cadence after process reclamation.
        return START_REDELIVER_INTENT
    }

    private fun startPlayback() {
        handler.removeCallbacks(retryPlayback)
        playback?.close()
        playback = null
        if (practiceTimer.startedAt() != startedAt) {
            stopSelf()
            return
        }
        playback = IntervalTickAudio(startedAt, intervalSeconds) { failed, error ->
            handler.post {
                if (playback === failed) {
                    Log.w(TAG, "Recreating the interval audio stream", error)
                    handler.postDelayed(retryPlayback, 1_000)
                }
            }
        }.also { it.start() }
    }

    @Suppress("DEPRECATION")
    private fun notification(russian: Boolean): Notification {
        val title = if (russian) "Интервальный таймер" else "Interval timer"
        val content = if (russian) "Таймер запущен" else "Timer is running"
        val openApp = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }, PendingIntent.FLAG_IMMUTABLE
        )
        val session = mediaSession ?: MediaSession(this, TAG).also { mediaSession = it }
        session.setSessionActivity(openApp)
        session.setMetadata(MediaMetadata.Builder().putString(MediaMetadata.METADATA_KEY_TITLE, title).build())
        session.setPlaybackState(PlaybackState.Builder()
            .setState(PlaybackState.STATE_PLAYING, PlaybackState.PLAYBACK_POSITION_UNKNOWN, 1f)
            .build())
        session.isActive = true
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, title, NotificationManager.IMPORTANCE_LOW)
            )
            Notification.Builder(this, CHANNEL)
        } else {
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(title)
            .setContentText(content)
            .setContentIntent(openApp)
            .setStyle(Notification.MediaStyle().setMediaSession(session.sessionToken))
            .setOngoing(true)
            .build()
    }

    override fun onDestroy() {
        handler.removeCallbacks(retryPlayback)
        playback?.close()
        playback = null
        mediaSession?.release()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        private const val TAG = IntervalTickAudio.TAG
        private const val CHANNEL = "interval_timer"
        private const val NOTIFICATION_ID = 1

        fun intent(context: Context, startedAt: Long, intervalSeconds: Long, russian: Boolean): Intent =
            Intent(context, IntervalTimerService::class.java)
                .putExtra("startedAt", startedAt)
                .putExtra("intervalSeconds", intervalSeconds)
                .putExtra("russian", russian)
    }
}
