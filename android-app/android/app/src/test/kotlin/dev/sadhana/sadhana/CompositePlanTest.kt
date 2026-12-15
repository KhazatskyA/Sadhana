package dev.sadhana.sadhana

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class CompositePlanTest {
    private val first = CompositePlan.Step("a", "Киртан", 60, null)
    private val second = CompositePlan.Step("b", "Асаны", 120, 10)
    private val plan = CompositePlan(true, listOf(first, second, first))

    @Test fun elapsedTimeDeterminesPositionEvenAfterSleep() {
        assertEquals(CompositePlan.Position(0, 0), plan.position(59))
        assertEquals(CompositePlan.Position(1, 60), plan.position(60))
        assertEquals(CompositePlan.Position(1, 60), plan.position(179))
        assertEquals(CompositePlan.Position(2, 180), plan.position(181))
        assertEquals(CompositePlan.Position(3, 240), plan.position(240))
        assertEquals(CompositePlan.Position(3, 240), plan.position(500))
    }

    @Test fun announcementsUseTheStepNameAndLanguage() {
        assertTrue(plan.announcement(0).contains("Киртан"))
        assertTrue(plan.announcement(1).contains("Асаны"))
        assertEquals("Последняя практика «Киртан» завершена.", plan.announcement(3))
        val english = CompositePlan(false, listOf(first.copy(title = "Kirtan")))
        assertEquals("Starting Kirtan.", english.announcement(0))
        assertEquals("The final practice, Kirtan, is complete.", english.announcement(1))
    }

    @Test(expected = IllegalArgumentException::class)
    fun invalidDurationIsRejected() {
        first.copy(seconds = -1)
    }

    @Test fun openStepsWaitAndSkipKeepsTheTimeTaken() {
        val open = CompositePlan(true, listOf(first, CompositePlan.Step("c", "Свадхьяя", 0, null, open = true), first))
        assertEquals(CompositePlan.Position(1, 60), open.position(10_000))
        assertTrue(open.announcement(1).contains("Дальше"))
        val skipped = open.skip(100)
        assertEquals(40, skipped.steps[1].seconds)
        assertEquals(CompositePlan.Position(2, 100), skipped.position(100))
        assertEquals(skipped.steps, CompositePlan.decode(skipped.encode()).steps)
    }
}
