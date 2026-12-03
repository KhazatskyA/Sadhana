package dev.sadhana.sadhana

import android.content.Context
import android.media.MediaPlayer
import android.net.Uri
import android.provider.OpenableColumns
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Local audio belongs to the device and is independent of diary backup and restore. */
internal class PracticeAudio(private val context: Context) {
    private val directory = File(context.filesDir, "practice_audio")
    private val settings = context.getSharedPreferences("practice_audio", Context.MODE_PRIVATE)

    private data class Track(val name: String, val file: String)

    fun names(): Map<String, List<String>> {
        val selections = settings.all.mapValues { (_, value) -> readTracks(value as String) }
        // A terminated import can leave a copy before its selection is committed.
        val selectedFiles = selections.values.flatten().map { it.file }.toSet()
        directory.listFiles()?.forEach { if (it.name !in selectedFiles) it.delete() }
        return selections.mapValues { (_, tracks) -> tracks.map { it.name } }
    }

    fun paths(practiceId: String): List<String> =
        tracks(practiceId).map { File(directory, it.file).absolutePath }

    fun add(practiceId: String, uris: List<Uri>): List<String> {
        val previous = tracks(practiceId)
        check(directory.isDirectory || directory.mkdirs())
        val copies = mutableListOf<File>()
        try {
            val added = uris.map { uri ->
                val copy = File.createTempFile("audio-", ".media", directory)
                copies.add(copy)
                importTrack(uri, copy)
            }
            val selection = previous + added
            setSelection(practiceId, selection)
            return selection.map { it.name }
        } catch (exception: Exception) {
            copies.forEach { it.delete() }
            throw exception
        }
    }

    fun remove(practiceId: String, index: Int): List<String> {
        val selection = tracks(practiceId).toMutableList()
        val removed = selection.removeAt(index)
        setSelection(practiceId, selection)
        File(directory, removed.file).delete()
        return selection.map { it.name }
    }

    private fun importTrack(uri: Uri, copy: File): Track {
        val resolver = context.contentResolver
        val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
            ?.takeIf { it.isNotBlank() } ?: "Audio"
        checkNotNull(resolver.openInputStream(uri)).use { input ->
            copy.outputStream().use { output ->
                input.copyTo(output)
                output.fd.sync()
            }
        }
        val player = MediaPlayer()
        try {
            player.setDataSource(copy.absolutePath)
            player.prepare()
            require(player.trackInfo.any { it.trackType == MediaPlayer.TrackInfo.MEDIA_TRACK_TYPE_AUDIO })
        } finally {
            player.release()
        }
        return Track(name, copy.name)
    }

    private fun tracks(practiceId: String): List<Track> =
        settings.getString(practiceId, null)?.let(::readTracks).orEmpty()

    private fun readTracks(value: String): List<Track> {
        if (value.startsWith("{")) {
            return listOf(readTrack(JSONObject(value)))
        }
        val selection = JSONArray(value)
        return List(selection.length()) { readTrack(selection.getJSONObject(it)) }
    }

    private fun readTrack(item: JSONObject): Track =
        Track(item.getString("name"), item.getString("file"))

    private fun setSelection(practiceId: String, tracks: List<Track>) {
        val selection = tracks.takeIf { it.isNotEmpty() }?.let {
            JSONArray().apply {
                for (track in tracks) put(JSONObject().put("name", track.name).put("file", track.file))
            }.toString()
        }
        val previous = settings.getString(practiceId, null)
        if (!settings.edit().putString(practiceId, selection).commit()) {
            settings.edit().putString(practiceId, previous).apply()
            error("Could not save practice audio selection")
        }
    }
}
