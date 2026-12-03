package dev.sadhana.sadhana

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

    private fun shell(command: String) {
        ParcelFileDescriptor.AutoCloseInputStream(
            instrumentation.uiAutomation.executeShellCommand(command)
        ).use { it.readBytes() }
    }
}
