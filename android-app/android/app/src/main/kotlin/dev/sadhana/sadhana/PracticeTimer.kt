package dev.sadhana.sadhana

import android.content.Context
import android.os.SystemClock
import android.provider.Settings

/** The session outlives Activity/engine recreation; only an explicit finish clears it. */
internal class PracticeTimer(
    context: Context,
    private val now: () -> Long = { SystemClock.elapsedRealtime() },
    private val bootCount: () -> Int = {
        Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, -1)
    },
    stateName: String = "practice_timer"
) {
    private val state = context.getSharedPreferences(stateName, Context.MODE_PRIVATE)

    fun startedAt(): Long? {
        val start = state.getLong("startedAt", -1L)
        if (start < 0) return null
        // elapsedRealtime resets at reboot. Never compare timestamps from different boots.
        if (state.getInt("boot", -1) != bootCount() || now() < start) {
            clear()
            return null
        }
        return start
    }

    fun session(): Map<String, Any?>? {
        if (startedAt() == null) return null
        return mapOf(
            "practiceId" to requireNotNull(state.getString("practiceId", null)),
            "elapsed" to elapsed(),
            "wakeSeconds" to wakeSeconds(),
            "announced" to state.getBoolean("announced", false)
        )
    }

    fun plan() = state.getString("plan", null)?.let(CompositePlan::decode)

    fun announcedStep() = state.getInt("announcedStep", -1)

    fun markAnnounced(start: Long, index: Int, isFinal: Boolean) {
        if (startedAt() == start) {
            state.edit().putInt("announcedStep", index).putBoolean("announced", isFinal).apply()
        }
    }

    fun start(practiceId: String, startedAt: Long, wakeSeconds: Long? = null, plan: CompositePlan? = null) {
        check(session() == null)
        check(state.edit()
            .putString("practiceId", practiceId)
            .putString("plan", plan?.encode())
            .putLong("startedAt", startedAt)
            .putInt("boot", bootCount())
            .apply { if (wakeSeconds != null) putLong(WAKE, wakeSeconds) }
            .commit())
    }

    /**
     * Seconds from the start at which the wake-up alarm rings, if it is set:
     * the end of the countdown on the dial.
     */
    fun wakeSeconds(): Long? = state.getLong(WAKE, 0L).takeIf { it > 0 }

    fun setWakeSeconds(seconds: Long?) {
        check(state.contains("startedAt")) { "No running timer" }
        check(state.edit()
            .apply { if (seconds == null) remove(WAKE) else putLong(WAKE, seconds) }
            .commit())
    }

    fun elapsed(): Long {
        check(state.contains("startedAt")) { "No running timer" }
        // Includes deep sleep; independent of callbacks, wall clock and time zone changes.
        return ((now() - state.getLong("startedAt", 0L)) / 1_000)
            .coerceAtLeast(0)
    }

    fun clear() {
        check(state.edit().clear().commit())
    }

    private companion object {
        const val WAKE = "wakeSeconds"
    }
}
