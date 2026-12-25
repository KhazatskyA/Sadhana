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
import android.os.SystemClock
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
    private var stepStart = -1L
    private var stepIndex = -1
    private var announcement: PracticeAnnouncement? = null
    private val advance = Runnable {
        if (practiceTimer.startedAt() == startedAt) practiceTimer.plan()?.let(::updateStep)
    }
    private var intervalSeconds = 0L
    private var tickSamples = shortArrayOf()

    private val retryPlayback = Runnable { startTickPlayback() }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val start = intent?.getLongExtra("startedAt", -1L) ?: -1L
        val interval = intent?.getLongExtra("intervalSeconds", 0L) ?: 0L
        val russian = intent?.getBooleanExtra("russian", false) == true
        try {
            val plan = practiceTimer.plan()
            val paths = intent?.getStringExtra("practiceId")?.let(practiceAudio::paths)
                ?: listOfNotNull(intent?.getStringExtra("audioPath"))
            if (startedAt != start) {
                startForeground(NOTIFICATION_ID, notification(russian, paths.isNotEmpty()))
            }
            if (start != practiceTimer.startedAt() || interval !in 0..IntervalTickWave.MAX_INTERVAL_SECONDS ||
                (plan == null && interval == 0L && paths.isEmpty())
            ) {
                if (startedAt == -1L) stopSelf(startId)
                return START_NOT_STICKY
            }
            if (plan != null && practiceTimer.paused()) {
                // Silence until «Продолжить» restarts the service with the moved start.
                closePlayback()
                handler.removeCallbacks(advance)
                WakeAlarm.cancel(this)
                startedAt = start
                stepIndex = -1
                val title = plan.steps.getOrNull(plan.position(practiceTimer.elapsed()).index)?.title
                startForeground(NOTIFICATION_ID, notification(plan.russian, false, title,
                    paused = true))
                return START_REDELIVER_INTENT
            }
            if (startedAt != start) {
                closePlayback()
                startedAt = start
                stepIndex = -1
                if (plan == null) startPlayback(start, interval, paths, russian)
            }
            if (plan != null) updateStep(plan)
        } catch (exception: RuntimeException) {
            Log.e(TAG, "Could not start timer playback", exception)
            stopSelf(startId)
            return START_NOT_STICKY
        }
        // Redelivery preserves the original start and cadence after process reclamation.
        return START_REDELIVER_INTENT
    }

    private fun updateStep(plan: CompositePlan) {
        val start = startedAt
        val (index, offset) = plan.position(practiceTimer.elapsed())
        val step = plan.steps.getOrNull(index)
        handler.removeCallbacks(advance)
        if (step != null && !step.open) {
            // Always count from the original start, independently of speech duration.
            val deadline = start + (offset + step.seconds) * 1_000L
            handler.postDelayed(advance, (deadline - SystemClock.elapsedRealtime()).coerceAtLeast(1L))
            try {
                WakeAlarm.schedule(this, deadline)
            } catch (error: RuntimeException) {
                Log.w(TAG, "Exact alarm unavailable, keeping the in-process deadline", error)
            }
        } else {
            WakeAlarm.cancel(this)
        }
        if (index == stepIndex) return
        closePlayback()
        stepIndex = index
        val title = step?.title ?: if (plan.russian) "Практика завершена" else "Practice complete"
        startForeground(NOTIFICATION_ID, notification(plan.russian, false, title))
        fun resumePlayback() {
            if (practiceTimer.startedAt() != start || index != stepIndex) return
            if (step == null) {
                stopSelf()
            } else {
                startPlayback(start + offset * 1_000L, step.interval ?: 0L,
                    practiceAudio.paths(step.id), plan.russian)
            }
        }
        // A redelivered service intent should not announce the same step twice.
        if (practiceTimer.announcedStep() == index) {
            resumePlayback()
            return
        }
        announcement = PracticeAnnouncement(this).also { cue ->
            cue.play(plan, index) {
                practiceTimer.markAnnounced(start, index, step == null)
                resumePlayback()
            }
        }
    }

    private fun startPlayback(origin: Long, interval: Long, paths: List<String>, russian: Boolean) {
        val start = startedAt
        stepStart = origin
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
                if (interval == 0L && stepIndex < 0) stopSelf()
            }
            audioPlayback?.start()
        }
    }

    private fun startTickPlayback() {
        handler.removeCallbacks(retryPlayback)
        playback?.close()
        playback = null
        if (practiceTimer.startedAt() != startedAt) {
            stopSelf()
            return
        }
        val volume = TimerSoundSettings(this).gain(SoundLevel.TICK)
        if (volume == 0f) return
        playback = IntervalTickAudio(stepStart, intervalSeconds, tickSamples, volume) { failed, error ->
            handler.post {
                if (playback === failed) {
                    Log.w(TAG, "Recreating the interval audio stream", error)
                    handler.postDelayed(retryPlayback, 1_000)
                }
            }
        }.also { it.start() }
    }

    @Suppress("DEPRECATION")
    private fun notification(russian: Boolean, hasAudio: Boolean, step: String? = null, paused: Boolean = false): Notification {
        val title = step ?: if (hasAudio) {
            if (russian) "Аудио практики" else "Practice audio"
        } else {
            if (russian) "Интервальный таймер" else "Interval timer"
        }
        val content = if (paused) {
            if (russian) "Пауза" else "Paused"
        } else if (step != null) {
            if (russian) "Занятие идёт" else "Session in progress"
        } else {
            if (russian) "Таймер запущен" else "Timer is running"
        }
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
        announcement?.close()
        announcement = null
        handler.removeCallbacks(retryPlayback)
        playback?.close()
        playback = null
        audioPlayback?.close()
        audioPlayback = null
    }

    override fun onDestroy() {
        handler.removeCallbacks(advance)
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
