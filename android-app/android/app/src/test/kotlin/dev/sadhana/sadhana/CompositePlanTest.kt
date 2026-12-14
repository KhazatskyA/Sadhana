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
        first.copy(seconds = 0)
    }
}
