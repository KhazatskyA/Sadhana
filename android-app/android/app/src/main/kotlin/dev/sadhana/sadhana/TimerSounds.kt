package dev.sadhana.sadhana

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaDataSource
import android.media.MediaPlayer
import android.os.PowerManager
import android.util.Log
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.roundToInt

internal enum class SoundLevel(val key: String, val defaultPercent: Int, val maximum: Int = 100) {
    FINISH("finish", 100),
    ALARM("alarm", 200, 200),
    TICK("tick", 67),
    VOICE("voice", 100)
}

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
 * The bundled sounds, made in Magnific. Ids stay as they were, so saved
 * choices and alarms keep working.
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

    fun percent(level: SoundLevel): Int =
        state.getInt("volume_${level.key}", level.defaultPercent).coerceIn(0, level.maximum)

    fun gain(level: SoundLevel) = percent(level) / 100f

    fun saveVolume(level: SoundLevel, percent: Int) {
        require(percent in 0..level.maximum)
        state.edit().putInt("volume_${level.key}", percent).apply()
    }

    fun voice(russian: Boolean): String? = state.getString(voiceKey(russian), null)

    fun saveVoice(russian: Boolean, name: String?) {
        state.edit().putString(voiceKey(russian), name).apply()
    }

    private fun voiceKey(russian: Boolean) = if (russian) "voice_ru" else "voice_en"

    fun save(sound: TimerSound) {
        state.edit().putString(sound.kind.key, sound.id).apply()
    }
}

internal class TimerSoundPlayback(private val context: Context) {
    private var player: MediaPlayer? = null

    fun play(
        sound: TimerSound,
        loop: Boolean = false,
        alarm: Boolean = false,
        onFinished: () -> Unit = {}
    ) {
        close()
        val level = when {
            alarm -> SoundLevel.ALARM
            sound.kind == TimerSoundKind.TICK -> SoundLevel.TICK
            else -> SoundLevel.FINISH
        }
        val gain = TimerSoundSettings(context).gain(level)
        if (gain == 0f && !loop) return onFinished()
        val usage = when (sound.kind) {
            TimerSoundKind.FINISH -> AudioAttributes.USAGE_ALARM
            TimerSoundKind.TICK -> AudioAttributes.USAGE_MEDIA
        }
        val attributes = AudioAttributes.Builder()
            .setUsage(usage)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val media = if (gain > 1f) amplifiedPlayer(sound, attributes, gain) else null
        val output = media ?: checkNotNull(MediaPlayer.create(context, sound.resource, attributes, 0))
        player = output
        val finish = {
            if (player === output) {
                close()
                onFinished()
            }
        }
        output.setOnCompletionListener { finish() }
        output.setOnErrorListener { _, what, extra ->
            Log.w("TimerSound", "Playback failed for ${sound.id}: $what ($extra)")
            finish()
            true
        }
        try {
            val volume = gain.coerceAtMost(1f)
            output.setVolume(volume, volume)
            if (loop) {
                output.setWakeMode(context, PowerManager.PARTIAL_WAKE_LOCK)
                output.isLooping = true
            }
            output.start()
        } catch (error: RuntimeException) {
            close()
            throw error
        }
    }

    private fun amplifiedPlayer(sound: TimerSound, attributes: AudioAttributes, gain: Float): MediaPlayer? {
        val media = MediaPlayer()
        try {
            val bytes = context.resources.openRawResource(sound.resource).use { it.readBytes() }
            amplifyWave(bytes, gain)
            media.setAudioAttributes(attributes)
            media.setDataSource(object : MediaDataSource() {
                override fun getSize() = bytes.size.toLong()
                override fun close() = Unit
                override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
                    if (size == 0) return 0
                    if (position < 0 || position >= bytes.size) return -1
                    val start = position.toInt()
                    val count = minOf(size, bytes.size - start)
                    bytes.copyInto(buffer, offset, start, start + count)
                    return count
                }
            })
            media.prepare()
            return media
        } catch (error: Exception) {
            media.release()
            Log.w("TimerSound", "Cannot amplify alarm, using the original recording", error)
            return null
        }
    }

    fun close() {
        val media = player
        player = null
        media?.release()
    }
}

// Bundled alarm sounds have a 44-byte WAV header and signed 16-bit PCM.
// Leave quiet samples linear and compress peaks smoothly above 80% of full scale.
internal fun amplifyWave(bytes: ByteArray, gain: Float) {
    val wave = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
    require(wave.getShort(20).toInt() == 1 && wave.getShort(34).toInt() == 16 &&
        wave.getInt(40) == bytes.size - 44)
    val knee = Short.MAX_VALUE * 0.8f
    val headroom = Short.MAX_VALUE - knee
    for (offset in 44 until bytes.size step 2) {
        val sample = wave.getShort(offset) * gain
        val excess = abs(sample) - knee
        val limited = if (excess <= 0) sample else {
            val peak = knee + headroom * excess / (headroom + excess)
            if (sample < 0) -peak else peak
        }
        wave.putShort(offset, limited.roundToInt().toShort())
    }
}
