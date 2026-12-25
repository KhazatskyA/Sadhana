package dev.sadhana.sadhana

import android.content.Context
import android.media.AudioAttributes
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import android.widget.Toast

/** Play the user's finish sound first. A missing voice must never stall the timer. */
internal class PracticeAnnouncement(private val context: Context) {
    private val handler = Handler(Looper.getMainLooper())
    private val bell = TimerSoundPlayback(context)
    private val lock = context.getSystemService(PowerManager::class.java)
        .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Sadhana:announcement")
    private var speech: TextToSpeech? = null
    private var finished: (() -> Unit)? = null

    fun play(plan: CompositePlan, index: Int, onDone: () -> Unit) {
        close()
        finished = onDone
        lock.acquire(16_000L)
        handler.postDelayed({ complete() }, 15_000L)
        val speak = { speak(plan.russian, plan.announcement(index)) }
        if (index == 0) return speak()
        try {
            bell.play(TimerSoundSettings(context).selected(TimerSoundKind.FINISH), onFinished = speak)
        } catch (error: RuntimeException) {
            Log.w(TAG, "Cannot play finish sound", error)
            speak()
        }
    }

    fun preview(russian: Boolean) {
        close()
        finished = {}
        handler.postDelayed({ complete() }, 15_000L)
        speak(russian, if (russian) "Начинаем практику." else "Starting the practice.")
    }

    private fun speak(russian: Boolean, message: String) {
        if (finished == null) return
        val settings = TimerSoundSettings(context)
        val volume = settings.gain(SoundLevel.VOICE)
        if (volume == 0f) return complete()
        try {
            speech = TextToSpeech(context) { status ->
                handler.post {
                    val engine = speech ?: return@post
                    try {
                        val selected = settings.voice(russian)
                        val voices = if (status == TextToSpeech.SUCCESS) offlineVoices(engine, russian)
                            else emptyList()
                        val ordered = voices.sortedByDescending { it.name == selected }
                        if (ordered.none { engine.setVoice(it) == TextToSpeech.SUCCESS }) {
                            unavailable(russian)
                            return@post
                        }
                        engine.setAudioAttributes(AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                        engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                            override fun onStart(id: String) = Unit
                            override fun onDone(id: String) { handler.post { complete() } }
                            @Deprecated("Android TTS callback")
                            override fun onError(id: String) { handler.post { unavailable(russian) } }
                        })
                        val params = Bundle().apply { putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, volume) }
                        if (engine.speak(message, TextToSpeech.QUEUE_FLUSH, params, "step") == TextToSpeech.ERROR) {
                            unavailable(russian)
                        }
                    } catch (error: RuntimeException) {
                        Log.w(TAG, "Speech playback failed", error)
                        unavailable(russian)
                    }
                }
            }
        } catch (error: RuntimeException) {
            Log.w(TAG, "Speech initialization failed", error)
            unavailable(russian)
        }
    }

    private fun unavailable(russian: Boolean) {
        if (finished == null) return
        val message = if (russian) "Для озвучивания установите русский офлайн-голос в настройках синтеза речи Android."
            else "Install an offline English voice in Android text-to-speech settings for announcements."
        Toast.makeText(context, message, Toast.LENGTH_LONG).show()
        complete()
    }

    private fun complete() {
        val callback = finished ?: return
        close()
        callback()
    }

    fun close() {
        finished = null
        handler.removeCallbacksAndMessages(null)
        bell.close()
        speech?.stop()
        speech?.shutdown()
        speech = null
        if (lock.isHeld) lock.release()
    }

    companion object { private const val TAG = "PracticeAnnouncement" }
}
