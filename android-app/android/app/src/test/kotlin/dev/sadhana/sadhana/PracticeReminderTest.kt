package dev.sadhana.sadhana

import org.junit.Assert.*
import org.junit.Test

class PracticeReminderTest {
    @Test fun rangeAndFirstDeadline() {
        for (sound in TimerSound.entries) {
            val cue = PracticeReminder("reading", 1, sound, 1000)
            assertEquals(61_000L, cue.nextAfter(1000))
            assertEquals(18_001_000L, cue.copy(minutes = 300).nextAfter(1000))
            assertThrows(IllegalArgumentException::class.java) { cue.copy(minutes = 0) }
            assertThrows(IllegalArgumentException::class.java) { cue.copy(minutes = 301) }
        }
    }

    @Test fun lateDeliveryKeepsPhaseAndSkipsMissedCues() {
        val cue = PracticeReminder("reading", 1, TimerSound.GLASS, 1000)
        assertEquals(61_000L, cue.nextAfter(60_999))
        assertEquals(121_000L, cue.nextAfter(61_000))
        assertEquals(241_000L, cue.nextAfter(184_567))
        assertNull(cue.copy(startedAt = 0).nextAfter(250_000))
    }
}
