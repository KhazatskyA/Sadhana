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
import android.widget.Toast

class IntervalTimerService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private val practiceTimer by lazy { PracticeTimer(applicationContext) }
    private val practiceAudio by lazy { PracticeAudio(applicationContext) }
    private var mediaSession: MediaSession? = null
    private var playback: IntervalTickAudio? = null
    private var audioPlayback: PracticeAudioPlayback? = null
    private var startedAt = -1L
    private var intervalSeconds = 0L
    private var tickSamples = shortArrayOf()

    private val retryPlayback = Runnable { startTickPlayback() }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val start = intent?.getLongExtra("startedAt", -1L) ?: -1L
        val interval = intent?.getLongExtra("intervalSeconds", 0L) ?: 0L
        val russian = intent?.getBooleanExtra("russian", false) == true
        try {
            val paths = intent?.getStringExtra("practiceId")?.let(practiceAudio::paths)
                ?: listOfNotNull(intent?.getStringExtra("audioPath"))
            startForeground(NOTIFICATION_ID, notification(russian, paths.isNotEmpty()))
            if (start != practiceTimer.startedAt() || interval !in 0..IntervalTickWave.MAX_INTERVAL_SECONDS ||
                (interval == 0L && paths.isEmpty())
            ) {
                if (startedAt == -1L) stopSelf(startId)
                return START_NOT_STICKY
            }
            if (startedAt != start) {
                closePlayback()
                startedAt = start
                intervalSeconds = interval
                if (interval > 0) {
                    val sound = TimerSoundSettings(this).selected(TimerSoundKind.TICK)
                    tickSamples = sound.tickSamples(this)
                    startTickPlayback()
                }
                if (paths.isNotEmpty()) {
                    audioPlayback = PracticeAudioPlayback(this, paths, { practiceTimer.startedAt() == start }) { error ->
                        Log.e(TAG, "Could not play practice audio", error)
                        audioPlayback?.close()
                        audioPlayback = null
                        if (practiceTimer.startedAt() == start) {
                            val message = if (russian) "Не удалось воспроизвести аудио практики."
                                else "Could not play practice audio."
                            Toast.makeText(this, message, Toast.LENGTH_LONG).show()
                        }
                        if (interval == 0L) stopSelf(startId)
                    }
                    audioPlayback?.start()
                }
            }
        } catch (exception: RuntimeException) {
            Log.e(TAG, "Could not start timer playback", exception)
            stopSelf(startId)
            return START_NOT_STICKY
        }
        // Redelivery preserves the original start and cadence after process reclamation.
        return START_REDELIVER_INTENT
    }

    private fun startTickPlayback() {
        handler.removeCallbacks(retryPlayback)
        playback?.close()
        playback = null
        if (practiceTimer.startedAt() != startedAt) {
            stopSelf()
            return
        }
        playback = IntervalTickAudio(startedAt, intervalSeconds, tickSamples) { failed, error ->
            handler.post {
                if (playback === failed) {
                    Log.w(TAG, "Recreating the interval audio stream", error)
                    handler.postDelayed(retryPlayback, 1_000)
                }
            }
        }.also { it.start() }
    }

    @Suppress("DEPRECATION")
    private fun notification(russian: Boolean, hasAudio: Boolean): Notification {
        val title = if (hasAudio) {
            if (russian) "Аудио практики" else "Practice audio"
        } else {
            if (russian) "Интервальный таймер" else "Interval timer"
        }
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
                NotificationChannel(CHANNEL, if (russian) "Звук таймера" else "Timer audio", NotificationManager.IMPORTANCE_LOW)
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

    private fun closePlayback() {
        handler.removeCallbacks(retryPlayback)
        playback?.close()
        playback = null
        audioPlayback?.close()
        audioPlayback = null
    }

    override fun onDestroy() {
        closePlayback()
        mediaSession?.release()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        private const val TAG = IntervalTickAudio.TAG
        private const val CHANNEL = "interval_timer"
        private const val NOTIFICATION_ID = 1

        fun intent(context: Context, startedAt: Long, intervalSeconds: Long?, russian: Boolean, practiceId: String? = null): Intent =
            Intent(context, IntervalTimerService::class.java)
                .putExtra("startedAt", startedAt)
                .putExtra("intervalSeconds", intervalSeconds ?: 0L)
                .putExtra("russian", russian)
                .putExtra("practiceId", practiceId)
    }
}
