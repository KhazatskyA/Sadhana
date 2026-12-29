package dev.sadhana.sadhana

import android.net.Uri
import java.security.SecureRandom
import java.util.UUID
import org.json.JSONObject

internal const val DEFAULT_SET = "default"
internal const val SCHEDULE_SET = "schedule"
internal const val SET_PREFIX = "practice_set:"
internal const val SET_UID_PREFIX = "practice_set_uid:"
internal val setUidPattern = Regex("[0-9a-f]{48}")

// Allocate once, including for built-in and legacy sets with no stored UID.
internal fun DiaryDatabase.setUid(id: String): String {
    val key = "$SET_UID_PREFIX$id"
    setting(key)?.let { return it }
    val bytes = ByteArray(24)
    SecureRandom().nextBytes(bytes)
    return bytes.joinToString("") { "%02x".format(it) }.also { setSetting(key, it) }
}

internal class ScheduledMemberException : IllegalStateException()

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
// A download creates a separate local copy. Refresh matches by wire ID within
// that copy only, so renamed practices retain entries, settings and alarms.
internal fun DiaryDatabase.saveSet(
    id: String?, document: String, uid: String? = null,
    current: List<Map<String, Any?>>? = null
): String {
    val data = JSONObject(document)
    val setId = id ?: UUID.randomUUID().toString()
    val items = data.optJSONArray("practices")
    val refresh = id != null && items != null
    require(refresh == (current != null))
    require(id == null || id == DEFAULT_SET || setting("$SET_PREFIX$id") != null)
    require(uid == null || setUidPattern.matches(uid))
    require(!refresh || uid != null && uid == setting("$SET_UID_PREFIX$setId"))
    data.remove("practices")
    val metadata = requireNotNull(readSet(setId, data.toString()))
    val db = writableDatabase
    db.beginTransaction()
    try {
        if (id == null && uid != null) setSetting("$SET_UID_PREFIX$setId", uid)
        else setUid(setId)
        setSetting("$SET_PREFIX$setId", JSONObject(metadata).toString())
        if (items != null) {
            val indices = 0 until items.length()
            val old = current.orEmpty().associateBy { it["remoteId"] as String }
            require(old.size == current.orEmpty().size && old.values.all { it["setId"] == setId })
            val ids = indices.associate {
                val remote = items.getJSONObject(it).getString("id")
                remote to (old[remote]?.get("id") as String? ?: "custom_${UUID.randomUUID()}")
            }
            require(ids.size == items.length())
            val unavailable = mutableSetOf<String>()
            for ((remote, practice) in old) {
                if (remote in ids || practice["archived"] == true) continue
                val key = practice["id"] as String
                unavailable.add(key)
                val archived = JSONObject(practice).put("archived", true)
                archived.remove("id")
                if (archived.optJSONArray("steps")?.length() == 0) archived.remove("steps")
                requireNotNull(readPractice(key, archived.toString()))
                setSetting("practice:$key", archived.toString())
                removeReminder(key)
                setActive(key, false)
            }
            for (index in indices) {
                val item = items.getJSONObject(index)
                val remote = item.getString("id")
                val practiceId = ids.getValue(remote)
                item.remove("id")
                item.put("setId", setId).put("archived", false).put("remoteId", remote)
                val steps = item.optJSONArray("steps")
                if (steps == null || steps.length() == 0) item.remove("steps")
                else {
                    unavailable.add(practiceId)
                    for (i in 0 until steps.length()) {
                        val step = steps.getJSONObject(i)
                        step.put("practiceId", ids.getValue(step.getString("practiceId")))
                    }
                }
                val value = item.toString()
                requireNotNull(readPractice(practiceId, value))
                setSetting("practice:$practiceId", value)
            }
            if (refresh) {
                if (practiceOverrides().any {
                    it["archived"] != true && it["setId"] == SCHEDULE_SET &&
                        it.memberIds().any(unavailable::contains)
                }) throw ScheduledMemberException()
                regularitySchedule()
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
            removeReminder(key)
            setActive(key, false)
        }
        db.delete("settings", "key IN (?, ?)", arrayOf("$SET_PREFIX$id", "$SET_UID_PREFIX$id"))
        regularitySchedule()
        db.setTransactionSuccessful()
    } finally {
        db.endTransaction()
    }
}
