package dev.sadhana.sadhana

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Process
import android.os.SystemClock
import android.util.Log
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock
import kotlin.math.PI
import kotlin.math.sin

/** One continuous media stream. The sample positions set the tick cadence. */
internal class IntervalTickAudio(
    private val startedAt: Long,
    private val intervalSeconds: Long,
    private val onFailure: (IntervalTickAudio, RuntimeException) -> Unit
) {
    private val lock = ReentrantLock()
    private var track: AudioTrack? = null
    @Volatile private var closed = false

    fun start() {
        Thread(::play, "Sadhana interval audio").start()
    }

    fun close() {
        lock.withLock {
            closed = true
            // Pause interrupts a blocking write. Release happens on the audio thread.
            track?.pause()
            track?.flush()
        }
    }

    private fun play() {
        try {
            Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
            val output = createTrack()
            try {
                val wave = lock.withLock {
                    if (closed) return
                    val elapsed = SystemClock.elapsedRealtime() - startedAt
                    val wave = IntervalTickWave(intervalSeconds, elapsed)
                    output.play()
                    track = output
                    wave
                }
                stream(output, wave)
            } finally {
                lock.withLock {
                    track = null
                    output.release()
                }
            }
        } catch (error: RuntimeException) {
            if (!closed) onFailure(this, error)
        }
    }

    private fun stream(output: AudioTrack, wave: IntervalTickWave) {
        val chunk = ShortArray(IntervalTickWave.CHUNK_FRAMES)
        val logTicks = Log.isLoggable(TAG, Log.DEBUG)
        var previousHead = 0
        var playedFrames = 0L
        var nextLoggedTick = wave.firstTickFrame
        while (!closed) {
            wave.fill(chunk)
            var offset = 0
            while (!closed && offset < chunk.size) {
                val written = output.write(chunk, offset, chunk.size - offset, AudioTrack.WRITE_BLOCKING)
                if (closed) return
                check(written > 0) { "AudioTrack write failed ($written)" }
                offset += written
            }
            if (logTicks && !closed) {
                val head = output.playbackHeadPosition
                // Android exposes an unsigned 32-bit frame count that wraps during long playback.
                playedFrames += (head - previousHead).toUInt().toLong()
                previousHead = head
                if (playedFrames > nextLoggedTick) {
                    Log.d(TAG, "Interval tick played at ${SystemClock.elapsedRealtime()}")
                    nextLoggedTick += wave.intervalFrames
                }
            }
        }
    }

    private fun createTrack(): AudioTrack {
        val sampleRate = IntervalTickWave.SAMPLE_RATE
        val encoding = AudioFormat.ENCODING_PCM_16BIT
        val channels = AudioFormat.CHANNEL_OUT_MONO
        val minimum = AudioTrack.getMinBufferSize(sampleRate, channels, encoding)
        check(minimum > 0) { "Interval audio format unavailable ($minimum)" }
        return AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                .build())
            .setAudioFormat(AudioFormat.Builder()
                .setEncoding(encoding)
                .setSampleRate(sampleRate)
                .setChannelMask(channels)
                .build())
            .setTransferMode(AudioTrack.MODE_STREAM)
            .setBufferSizeInBytes(maxOf(minimum, sampleRate * Short.SIZE_BYTES))
            .build()
    }

    companion object {
        const val TAG = "IntervalTimerService"
    }
}

internal class IntervalTickWave(intervalSeconds: Long, elapsedMillis: Long) {
    val intervalFrames = intervalSeconds * SAMPLE_RATE
    val firstTickFrame = intervalFrames - (elapsedMillis % (intervalSeconds * 1_000)) * (SAMPLE_RATE / 1_000)
    private var nextTick = firstTickFrame
    private var position = 0L

    // Chunks are shorter than the minimum one-second interval, so at most one tick overlaps each.
    fun fill(chunk: ShortArray) {
        chunk.fill(0)
        val end = position + chunk.size
        if (nextTick < end) {
            val from = maxOf(position, nextTick)
            val to = minOf(end, nextTick + pulse.size)
            pulse.copyInto(chunk, (from - position).toInt(), (from - nextTick).toInt(), (to - nextTick).toInt())
            if (to == nextTick + pulse.size) nextTick += intervalFrames
        }
        position = end
    }

    companion object {
        const val SAMPLE_RATE = 16_000
        const val CHUNK_FRAMES = SAMPLE_RATE / 10
        const val MAX_INTERVAL_SECONDS = Long.MAX_VALUE / (SAMPLE_RATE * 2)

        private const val PULSE_FRAMES = SAMPLE_RATE * 40 / 1_000
        private const val FADE_FRAMES = SAMPLE_RATE * 3 / 1_000
        private val pulse = ShortArray(PULSE_FRAMES) { frame ->
            val envelope = minOf(frame, PULSE_FRAMES - 1 - frame, FADE_FRAMES).toDouble() / FADE_FRAMES
            val time = frame.toDouble() / SAMPLE_RATE
            (6_000 * envelope * (sin(2 * PI * 400 * time) + sin(2 * PI * 1_200 * time))).toInt().toShort()
        }
    }
}
