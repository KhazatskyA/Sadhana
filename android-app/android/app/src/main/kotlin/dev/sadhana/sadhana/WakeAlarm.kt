package dev.sadhana.sadhana

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import java.util.UUID

internal object WakeAlarm {
    private const val TOKEN = "token"
    private const val PLAYBACK_TIMEOUT_MS = 6_000L
    private var stopSound: (() -> Unit)? = null

    fun canSchedule(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            context.getSystemService(AlarmManager::class.java).canScheduleExactAlarms()

    fun schedule(context: Context, triggerAt: Long) {
        val token = UUID.randomUUID().toString()
        check(state(context).edit().putString(TOKEN, token).commit())
        val operation = PendingIntent.getBroadcast(
            context, 0, receiverIntent(context).putExtra(TOKEN, token),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_CANCEL_CURRENT or PendingIntent.FLAG_ONE_SHOT
        )
        val showAlarm = PendingIntent.getActivity(
            context, 0, Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }, PendingIntent.FLAG_IMMUTABLE
        )
        val clockTime = System.currentTimeMillis() + (triggerAt - SystemClock.elapsedRealtime())
        context.getSystemService(AlarmManager::class.java)
            .setAlarmClock(AlarmManager.AlarmClockInfo(clockTime, showAlarm), operation)
    }

    fun cancel(context: Context) {
        stopSound?.invoke()
        state(context).edit().remove(TOKEN).apply()
        PendingIntent.getBroadcast(
            context, 0, receiverIntent(context),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_ONE_SHOT
        )?.let {
            context.getSystemService(AlarmManager::class.java).cancel(it)
            it.cancel()
        }
    }

    private fun state(context: Context) = context.getSharedPreferences("wake_alarm", Context.MODE_PRIVATE)

    private fun receiverIntent(context: Context) = Intent(context, WakeAlarmReceiver::class.java)

    class WakeAlarmReceiver : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val token = intent.getStringExtra(TOKEN) ?: return
            val state = state(context)
            if (state.getString(TOKEN, null) != token) return
            state.edit().remove(TOKEN).apply()

            val timer = PracticeTimer(context)
            val start = timer.startedAt()
            val plan = timer.plan()
            if (start != null && plan != null) {
                val service = IntervalTimerService.intent(context, start, null, plan.russian)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(service)
                else context.startService(service)
                return
            }

            val playback = TimerSoundPlayback(context)
            val handler = Handler(Looper.getMainLooper())
            val wakeLock = context.getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Sadhana:wakeAlarm")
            val pending = goAsync()
            val finish = Runnable {
                stopSound = null
                try {
                    playback.close()
                } finally {
                    if (wakeLock.isHeld) wakeLock.release()
                    pending.finish()
                }
            }
            stopSound = {
                handler.removeCallbacks(finish)
                finish.run()
            }
            try {
                wakeLock.acquire(PLAYBACK_TIMEOUT_MS + 1_000)
                handler.postDelayed(finish, PLAYBACK_TIMEOUT_MS)
                val sound = TimerSoundSettings(context).selected(TimerSoundKind.FINISH)
                playback.play(sound) { stopSound?.invoke() }
            } catch (exception: RuntimeException) {
                Log.e("WakeAlarm", "Could not play the alarm sound", exception)
                stopSound?.invoke()
            }
        }
    }
}
