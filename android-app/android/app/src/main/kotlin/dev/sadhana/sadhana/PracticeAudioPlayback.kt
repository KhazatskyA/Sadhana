package dev.sadhana.sadhana

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.PowerManager

internal class PracticeAudioPlayback(
    context: Context,
    private val paths: List<String>,
    private val timerRunning: () -> Boolean,
    private val onError: (Exception) -> Unit
) {
    private val manager = context.getSystemService(AudioManager::class.java)
    private val attributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
        .build()
    // Keep the CPU awake through the gap between the end of one track and the next start.
    private val wakeLock = context.getSystemService(PowerManager::class.java)
        .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Sadhana:practiceAudio")
    private var player: MediaPlayer? = null
    private var prepared = false
    private var hasFocus = false
    private var canPlay = false
    private var volume = 1f
    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        updatePlayback(change)
    }
    private val focusRequest = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(attributes)
            .setWillPauseWhenDucked(true)
            .setOnAudioFocusChangeListener(focusListener)
            .build()
    } else null

    fun start() {
        openTrack(0)
    }

    @Suppress("WakelockTimeout")
    private fun keepAwake() {
        if (!wakeLock.isHeld) wakeLock.acquire()
    }

    private fun openTrack(index: Int) {
        if (!timerRunning()) return
        try {
            releasePlayer()
            if (!hasFocus || canPlay) keepAwake()
            val media = MediaPlayer()
            player = media
            media.setAudioAttributes(attributes)
            media.setOnErrorListener { failed, what, extra ->
                if (player === failed && timerRunning()) {
                    onError(IllegalStateException("MediaPlayer error $what ($extra)"))
                }
                true
            }
            media.setOnPreparedListener { ready ->
                if (player !== ready || !timerRunning()) return@setOnPreparedListener
                try {
                    prepared = true
                    ready.isLooping = paths.size == 1
                    if (!hasFocus) {
                        check(requestFocus()) { "Could not get audio focus" }
                        canPlay = true
                    }
                    if (canPlay) {
                        ready.setVolume(volume, volume)
                        ready.start()
                    }
                } catch (exception: RuntimeException) {
                    onError(exception)
                }
            }
            media.setOnCompletionListener { finished ->
                if (player === finished) openTrack((index + 1) % paths.size)
            }
            media.setDataSource(paths[index])
            media.prepareAsync()
        } catch (exception: Exception) {
            onError(exception)
        }
    }

    @Suppress("DEPRECATION")
    private fun requestFocus(): Boolean {
        val result = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.requestAudioFocus(checkNotNull(focusRequest))
        } else {
            manager.requestAudioFocus(focusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        }
        hasFocus = result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        return hasFocus
    }

    private fun updatePlayback(change: Int) {
        if (!timerRunning()) return
        val media = player ?: return
        try {
            when (change) {
                AudioManager.AUDIOFOCUS_GAIN -> {
                    canPlay = true
                    volume = 1f
                    keepAwake()
                    if (prepared) {
                        media.setVolume(volume, volume)
                        if (!media.isPlaying) media.start()
                    }
                }
                AudioManager.AUDIOFOCUS_LOSS, AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                    canPlay = false
                    if (prepared && media.isPlaying) media.pause()
                    if (wakeLock.isHeld) wakeLock.release()
                }
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                    volume = 0.2f
                    if (prepared) media.setVolume(volume, volume)
                }
            }
        } catch (exception: RuntimeException) {
            onError(exception)
        }
    }

    @Suppress("DEPRECATION")
    fun close() {
        releasePlayer()
        if (wakeLock.isHeld) wakeLock.release()
        if (!hasFocus) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.abandonAudioFocusRequest(checkNotNull(focusRequest))
        } else {
            manager.abandonAudioFocus(focusListener)
        }
        hasFocus = false
        canPlay = false
    }

    private fun releasePlayer() {
        player?.release()
        player = null
        prepared = false
    }
}
