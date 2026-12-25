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
        assertTrue(open.announcement(1).contains("Выполнено"))
        val completed = open.advance(100, 1, skipped = false)
        assertEquals(false, completed.steps[1].skipped)
        assertEquals(CompositePlan.Position(2, 100), completed.position(100))
        val skipped = open.advance(100, 1, skipped = true)
        assertTrue(skipped.steps[1].skipped)
        assertEquals(40, skipped.steps[1].seconds)
        assertEquals(CompositePlan.Position(2, 100), skipped.position(100))
    }

    @Test fun skipsArePerOccurrenceAndKeepTheClockAligned() {
        val skipped = plan.advance(0, 0, skipped = true).advance(75, 1, skipped = true)
        assertEquals(listOf(true, true, false), skipped.steps.map { it.skipped })
        assertEquals(listOf(0, 75, 60), skipped.steps.map { it.seconds })
        assertEquals(CompositePlan.Position(2, 75), skipped.position(75))
        val finished = skipped.advance(80, 2, skipped = true)
        assertEquals(CompositePlan.Position(3, 80), finished.position(80))
        assertEquals("Занятие завершено.", finished.announcement(3))
    }

    @Test fun timedStepsCanFinishEarlyWithoutBeingSkipped() {
        val early = plan.advance(12, 0, skipped = false)
        assertEquals(first.copy(seconds = 12), early.steps.first())
        assertEquals(CompositePlan.Position(1, 12), early.position(12))
        val next = early.advance(112, 1, skipped = false)
        assertEquals(second.copy(seconds = 100), next.steps[1])
        assertEquals(CompositePlan.Position(2, 112), next.position(112))
    }

    @Test fun lateTapDoesNotSkipFollowingStep() {
        assertEquals(plan, plan.advance(60, 0, skipped = false))
        assertEquals(plan, plan.advance(60, 0, skipped = true))
        assertEquals(plan, plan.advance(240, 2, skipped = true))
    }
}
