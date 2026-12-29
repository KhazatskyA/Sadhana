package dev.sadhana.sadhana

import android.app.NotificationManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.AudioPlaybackConfiguration
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.PowerManager
import android.os.SystemClock
import android.test.InstrumentationTestCase
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit

@Suppress("DEPRECATION")
class WakeAlarmTest : InstrumentationTestCase() {
    fun testAlarmPlaysAtDeadlineWhileScreenIsOff() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val context = instrumentation.targetContext
        val power = context.getSystemService(PowerManager::class.java)
        val audio = context.getSystemService(AudioManager::class.java)
        assertNull("Stop the practice timer before this test", PracticeTimer(context).session())
        assertTrue("Allow exact alarms for the test app", WakeAlarm.canSchedule(context))
        val screenWasOn = power.isInteractive
        val events = LinkedBlockingQueue<Long>()
        val callback = object : AudioManager.AudioPlaybackCallback() {
            override fun onPlaybackConfigChanged(configs: List<AudioPlaybackConfiguration>) {
                if (configs.any { it.audioAttributes.usage == AudioAttributes.USAGE_ALARM }) {
                    events.offer(SystemClock.elapsedRealtime())
                }
            }
        }
        audio.registerAudioPlaybackCallback(callback, Handler(Looper.getMainLooper()))
        try {
            if (screenWasOn) shell("input keyevent KEYCODE_SLEEP")
            assertFalse("The display must be off", power.isInteractive)
            instrumentation.runOnMainSync {
                WakeAlarm.schedule(context, SystemClock.elapsedRealtime() + 1_000)
                WakeAlarm.cancel(context)
            }
            assertNull("A cancelled alarm must stay silent", events.poll(2, TimeUnit.SECONDS))

            val deadline = SystemClock.elapsedRealtime() + 2_000
            instrumentation.runOnMainSync { WakeAlarm.schedule(context, deadline) }
            val playedAt = events.poll(8, TimeUnit.SECONDS)
            assertNotNull("The scheduled alarm must start Android audio", playedAt)
            assertTrue("The alarm must wait for the deadline", playedAt!! >= deadline - 50)
            assertFalse("The alarm plays without turning on the display", power.isInteractive)
        } finally {
            instrumentation.runOnMainSync { WakeAlarm.cancel(context) }
            audio.unregisterAudioPlaybackCallback(callback)
            if (screenWasOn) shell("input keyevent KEYCODE_WAKEUP")
        }
    }

    fun testReminderRepeatsOncePerMinuteWithNoPlayerBetweenCues() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val context = instrumentation.targetContext
        val power = context.getSystemService(PowerManager::class.java)
        val audio = context.getSystemService(AudioManager::class.java)
        val notifications = context.getSystemService(NotificationManager::class.java)
        val db = DiaryDatabase.open(context)
        val id = "test_reminder_" + java.util.UUID.randomUUID()
        assertTrue("Allow exact alarms for the test app", WakeAlarm.canSchedule(context))
        assertNull(PracticeTimer(context).session())
        val screenWasOn = power.isInteractive
        val events = LinkedBlockingQueue<Pair<Boolean, Long>>()
        val callback = object : AudioManager.AudioPlaybackCallback() {
            private var playing = false
            override fun onPlaybackConfigChanged(configs: List<AudioPlaybackConfiguration>) {
                val active = configs.any { it.audioAttributes.usage == AudioAttributes.USAGE_ALARM }
                if (active != playing) {
                    playing = active
                    events.offer(active to System.currentTimeMillis())
                }
            }
        }
        fun set(reminder: PracticeReminder) = synchronized(db) {
            db.saveReminder(reminder)
            PracticeAlarmScheduler.refresh(context, db)
        }
        fun checkCue(at: Long) {
            val start = events.poll(at - System.currentTimeMillis() + 10_000, TimeUnit.MILLISECONDS)
            assertNotNull("Expected an alarm sound at $at", start)
            assertTrue(start!!.first)
            assertTrue("No early cue or extra playback", start.second >= at - 100)
            val end = events.poll(6, TimeUnit.SECONDS)
            assertNotNull("Player should release promptly", end)
            assertFalse(end!!.first)
            assertFalse(power.isInteractive)
            assertNull(PracticeTimer(context).session())
            assertTrue(notifications.activeNotifications.isEmpty())
        }
        audio.registerAudioPlaybackCallback(callback, Handler(Looper.getMainLooper()))
        try {
            if (screenWasOn) shell("input keyevent KEYCODE_SLEEP")
            val deadline = System.currentTimeMillis() + 6_000
            val cue = PracticeReminder(id, 1, TimerSound.SOFT_BELL, deadline - 60_000)
            set(cue)
            checkCue(deadline)
            checkCue(deadline + 60_000)
            val finish = cue.copy(sound = TimerSound.KALIMBA, startedAt = System.currentTimeMillis() - 54_000)
            set(finish)
            checkCue(finish.startedAt + 60_000)
            set(finish.copy(startedAt = System.currentTimeMillis() - 54_000))
            set(finish.copy(startedAt = 0))
            assertNull("Cancelled reminder must not ring", events.poll(8, TimeUnit.SECONDS))
        } finally {
            synchronized(db) {
                db.writableDatabase.delete("settings", "key = ?", arrayOf(PracticeReminder.PREFIX + id))
                PracticeAlarmScheduler.refresh(context, db)
            }
            audio.unregisterAudioPlaybackCallback(callback)
            if (screenWasOn) shell("input keyevent KEYCODE_WAKEUP")
        }
    }

    private fun shell(command: String) {
        ParcelFileDescriptor.AutoCloseInputStream(
            instrumentation.uiAutomation.executeShellCommand(command)
        ).use { it.readBytes() }
    }
}
