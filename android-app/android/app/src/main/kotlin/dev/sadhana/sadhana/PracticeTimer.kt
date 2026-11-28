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

    fun session(): Map<String, Any>? {
        if (startedAt() == null) return null
        return mapOf(
            "practiceId" to requireNotNull(state.getString("practiceId", null)),
            "elapsed" to elapsed()
        )
    }

    fun start(practiceId: String, startedAt: Long) {
        check(session() == null)
        check(state.edit()
            .putString("practiceId", practiceId)
            .putLong("startedAt", startedAt)
            .putInt("boot", bootCount())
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
}
