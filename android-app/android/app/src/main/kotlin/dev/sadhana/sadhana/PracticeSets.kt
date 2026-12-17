package dev.sadhana.sadhana

import android.net.Uri
import java.util.UUID
import org.json.JSONObject

internal const val DEFAULT_SET = "default"
internal const val SCHEDULE_SET = "schedule"
internal const val SET_PREFIX = "practice_set:"

internal fun readSet(id: String, value: String): Map<String, String>? = runCatching {
    val data = JSONObject(value)
    val name = data.getString("name").trim()
    val description = data.optString("description").trim()
    val url = data.optString("url").trim()
    require(id.isNotBlank() && name.length in 1..200 && description.length <= 4000)
    if (url.isNotEmpty()) {
        val uri = Uri.parse(url)
        require(url.length <= 2048 && url.none { it.isWhitespace() } &&
            uri.scheme in listOf("http", "https") && !uri.host.isNullOrBlank() && uri.userInfo == null)
    }
    mapOf("id" to id, "name" to name, "description" to description, "url" to url)
}.getOrNull()

// Set metadata shares the existing backup/restore path with practice definitions.
// Always allocate fresh IDs for imports, even when re-importing the same document.
internal fun DiaryDatabase.saveSet(id: String?, document: String): String {
    val data = JSONObject(document)
    val setId = id ?: UUID.randomUUID().toString()
    val items = data.optJSONArray("practices")
    require(id == null || items == null)
    require(id == null || id == DEFAULT_SET || setting("$SET_PREFIX$id") != null)
    data.remove("practices")
    val metadata = requireNotNull(readSet(setId, data.toString()))
    val db = writableDatabase
    db.beginTransaction()
    try {
        setSetting("$SET_PREFIX$setId", JSONObject(metadata).toString())
        if (items != null) {
            val indices = 0 until items.length()
            val ids = indices.associate { items.getJSONObject(it).getString("id") to "custom_${UUID.randomUUID()}" }
            require(ids.size == items.length())
            for (index in indices) {
                val item = items.getJSONObject(index)
                val practiceId = ids.getValue(item.getString("id"))
                item.remove("id")
                item.put("setId", setId).put("archived", false)
                val steps = item.optJSONArray("steps")
                if (steps == null || steps.length() == 0) item.remove("steps")
                else for (i in 0 until steps.length()) {
                    val step = steps.getJSONObject(i)
                    step.put("practiceId", ids.getValue(step.getString("practiceId")))
                }
                val value = item.toString()
                requireNotNull(readPractice(practiceId, value))
                setSetting("practice:$practiceId", value)
            }
        }
        db.setTransactionSuccessful()
    } finally {
        db.endTransaction()
    }
    return setId
}

internal fun DiaryDatabase.archiveSet(id: String) {
    require(id != DEFAULT_SET && setting("$SET_PREFIX$id") != null)
    val db = writableDatabase
    db.beginTransaction()
    try {
        val catalog = practiceOverrides()
        val members = catalog.filter { it["setId"] == id }
        val ids = members.map { it["id"] as String }.toSet()
        require(catalog.none {
            it["archived"] != true && it["setId"] == SCHEDULE_SET && it.memberIds().any(ids::contains)
        })
        for (practice in members) {
            val key = practice["id"] as String
            val value = JSONObject(requireNotNull(setting("practice:$key")))
            setSetting("practice:$key", value.put("archived", true).toString())
            setActive(key, false)
        }
        db.delete("settings", "key = ?", arrayOf("$SET_PREFIX$id"))
        regularitySchedule()
        db.setTransactionSuccessful()
    } finally {
        db.endTransaction()
    }
}
