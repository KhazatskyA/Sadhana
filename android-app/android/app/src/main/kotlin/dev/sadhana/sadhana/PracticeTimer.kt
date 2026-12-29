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
            "alarmId" to state.getString("alarmId", null),
            "practiceId" to requireNotNull(state.getString("practiceId", null)),
            "elapsed" to elapsed(),
            "wakeSeconds" to wakeSeconds(),
            "announced" to state.getBoolean("announced", false),
            "paused" to paused(),
            "startedWall" to state.getLong("startedWall", 0L),
            "steps" to plan()?.steps?.map {
                mapOf("seconds" to it.seconds, "open" to it.open, "skipped" to it.skipped,
                    "intervalSeconds" to it.interval)
            }
        )
    }

    fun plan() = state.getString("plan", null)?.let(CompositePlan::decode)

    fun paused() = state.contains(PAUSED)

    /** Stops the clock: [elapsed] stays where it is until [resume]. */
    fun pause() {
        checkNotNull(startedAt()) { "No running timer" }
        if (!paused()) check(state.edit().putLong(PAUSED, now()).commit())
    }

    /** Moves the start forward by the pause, so every deadline moves with it. */
    fun resume(): Long {
        val start = checkNotNull(startedAt()) { "No running timer" }
        val pausedAt = state.getLong(PAUSED, -1L)
        if (pausedAt < 0) return start
        val moved = start + (now() - pausedAt).coerceAtLeast(0)
        check(state.edit().remove(PAUSED).putLong("startedAt", moved).commit())
        return moved
    }

    fun advance(expectedIndex: Int): Boolean {
        val plan = checkNotNull(plan()) { "No plan" }
        val updated = plan.advance(elapsed(), expectedIndex)
        if (updated === plan) return false
        check(state.edit().putString("plan", updated.encode()).commit())
        return true
    }

    fun announcedStep() = state.getInt("announcedStep", -1)

    fun markAnnounced(start: Long, index: Int, isFinal: Boolean) {
        if (startedAt() == start) {
            state.edit().putInt("announcedStep", index).putBoolean("announced", isFinal).apply()
        }
    }

    fun start(practiceId: String, startedAt: Long, wakeSeconds: Long? = null,
              plan: CompositePlan? = null, alarmId: String? = null) {
        check(session() == null)
        check(state.edit()
            .putString("practiceId", practiceId)
            .putString("alarmId", alarmId)
            .putString("plan", plan?.encode())
            .putLong("startedAt", startedAt)
            .putLong("startedWall", System.currentTimeMillis())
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
        val until = if (paused()) state.getLong(PAUSED, now()) else now()
        return ((until - state.getLong("startedAt", 0L)) / 1_000)
            .coerceAtLeast(0)
    }

    fun clear() {
        check(state.edit().clear().commit())
    }

    private companion object {
        const val WAKE = "wakeSeconds"
        const val PAUSED = "pausedAt"
    }
}
