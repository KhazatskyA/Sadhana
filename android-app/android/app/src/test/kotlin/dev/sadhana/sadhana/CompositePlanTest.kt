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

    @Test fun openStepsWaitForNextAndKeepTheTimeTaken() {
        val step = CompositePlan.Step("c", "Свадхьяя", 0, null, open = true)
        val open = CompositePlan(true, listOf(first, step, first))
        assertEquals(CompositePlan.Position(1, 60), open.position(10_000))
        assertEquals("Начинаем практику «Свадхьяя». Когда закончите, нажмите «Дальше».", open.announcement(1))
        val english = CompositePlan(false, listOf(step.copy(title = "Reading")))
        assertEquals("Starting Reading. Tap Next when finished.", english.announcement(0))
        val completed = open.advance(100, 1)
        assertEquals(step.copy(seconds = 40, open = false), completed.steps[1])
        assertEquals(CompositePlan.Position(2, 100), completed.position(100))
    }

    @Test fun immediateAndLaterTransitionsKeepTheClockAligned() {
        val next = plan.advance(0, 0).advance(75, 1)
        assertTrue(next.steps.none { it.skipped })
        assertEquals(listOf(0, 75, 60), next.steps.map { it.seconds })
        assertEquals(CompositePlan.Position(2, 75), next.position(75))
        val finished = next.advance(80, 2)
        assertEquals(CompositePlan.Position(3, 80), finished.position(80))
        assertEquals("Последняя практика «Киртан» завершена.", finished.announcement(3))
    }

    @Test fun timedStepsCanFinishEarlyWithoutBeingSkipped() {
        val early = plan.advance(12, 0)
        assertEquals(first.copy(seconds = 12), early.steps.first())
        assertEquals(CompositePlan.Position(1, 12), early.position(12))
        val next = early.advance(112, 1)
        assertEquals(second.copy(seconds = 100), next.steps[1])
        assertEquals(CompositePlan.Position(2, 112), next.position(112))
    }

    @Test fun lateTapDoesNotSkipFollowingStep() {
        assertEquals(plan, plan.advance(60, 0))
        assertEquals(plan, plan.advance(240, 2))
    }
}
