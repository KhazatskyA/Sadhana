package dev.sadhana.sadhana

import android.content.Intent
import android.os.ParcelFileDescriptor
import android.os.PowerManager
import android.os.SystemClock
import android.test.InstrumentationTestCase

/** Device integration test: ticks must continue through forced Doze with the display off. */
@Suppress("DEPRECATION")
class IntervalTimerServiceTest : InstrumentationTestCase() {
    private fun shell(command: String): String =
        ParcelFileDescriptor.AutoCloseInputStream(
            instrumentation.uiAutomation.executeShellCommand(command)
        ).bufferedReader().use { it.readText() }

    fun testTicksContinueInDozeWithBatteryOptimization() {
        val context = instrumentation.targetContext
        val timer = PracticeTimer(context)
        assertNull("Stop the practice timer before this test", timer.session())
        val powerManager = context.getSystemService(PowerManager::class.java)
        val screenWasOn = powerManager.isInteractive
        val wasExempt = powerManager.isIgnoringBatteryOptimizations(context.packageName)
        val previousLogLevel = shell("getprop log.tag.IntervalTimerService").trim()
        val service = Intent(context, IntervalTimerService::class.java)
        var startedAt: Long? = null
        try {
            if (wasExempt) shell("dumpsys deviceidle whitelist -${context.packageName}")
            assertFalse(powerManager.isIgnoringBatteryOptimizations(context.packageName))
            shell("setprop log.tag.IntervalTimerService DEBUG")
            val start = SystemClock.elapsedRealtime()
            timer.start("lesson_4", start)
            startedAt = start
            val intent = IntervalTimerService.intent(context, start, 2, false)
            instrumentation.runOnMainSync { context.startForegroundService(intent) }
            SystemClock.sleep(4_000)
            assertTrue("The audio stream must start before entering Doze", ticksSince(start).isNotEmpty())
            shell("dumpsys battery unplug")
            shell("input keyevent KEYCODE_SLEEP")
            val idleResult = shell("dumpsys deviceidle force-idle")
            assertTrue(idleResult, idleResult.contains("Now forced in to deep idle mode"))
            val idleStarted = SystemClock.elapsedRealtime()
            val ticks = mutableListOf<Long>()
            // Sample the log as it fills so a device with a small log buffer keeps the early ticks.
            repeat(25) {
                assertFalse("Display must remain off", powerManager.isInteractive)
                assertTrue("Device must remain in Doze", powerManager.isDeviceIdleMode)
                SystemClock.sleep(5_000)
                ticks += ticksSince(ticks.lastOrNull()?.plus(1) ?: idleStarted)
            }
            val idleEnded = SystemClock.elapsedRealtime()
            assertTrue("Expected at least 61 rendered ticks during Doze, got $ticks", ticks.size >= 61)
            assertTrue("Ticks must continue throughout Doze sampling: $ticks",
                ticks.first() - idleStarted < 3_000 && idleEnded - ticks.last() < 3_000)
            // Some devices report the playhead in batches. Check both gaps and cumulative drift.
            assertTrue("Ticks must keep a two-second cadence: $ticks",
                ticks.zipWithNext().all { (a, b) -> b - a in 1_400..2_600 } &&
                    kotlin.math.abs(ticks.last() - ticks.first() - (ticks.size - 1) * 2_000L) <= 750)
            timer.clear()
            context.stopService(service)
            shell("dumpsys deviceidle unforce")
            SystemClock.sleep(500)
            val afterStop = SystemClock.elapsedRealtime()
            SystemClock.sleep(3_000)
            assertTrue("No ticks after stopping", ticksSince(afterStop).isEmpty())
        } finally {
            if (startedAt != null && timer.startedAt() == startedAt) timer.clear()
            context.stopService(service)
            shell("dumpsys deviceidle unforce")
            shell("dumpsys battery reset")
            shell("input keyevent ${if (screenWasOn) "KEYCODE_WAKEUP" else "KEYCODE_SLEEP"}")
            if (wasExempt) shell("dumpsys deviceidle whitelist +${context.packageName}")
            shell("setprop log.tag.IntervalTimerService ${previousLogLevel.ifEmpty { "INFO" }}")
        }
    }

    fun testRepeatedStepChangesCadenceAndCanBeSilent() {
        val context = instrumentation.targetContext
        val timer = PracticeTimer(context)
        assertNull("Stop the practice timer before this test", timer.session())
        val previous = shell("getprop log.tag.IntervalTimerService").trim()
        val plan = CompositePlan(false, listOf(
            CompositePlan.Step("a", "Step", 6, 1),
            CompositePlan.Step("a", "Step", 4, null),
            CompositePlan.Step("a", "Step", 10, 2)
        ))
        shell("setprop log.tag.IntervalTimerService DEBUG")
        val start = SystemClock.elapsedRealtime()
        try {
            timer.start("custom_plan", start, plan = plan)
            // Bypass speech to isolate the audio track from the installed voice.
            timer.markAnnounced(start, 0, false)
            val intent = IntervalTimerService.intent(context, start, null, false)
            instrumentation.runOnMainSync { context.startForegroundService(intent) }
            SystemClock.sleep(4_000)
            timer.markAnnounced(start, 1, false)
            SystemClock.sleep(4_000)
            timer.markAnnounced(start, 2, false)
            SystemClock.sleep(11_000)
            val ticks = ticksSince(start).map { it - start }
            val first = ticks.filter { it < 6_000 }
            val last = ticks.filter { it >= 10_000 }
            assertTrue("Expected one-second ticks: $ticks", first.size >= 4 &&
                first.zipWithNext().all { (a, b) -> b - a in 500..1_500 })
            assertTrue("Expected a silent step: $ticks", ticks.none { it in 6_500..11_500 })
            assertTrue("Expected two-second ticks: $ticks", last.size >= 3 &&
                last.zipWithNext().all { (a, b) -> b - a in 1_500..2_500 })
        } finally {
            if (timer.startedAt() == start) timer.clear()
            context.stopService(Intent(context, IntervalTimerService::class.java))
            WakeAlarm.cancel(context)
            shell("setprop log.tag.IntervalTimerService ${previous.ifEmpty { "INFO" }}")
        }
    }

    fun testWaveKeepsPhaseAcrossChunksAfterRestart() {
        val sample = TimerSoundKind.TICK.defaultSound.tickSamples(instrumentation.targetContext)
        val wave = IntervalTickWave(2, 20, sample)
        val chunk = ShortArray(IntervalTickWave.CHUNK_FRAMES)
        val frames = ShortArray(chunk.size * 45)
        repeat(frames.size / chunk.size) { index ->
            wave.fill(chunk)
            chunk.copyInto(frames, index * chunk.size)
        }
        val firstTick = 31_680
        val secondTick = firstTick + 32_000
        assertEquals(firstTick.toLong(), wave.firstTickFrame)
        assertTrue(frames.take(firstTick).all { it == 0.toShort() })
        assertTrue(sample.size > chunk.size)
        assertTrue(sample.contentEquals(frames.copyOfRange(firstTick, firstTick + sample.size)))
        assertTrue(frames.sliceArray(firstTick + sample.size until secondTick).all { it == 0.toShort() })
        assertTrue(sample.contentEquals(frames.copyOfRange(secondTick, secondTick + sample.size)))
    }

    private fun ticksSince(time: Long): List<Long> = Regex("Interval tick played at (\\d+)")
        .findAll(shell("logcat -d -s IntervalTimerService:D *:S"))
        .map { it.groupValues[1].toLong() }.filter { it >= time }.toList()
}
