package dev.sadhana.sadhana

import android.test.InstrumentationTestCase

@Suppress("DEPRECATION")
class PracticeTimerTest : InstrumentationTestCase() {
    private var elapsedRealtime = 10_000L
    private var boot = 1
    private fun timer() = PracticeTimer(
        instrumentation.targetContext, { elapsedRealtime }, { boot }, "test_practice_timer"
    )

    override fun setUp() {
        super.setUp()
        timer().clear()
    }

    override fun tearDown() {
        timer().clear()
        super.tearDown()
    }

    fun testSleepAndRecreationKeepEntireMeasurement() {
        val original = timer()
        original.start("lesson_4", elapsedRealtime)
        elapsedRealtime += 5_000
        assertEquals(5L, original.elapsed())
        // No callbacks during two hours of sleep. A new instance reads persisted start.
        elapsedRealtime += 2 * 60 * 60 * 1_000L
        val restored = timer()
        assertEquals("lesson_4", restored.session()!!["practiceId"])
        assertEquals(7_205L, restored.elapsed())
        elapsedRealtime += 2_999
        assertEquals(7_207L, restored.elapsed())
        restored.clear()
        assertNull(timer().session())
    }

    fun testCompositePlanAndFinalAnnouncementSurviveRecreation() {
        val start = elapsedRealtime
        val plan = CompositePlan(true, listOf(
            CompositePlan.Step("kirtan", "Киртан", 60, null),
            CompositePlan.Step("lesson_4", "Четвёртый урок", 180, 30)
        ))
        timer().start("custom_plan", start, plan = plan, alarmId = "evening")
        assertEquals("evening", timer().session()!!["alarmId"])
        elapsedRealtime += 65_000
        val restored = timer().plan()!!
        assertEquals(plan.steps, restored.steps)
        val steps = timer().session()!!["steps"] as List<*>
        assertEquals(listOf(null, 30L), steps.map { (it as Map<*, *>)["intervalSeconds"] })
        assertTrue(restored.russian)
        assertEquals(1, restored.position(timer().elapsed()).index)
        timer().markAnnounced(start - 1, 2, true)
        assertEquals(false, timer().session()!!["announced"])
        timer().markAnnounced(start, 1, false)
        assertEquals(1, timer().announcedStep())
        timer().markAnnounced(start, 2, true)
        assertEquals(true, timer().session()!!["announced"])
        timer().clear()
        assertNull(timer().plan())
    }

    // JSON serialization uses the Android implementation of org.json.
    fun testNextPreservesEarlierSkipsAndCompletesTheOpenStep() {
        val first = CompositePlan.Step("a", "Киртан", 60, null)
        val open = CompositePlan.Step("c", "Свадхьяя", 0, null, open = true)
        val plan = CompositePlan(true, listOf(first.copy(skipped = true), open, first))
        timer().start("custom_plan", elapsedRealtime, plan = plan)
        elapsedRealtime += 100_000
        assertTrue(timer().advance(1))
        val restored = timer().plan()!!
        assertEquals(plan.advance(100, 1).steps, restored.steps)
        val steps = timer().session()!!["steps"] as List<*>
        assertEquals(listOf(true, false, false), steps.map { (it as Map<*, *>)["skipped"] })
    }

    fun testOlderSessionsDefaultToNoSkips() {
        val plan = CompositePlan.decode(
            """{"russian":true,"steps":[{"id":"a","title":"Киртан","seconds":60,"open":false}]}"""
        )
        assertFalse(plan.steps.single().skipped)
    }

    fun testRebootDiscardsTimestampEvenIfNewUptimeIsGreater() {
        timer().start("lesson_4", elapsedRealtime)
        boot++
        elapsedRealtime += 50_000
        assertNull(timer().session())
    }

    fun testSecondStartCannotReplaceActiveMeasurement() {
        timer().start("lesson_4", elapsedRealtime)
        elapsedRealtime += 30_000
        try {
            timer().start("kirtan", elapsedRealtime)
            fail("Active start must not be overwritten")
        } catch (_: IllegalStateException) {
            assertEquals(30L, timer().elapsed())
        }
    }
}
