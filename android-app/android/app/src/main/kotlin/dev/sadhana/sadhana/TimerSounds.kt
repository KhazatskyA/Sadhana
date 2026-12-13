package dev.sadhana.sadhana

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.PowerManager
import android.util.Log
import java.nio.ByteBuffer
import java.nio.ByteOrder

internal enum class TimerSoundKind(val key: String) {
    FINISH("finish"),
    TICK("tick");

    val defaultSound: TimerSound
        get() = when (this) {
            FINISH -> TimerSound.GONG
            TICK -> TimerSound.SOFT_BELL
        }
}

/**
 * The bundled sounds (made in Magnific, see design-variants/03-sound-design:
 * take A of the practice-end sounds, take B of the ticks). Ids stay as they
 * were, so saved choices and alarms keep working.
 */
internal enum class TimerSound(val id: String, val kind: TimerSoundKind, val resource: Int) {
    SINGING_BOWL("singing_bowl", TimerSoundKind.FINISH, R.raw.finish_singing_bowl),
    BELL("bell", TimerSoundKind.FINISH, R.raw.finish_bell),
    BAMBOO("bamboo", TimerSoundKind.FINISH, R.raw.finish_bamboo),
    KALIMBA("kalimba", TimerSoundKind.FINISH, R.raw.finish_kalimba),
    GONG("gong", TimerSoundKind.FINISH, R.raw.finish_gong),
    MARIMBA("marimba", TimerSoundKind.TICK, R.raw.tick_marimba),
    RUSTLE("rustle", TimerSoundKind.TICK, R.raw.tick_rustle),
    WOOD("wood", TimerSoundKind.TICK, R.raw.tick_wood),
    GLASS("glass", TimerSoundKind.TICK, R.raw.tick_glass),
    SOFT_BELL("soft_bell", TimerSoundKind.TICK, R.raw.tick_soft_bell);

    fun tickSamples(context: Context): ShortArray {
        require(kind == TimerSoundKind.TICK)
        // The bundled ticks are mono, 16-bit PCM WAVs with a standard 44-byte header.
        val bytes = context.resources.openRawResource(resource).use { it.readBytes() }
        val wave = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        val pcmSize = bytes.size - 44
        check(pcmSize > 0 && pcmSize % Short.SIZE_BYTES == 0 &&
            wave.getShort(20).toInt() == 1 && wave.getShort(22).toInt() == 1 &&
            wave.getInt(24) == IntervalTickWave.SAMPLE_RATE &&
            wave.getShort(34).toInt() == 16 && wave.getInt(40) == pcmSize)
        wave.position(44)
        return ShortArray(pcmSize / Short.SIZE_BYTES).also { wave.asShortBuffer().get(it) }
    }

    companion object {
        // "_2" ids came from a build that offered two takes of each sound.
        fun find(id: String?): TimerSound? =
            entries.firstOrNull { it.id == id || "${it.id}_2" == id }
    }
}

internal class TimerSoundSettings(context: Context) {
    private val state = context.getSharedPreferences("timer_sounds", Context.MODE_PRIVATE)

    fun selected(kind: TimerSoundKind): TimerSound =
        TimerSound.find(state.getString(kind.key, null))?.takeIf { it.kind == kind }
            ?: kind.defaultSound

    fun save(sound: TimerSound) {
        state.edit().putString(sound.kind.key, sound.id).apply()
    }
}

internal class TimerSoundPlayback(private val context: Context) {
    private var player: MediaPlayer? = null

    fun play(sound: TimerSound, loop: Boolean = false, onFinished: () -> Unit = {}) {
        close()
        val usage = when (sound.kind) {
            TimerSoundKind.FINISH -> AudioAttributes.USAGE_ALARM
            TimerSoundKind.TICK -> AudioAttributes.USAGE_MEDIA
        }
        val attributes = AudioAttributes.Builder()
            .setUsage(usage)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val media = checkNotNull(MediaPlayer.create(context, sound.resource, attributes, 0))
        player = media
        val finish = {
            if (player === media) {
                close()
                onFinished()
            }
        }
        media.setOnCompletionListener { finish() }
        media.setOnErrorListener { _, what, extra ->
            Log.w("TimerSound", "Playback failed for ${sound.id}: $what ($extra)")
            finish()
            true
        }
        try {
            if (loop) {
                media.setWakeMode(context, PowerManager.PARTIAL_WAKE_LOCK)
                media.isLooping = true
            }
            media.start()
        } catch (error: RuntimeException) {
            close()
            throw error
        }
    }

    fun close() {
        val media = player
        player = null
        media?.release()
    }
}
