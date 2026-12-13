package dev.sadhana.sadhana

import android.content.Context
import android.media.AudioAttributes
import android.media.SoundPool

/**
 * Short interface sounds (a tap, a pencil check, a crumple) from a SoundPool,
 * so they start without delay. They play as sonification, so the phone's
 * silent mode and system volume apply. The user can switch them off.
 */
internal class UiSounds(context: Context) {
    private val state = context.getSharedPreferences("timer_sounds", Context.MODE_PRIVATE)
    private val pool = SoundPool.Builder()
        .setMaxStreams(4)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
        )
        .build()
    private val loaded = mutableSetOf<Int>()
    private val ids: Map<String, Int>

    var enabled: Boolean = state.getBoolean(KEY, true)
        set(value) {
            field = value
            state.edit().putBoolean(KEY, value).apply()
        }

    init {
        pool.setOnLoadCompleteListener { _, id, status -> if (status == 0) loaded += id }
        ids = SOUNDS.mapValues { (_, resource) -> pool.load(context, resource, 1) }
    }

    fun play(name: String) {
        val id = requireNotNull(ids[name]) { "Unknown interface sound $name" }
        val volume = VOLUMES.getValue(name)
        if (enabled && id in loaded) pool.play(id, volume, volume, 0, 0, 1f)
    }

    fun release() = pool.release()

    private companion object {
        const val KEY = "ui_sounds"
        val SOUNDS = mapOf(
            "tap" to R.raw.ui_tap,
            "check" to R.raw.ui_check,
            "save" to R.raw.ui_save,
            "delete" to R.raw.ui_delete,
            "start" to R.raw.ui_start,
            "error" to R.raw.ui_error,
        )

        /**
         * Playback volume of each sound, 0..1. Taps come with every touch, so
         * they are barely there; the rest mark a finished action and may be
         * heard, still well under the timer.
         */
        val VOLUMES = mapOf(
            "tap" to 0.1f,
            "check" to 0.2f,
            "save" to 0.2f,
            "delete" to 0.2f,
            "start" to 0.3f,
            "error" to 0.25f,
        )
    }
}
