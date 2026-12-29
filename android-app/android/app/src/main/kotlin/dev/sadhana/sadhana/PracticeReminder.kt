package dev.sadhana.sadhana

import org.json.JSONObject

/** A repeating cue for one practice. The first cue is one interval after enabling it. */
internal data class PracticeReminder(
    val practiceId: String,
    val minutes: Int,
    val sound: TimerSound,
    val startedAt: Long
) {
    init {
        require(practiceId.isNotBlank() && minutes in 1..300 && startedAt >= 0)
    }

    // Keep the cadence through late delivery, a reboot or a rescheduled daily alarm.
    // Zero retains the user's choices while the reminder is off.
    fun nextAfter(now: Long): Long? {
        if (startedAt == 0L) return null
        val period = minutes * 60_000L
        return now + period - Math.floorMod(now - startedAt, period)
    }

    fun toMap() = mapOf(
        "practiceId" to practiceId, "minutes" to minutes,
        "sound" to sound.id, "startedAt" to startedAt
    )

    companion object {
        const val PREFIX = "practice_reminder:"

        fun read(id: String, value: String): PracticeReminder? = runCatching {
            val row = JSONObject(value)
            PracticeReminder(id, row.getInt("minutes"),
                requireNotNull(TimerSound.find(row.getString("sound"))), row.getLong("startedAt"))
        }.getOrNull()
    }
}
