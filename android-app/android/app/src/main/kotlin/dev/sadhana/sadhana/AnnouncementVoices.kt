package dev.sadhana.sadhana

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.Voice
import android.util.Log
import java.util.Locale

// Android has no standard gender field. Recognize explicit engine labels and
// known offline Google voices (RT-Voice Android voice list, pp. 43–46).
private val maleIds = setOf(
    "ru-ru-x-rud-local", "ru-ru-x-ruf-local",
    "en-us-x-iol-local", "en-us-x-iom-local", "en-us-x-tpd-local",
    "en-gb-x-gbb-local", "en-gb-x-gbd-local", "en-gb-x-rjs-local",
    "en-in-x-end-local", "en-in-x-ene-local", "en-au-x-aub-local", "en-au-x-aud-local"
)
private val maleLabel = Regex("""(?:^|[^\p{L}])(male|мужской)(?:$|[^\p{L}])""", RegexOption.IGNORE_CASE)

internal fun isMaleVoice(name: String, features: Set<String>): Boolean =
    name.lowercase() in maleIds || maleLabel.containsMatchIn(name) || features.any(maleLabel::containsMatchIn)

internal fun offlineVoices(engine: TextToSpeech, russian: Boolean): List<Voice> {
    val locale = if (russian) Locale.forLanguageTag("ru-RU") else Locale.US
    val current = if (engine.setLanguage(locale) >= 0) engine.voice else null
    return (engine.voices.orEmpty() + listOfNotNull(current))
        .filter {
            it.locale.language == locale.language && !it.isNetworkConnectionRequired &&
                TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features.orEmpty()
        }
        .distinctBy { it.name }
        .sortedWith(compareByDescending<Voice> { isMaleVoice(it.name, it.features.orEmpty()) }
            .thenByDescending { it.locale.country == locale.country }
            .thenByDescending { it.name == current?.name }
            .thenByDescending { it.quality }
            .thenBy { it.name })
}

// Discovery is independent of playback. A slow or absent engine must not
// prevent the user from changing any of the sound levels.
internal fun listVoices(context: Context, russian: Boolean, reply: (List<Map<String, Any>>) -> Unit) {
    val handler = Handler(Looper.getMainLooper())
    var speech: TextToSpeech? = null
    fun finish(voices: List<Voice>) {
        handler.removeCallbacksAndMessages(null)
        speech?.shutdown()
        speech = null
        reply(voices.map { mapOf("name" to it.name, "male" to isMaleVoice(it.name, it.features.orEmpty())) })
    }
    handler.postDelayed({ finish(emptyList()) }, 5000)
    try {
        speech = TextToSpeech(context) { status ->
            handler.post {
                val engine = speech ?: return@post
                val voices = try {
                    if (status == TextToSpeech.SUCCESS) offlineVoices(engine, russian) else emptyList()
                } catch (error: RuntimeException) {
                    Log.w("AnnouncementVoices", "Cannot list voices", error)
                    emptyList()
                }
                finish(voices)
            }
        }
    } catch (error: RuntimeException) {
        Log.w("AnnouncementVoices", "Cannot initialize speech", error)
        finish(emptyList())
    }
}
