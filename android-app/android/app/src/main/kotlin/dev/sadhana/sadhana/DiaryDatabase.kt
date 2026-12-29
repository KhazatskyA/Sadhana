package dev.sadhana.sadhana

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import io.flutter.plugin.common.MethodCall
import java.text.ParsePosition
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone
import java.util.UUID
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

internal class PastDayException : IllegalStateException()

internal class DiaryDatabase(context: Context, databaseName: String = "diary.db") :
    SQLiteOpenHelper(context, databaseName, null, 5) {

    companion object {
        private const val EDITABLE_ENTRY = "id = ? AND day IN (?, ?)"
        private var instance: DiaryDatabase? = null

        @Synchronized
        fun open(context: Context): DiaryDatabase = instance ?: DiaryDatabase(context.applicationContext)
            .also { instance = it }
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE active (id TEXT PRIMARY KEY NOT NULL)")
        db.execSQL("CREATE TABLE settings (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)")
        db.execSQL(
            """
            CREATE TABLE entries (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                practice_id TEXT NOT NULL,
                day TEXT NOT NULL,
                saved_at INTEGER NOT NULL,
                offset_minutes INTEGER NOT NULL,
                start_minute INTEGER CHECK(start_minute BETWEEN 0 AND 1439),
                rating INTEGER NOT NULL CHECK (rating BETWEEN 0 AND 9),
                duration_seconds INTEGER CHECK (duration_seconds >= 0),
                measured INTEGER NOT NULL CHECK (measured IN (0, 1)),
                distance_km REAL CHECK (distance_km >= 0),
                comment TEXT,
                quantity INTEGER CHECK (quantity >= 0),
                unit_label TEXT,
                composite_id TEXT,
                run_id TEXT,
                alarm_id TEXT,
                CHECK (measured = 0 OR duration_seconds IS NOT NULL)
            )
            """.trimIndent()
        )
        db.execSQL("CREATE INDEX entries_by_day ON entries(day, saved_at, id)")
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        if (oldVersion < 2) {
            db.execSQL("ALTER TABLE entries ADD COLUMN quantity INTEGER CHECK (quantity >= 0)")
            db.execSQL("ALTER TABLE entries ADD COLUMN unit_label TEXT")
        }
        if (oldVersion < 3) {
            db.execSQL("ALTER TABLE entries ADD COLUMN composite_id TEXT")
            db.execSQL("ALTER TABLE entries ADD COLUMN run_id TEXT")
        }
        if (oldVersion < 4) {
            db.execSQL("ALTER TABLE entries ADD COLUMN start_minute INTEGER CHECK(start_minute BETWEEN 0 AND 1439)")
        }
        if (oldVersion < 5) db.execSQL("ALTER TABLE entries ADD COLUMN alarm_id TEXT")
    }

    fun preferences(): Map<String, Any?> {
        val active = readableDatabase.rawQuery("SELECT id FROM active", null).use { cursor ->
            buildList { while (cursor.moveToNext()) add(cursor.getString(0)) }
        }
        val settings = settings()
        return mapOf(
            "active" to active,
            "reminders" to practiceReminders().map { it.toMap() },
            "language" to settings["language"],
            "timerFocus" to settings["timer_focus"],
            "lastPracticeSet" to settings["last_practice_set"],
            "theme" to settings["theme"],
            "interval" to (settings["interval"]?.toLongOrNull()
                ?.takeIf { it in 1..IntervalTickWave.MAX_INTERVAL_SECONDS } ?: 30L),
            "defaultSetUid" to setUid(DEFAULT_SET),
            "sets" to settings.entries.mapNotNull { (key, value) ->
                if (!key.startsWith(SET_PREFIX)) return@mapNotNull null
                val id = key.removePrefix(SET_PREFIX)
                readSet(id, value)?.plus("uid" to setUid(id))
            },
            "catalog" to settings.entries.mapNotNull { (key, value) ->
                if (key.startsWith("practice:")) readPractice(key.removePrefix("practice:"), value)
                else null
            },
            "formulas" to buildMap<String, Map<String, Any>> {
                for ((key, value) in settings) {
                    if (!key.startsWith("points_formula:")) continue
                    val formula = JSONObject(value)
                    put(key.removePrefix("points_formula:"), mapOf(
                        "source" to formula.getString("source"),
                        "coefficient" to formula.getDouble("coefficient")
                    ))
                }
            },
            "wakeMinutes" to buildMap {
                for ((key, value) in settings) {
                    if (!key.startsWith("wake_minutes:")) continue
                    value.toIntOrNull()?.takeIf { it > 0 }
                        ?.let { put(key.removePrefix("wake_minutes:"), it) }
                }
            },
            "timerSettings" to buildMap {
                for ((key, value) in settings) {
                    if (!key.startsWith("timer_settings:")) continue
                    val id = key.removePrefix("timer_settings:")
                    readTimerSettings(id, value)?.let { put(id, it) }
                }
            }
        )
    }

    fun setActive(id: String, active: Boolean) {
        if (active) {
            val values = ContentValues().apply { put("id", id) }
            writableDatabase.insertWithOnConflict("active", null, values, SQLiteDatabase.CONFLICT_IGNORE)
        } else {
            writableDatabase.delete("active", "id = ?", arrayOf(id))
        }
    }

    fun setSetting(key: String, value: String) {
        val values = ContentValues().apply {
            put("key", key)
            put("value", value)
        }
        writableDatabase.replaceOrThrow("settings", null, values)
    }

    fun setting(key: String): String? = readableDatabase.rawQuery(
        "SELECT value FROM settings WHERE key = ?", arrayOf(key)
    ).use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }

    private fun settings(prefix: String? = null): Map<String, String> = readableDatabase.query(
        "settings", arrayOf("key", "value"), prefix?.let { "key GLOB ?" },
        prefix?.let { arrayOf("$it*") }, null, null, null
    ).use { cursor ->
        buildMap { while (cursor.moveToNext()) put(cursor.getString(0), cursor.getString(1)) }
    }

    fun practiceOverrides() = settings("practice:").mapNotNull { (key, value) ->
        readPractice(key.removePrefix("practice:"), value)
    }

    fun practiceReminders(): List<PracticeReminder> {
        val rows = settings(PracticeReminder.PREFIX)
        if (rows.isEmpty()) return emptyList()
        val overrides = practiceOverrides().associateBy { it["id"] }
        return rows.mapNotNull { (key, value) ->
            val id = key.removePrefix(PracticeReminder.PREFIX)
            val practice = overrides[id]
            if (practice?.get("archived") == true || practice == null && id.startsWith("custom_")) null
            else PracticeReminder.read(id, value)
        }
    }

    fun saveReminder(reminder: PracticeReminder) =
        setSetting(PracticeReminder.PREFIX + reminder.practiceId, JSONObject(reminder.toMap()).toString())

    fun reminderFor(id: String): PracticeReminder? =
        setting(PracticeReminder.PREFIX + id)?.let { PracticeReminder.read(id, it) }

    fun removeReminder(id: String) {
        writableDatabase.delete("settings", "key = ?", arrayOf(PracticeReminder.PREFIX + id))
    }

    // The catalog owns the configuration. Only the bell can start a new alarm.
    private fun configureReminder(id: String, config: Map<String, Any>?): PracticeReminder? {
        if (config == null) {
            removeReminder(id)
            return null
        }
        val previous = reminderFor(id)
        val minutes = config.getValue("minutes") as Int
        val startedAt = when {
            previous == null || previous.startedAt == 0L -> 0L
            previous.minutes == minutes -> previous.startedAt
            else -> System.currentTimeMillis()
        }
        return PracticeReminder(id, minutes, requireNotNull(TimerSound.find(config["sound"] as String)), startedAt)
            .also(::saveReminder)
    }

    fun practiceAlarms() = settings(PracticeAlarm.PREFIX).mapNotNull { (key, value) ->
        PracticeAlarm.read(key.removePrefix(PracticeAlarm.PREFIX), value)
    }.sortedBy { it.minute }

    fun savePracticeAlarm(alarm: PracticeAlarm) = changePracticeAlarm {
        setSetting(PracticeAlarm.PREFIX + alarm.id, alarm.toJson().toString())
    }

    fun removePracticeAlarm(id: String) = changePracticeAlarm {
        writableDatabase.delete("settings", "key = ?", arrayOf(PracticeAlarm.PREFIX + id))
    }

    private fun changePracticeAlarm(change: () -> Unit) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            change()
            regularitySchedule()
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun regularitySchedule(): Map<String, Map<String, Int>> {
        val today = dayKey(System.currentTimeMillis(), TimeZone.getDefault())
        val history = settings(REGULARITY_SCHEDULE_PREFIX).mapNotNull { (key, value) ->
            val day = key.removePrefix(REGULARITY_SCHEDULE_PREFIX)
            readRegularitySchedule(day, value)?.let { day to it }
        }.toMap()
        val overrides = practiceOverrides().associateBy { it["id"] }
        val weekdays = buildMap<String, Int> {
            for (alarm in practiceAlarms().filter { it.enabled }) {
                for ((id) in alarm.practices) {
                    val practice = overrides[id]
                    if (practice?.get("archived") == true || id.startsWith("custom_") && practice == null) continue
                    // A reminder for a set schedules its members, which earn the points.
                    for (member in practice?.memberIds().orEmpty().ifEmpty { listOf(id) }) {
                        put(member, (get(member) ?: 0) or alarm.weekdays)
                    }
                }
            }
        }
        val previous = history.keys.filter { it <= today }.maxOrNull()?.let { history[it] }.orEmpty()
        if (previous == weekdays) return history
        setSetting(REGULARITY_SCHEDULE_PREFIX + today, JSONObject(weekdays).toString())
        return history + (today to weekdays)
    }

    fun setTimerSettings(id: String, settings: Map<String, Any>) {
        val value = JSONObject(settings).toString()
        require(readTimerSettings(id, value) != null)
        setSetting("timer_settings:$id", value)
    }

    fun setFormula(id: String, source: String?, coefficient: Double?) {
        if (source == null && coefficient == null) {
            writableDatabase.delete("settings", "key = ?", arrayOf("points_formula:$id"))
            return
        }
        requireNotNull(source)
        requireNotNull(coefficient)
        require(validPointsFormula(source, coefficient))
        val formula = JSONObject().put("source", source).put("coefficient", coefficient)
        setSetting("points_formula:$id", formula.toString())
    }

    fun savePractice(call: MethodCall): Map<String, Any?> {
        val existingId = call.argument<String>("id")
        val id = existingId ?: "custom_${UUID.randomUUID()}"
        val steps = call.argument<List<Map<String, Any>>>("steps")?.takeIf { it.isNotEmpty() }
        val setId = call.argument<String>("setId") ?: DEFAULT_SET
        val personalSession = setId == SCHEDULE_SET
        require(if (personalSession) steps != null
            else setId == DEFAULT_SET || setting("$SET_PREFIX$setId") != null)
        val value = JSONObject()
            .put("setId", setId)
            .put("remoteId", existingId?.let { previous ->
                setting("practice:$previous")?.let { JSONObject(it) }
                    ?.takeIf { it.optString("setId") == setId }?.opt("remoteId")
            })
            .put("steps", steps?.let { JSONArray(it.map { step -> JSONObject(step) }) })
            .put("ru", call.argument<String>("ru")?.trim())
            .put("en", call.argument<String>("en")?.trim())
            .put("timed", call.argument<Boolean>("timed"))
            .put("manualOnly", call.argument<Boolean>("manualOnly"))
            .put("supportsTicks", call.argument<Boolean>("supportsTicks"))
            .put("ticksByDefault", call.argument<Boolean>("ticksByDefault"))
            .put("source", call.argument<String>("source"))
            .put("coefficient", call.argument<Number>("coefficient")?.toDouble())
            .put("unitLabel", call.argument<String>("unitLabel")?.trim())
            .put("archived", call.argument<Boolean>("archived"))
            .toString()
        val practice = requireNotNull(readPractice(id, value))
        val db = writableDatabase
        db.beginTransaction()
        try {
            val catalog = practiceOverrides().associateBy { it["id"] }
            val moving = (catalog[id]?.get("setId") ?: DEFAULT_SET) != setId
            if (moving || practice["archived"] == true || practice["timed"] != true || steps != null) {
                require(catalog.values.none {
                    it["archived"] != true && id in it.memberIds() &&
                        (it["setId"] != SCHEDULE_SET || practice["archived"] == true || steps != null)
                })
            }
            if (practice["archived"] != true) {
                for (member in practice.memberIds()) {
                    val child = catalog[member]
                    require(if (child == null) (personalSession || setId == DEFAULT_SET) && !member.startsWith("custom_")
                        else child["archived"] != true && child.memberIds().isEmpty() &&
                            (personalSession || child["setId"] == setId && child["timed"] == true))
                }
            }
            setSetting("practice:$id", value)
            val reminder = when {
                practice["archived"] == true -> configureReminder(id, null)
                call.hasArgument("reminder") -> configureReminder(id, call.argument("reminder"))
                else -> reminderFor(id)
            }
            if (practice["archived"] == true) setActive(id, false)
            else if (existingId == null) setActive(id, true)
            regularitySchedule()
            db.setTransactionSuccessful()
            return if (reminder == null) practice else practice + ("reminder" to reminder.toMap())
        } finally {
            db.endTransaction()
        }
    }

    fun days(): List<Map<String, Any>> =
        readableDatabase.rawQuery(
            "SELECT day, COUNT(*) FROM entries GROUP BY day ORDER BY day DESC", null
        ).use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    add(mapOf("day" to cursor.getString(0), "count" to cursor.getLong(1)))
                }
            }
        }

    fun entries(first: String, last: String): List<Map<String, Any?>> =
        queryEntries("day BETWEEN ? AND ?", arrayOf(first, last))

    fun progress(through: String): Map<String, Any> = mapOf(
        "schedules" to regularitySchedule(),
        "entries" to queryEntries("day <= ?", arrayOf(through))
    )

    fun practiceEntries(id: String): List<Map<String, Any?>> =
        queryEntries("practice_id = ? OR composite_id = ?", arrayOf(id, id))

    private fun queryEntries(filter: String, args: Array<String>): List<Map<String, Any?>> =
        readableDatabase.query(
            "entries",
            arrayOf("id", "practice_id", "day", "saved_at", "offset_minutes", "rating",
                "duration_seconds", "measured", "distance_km", "comment", "quantity", "unit_label",
                "composite_id", "run_id", "start_minute", "alarm_id"),
            filter, args, null, null,
            "day DESC, COALESCE(start_minute, (saved_at / 60000 + offset_minutes) % 1440) DESC, saved_at DESC, id DESC"
        ).use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    add(mapOf(
                        "id" to cursor.getLong(0),
                        "practice_id" to cursor.getString(1),
                        "day" to cursor.getString(2),
                        "saved_at" to cursor.getLong(3),
                        "offset_minutes" to cursor.getInt(4),
                        "rating" to cursor.getInt(5),
                        "duration_seconds" to if (cursor.isNull(6)) null else cursor.getLong(6),
                        "measured" to cursor.getInt(7),
                        "distance_km" to if (cursor.isNull(8)) null else cursor.getDouble(8),
                        "comment" to cursor.getString(9),
                        "quantity" to if (cursor.isNull(10)) null else cursor.getLong(10),
                        "unit_label" to cursor.getString(11),
                        "composite_id" to cursor.getString(12),
                        "run_id" to cursor.getString(13),
                        "start_minute" to if (cursor.isNull(14)) null else cursor.getInt(14),
                        "alarm_id" to cursor.getString(15)
                    ))
                }
            }
        }

    /** Match the same occurrence as Today. Old logs without an alarm id
     * only count for the first scheduled time on that day. */
    fun sessionDoneToday(practiceId: String, alarmId: String, now: Long): Boolean {
        val zone = TimeZone.getDefault()
        val weekday = (Calendar.getInstance(zone).apply { timeInMillis = now }
            .get(Calendar.DAY_OF_WEEK) + 5) % 7
        val first = practiceAlarms().filter {
            it.enabled && it.weekdays and (1 shl weekday) != 0 &&
                it.practices.singleOrNull()?.id == practiceId
        }.minWithOrNull(compareBy({ it.minute }, { it.id }))
        val legacy = if (first?.id == alarmId) " OR alarm_id IS NULL" else ""
        return readableDatabase.rawQuery(
            "SELECT 1 FROM entries WHERE day = ? AND COALESCE(composite_id, practice_id) = ? " +
                "AND (alarm_id = ?$legacy) LIMIT 1",
            arrayOf(dayKey(now, zone), practiceId, alarmId)
        ).use { it.moveToFirst() }
    }

    /** Saves one entry per performed step and returns the run that groups them. */
    fun saveComposite(call: MethodCall): String {
        val parent = requireNotNull(call.argument<String>("practiceId"))
        val entries = requireNotNull(call.argument<List<Map<String, Any?>>>("entries"))
        val run = UUID.randomUUID().toString()
        val now = System.currentTimeMillis()
        val zone = TimeZone.getDefault()
        val db = writableDatabase
        db.beginTransaction()
        try {
            // Manual edits to the plan and the diary must commit together.
            call.argument<Map<String, Any?>>("updatedPlan")?.let { plan ->
                require(plan["id"] == parent)
                savePractice(MethodCall("savePractice", plan))
            }
            val members = requireNotNull(readPractice(parent, requireNotNull(setting("practice:$parent")))).memberIds()
            require(entries.isNotEmpty() && entries.size <= members.size)
            // Entries sort by descending timestamp and id. Keep steps in plan order.
            // A skipped step leaves a gap, so only membership is checked.
            for (index in entries.indices.reversed()) {
                val entry = MethodCall("save", entries[index])
                require(entry.argument<Number>("id") == null)
                require(entry.argument<String>("practice_id") in members)
                require(entry.argument<Int>("rating") in 1..9)
                val duration = requireNotNull(entry.argument<Number>("duration_seconds")).toLong()
                require(duration >= 0 && duration % 60L == 0L)
                save(entry, now, zone, parent, run, call.argument("alarm_id"))
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        return run
    }

    fun save(call: MethodCall, now: Long = System.currentTimeMillis(),
             timeZone: TimeZone = TimeZone.getDefault(), parent: String? = null, run: String? = null,
             alarmId: String? = call.argument("alarm_id")) {
        val id = call.argument<Number>("id")?.toLong()
        val practice = requireNotNull(call.argument<String>("practice_id"))
        val rating = requireNotNull(call.argument<Int>("rating"))
        require(rating in 0..9)
        val quantity = call.argument<Number>("quantity")?.toLong()
        val unitLabel = call.argument<String>("unit_label")
        require(quantity == null || !unitLabel.isNullOrBlank())
        val values = ContentValues().apply {
            call.argument<Int>("start_minute")?.let {
                require(it in 0..1439)
                put("start_minute", it)
            }
            put("rating", rating)
            put("duration_seconds", call.argument<Number>("duration_seconds")?.toLong())
            put("measured", if (call.argument<Boolean>("measured") == true) 1 else 0)
            put("distance_km", call.argument<Number>("distance_km")?.toLong())
            put("quantity", quantity)
            put("unit_label", if (quantity == null) null else unitLabel)
            put("comment", call.argument<String>("comment"))
        }
        val db = writableDatabase
        if (id == null) {
            val days = editableDays(now, timeZone)
            val day = call.argument<String>("day") ?: days.first()
            if (day !in days) throw PastDayException()
            values.put("practice_id", practice)
            values.put("composite_id", parent)
            values.put("run_id", run)
            values.put("alarm_id", alarmId)
            values.put("day", day)
            values.put("saved_at", now)
            values.put("offset_minutes", timeZone.getOffset(now) / 60_000)
            db.insertOrThrow("entries", null, values)
        } else if (db.update("entries", values, EDITABLE_ENTRY, editableEntryArgs(id, now, timeZone)) != 1) {
            throw PastDayException()
        }
    }

    fun delete(id: Long) {
        val args = editableEntryArgs(id, System.currentTimeMillis(), TimeZone.getDefault())
        if (writableDatabase.delete("entries", EDITABLE_ENTRY, args) != 1) {
            throw PastDayException()
        }
    }

    private fun editableEntryArgs(id: Long, now: Long, zone: TimeZone): Array<String> =
        arrayOf(id.toString(), *editableDays(now, zone))

    private fun editableDays(now: Long, zone: TimeZone): Array<String> =
        arrayOf(dayKey(now, zone), dayKey(now, zone, offsetDays = -1))

    private fun dayKey(now: Long, zone: TimeZone, offsetDays: Int = 0): String {
        val day = Calendar.getInstance(zone, Locale.ROOT).apply {
            timeInMillis = now
            add(Calendar.DAY_OF_MONTH, offsetDays)
        }
        return SimpleDateFormat("yyyy-MM-dd", Locale.ROOT).apply { timeZone = zone }.format(day.time)
    }
}

internal const val REGULARITY_SCHEDULE_PREFIX = "regularity_schedule:"
private val scheduleDayPattern = Regex("[0-9]{4}-[0-9]{2}-[0-9]{2}")

internal fun readRegularitySchedule(day: String, value: String): Map<String, Int>? {
    val date = SimpleDateFormat("yyyy-MM-dd", Locale.ROOT).apply {
        isLenient = false
        timeZone = TimeZone.getTimeZone("UTC")
    }
    if (!scheduleDayPattern.matches(day) || date.parse(day, ParsePosition(0)) == null) return null
    return try {
        val schedule = JSONObject(value)
        buildMap {
            for (id in schedule.keys()) {
                val weekdays = schedule.get(id)
                if (id.isBlank() || weekdays !is Int || weekdays !in 1..127) return null
                put(id, weekdays)
            }
        }
    } catch (_: JSONException) {
        null
    }
}

internal fun validPointsFormula(source: String, coefficient: Double): Boolean =
    source in setOf("completion", "minutes", "kilometers", "quantity") && coefficient in 0.0..1_000_000.0

internal fun readTimerSettings(id: String, value: String): Map<String, Any>? {
    if (id.isBlank()) return null
    return try {
        val settings = JSONObject(value)
        val interval = settings.getLong("intervalSeconds")
        val wakeMinutes = settings.getLong("wakeMinutes")
        // Seconds on top of the minutes, set on the dial; older settings have none.
        val wakeSeconds = settings.optLong("wakeSeconds", 0L)
        if (interval !in 1..IntervalTickWave.MAX_INTERVAL_SECONDS || wakeMinutes !in 0..Int.MAX_VALUE ||
            wakeSeconds !in 0..59 || wakeMinutes * 60 + wakeSeconds < 1
        ) {
            return null
        }
        mapOf(
            "ticksEnabled" to settings.getBoolean("ticksEnabled"),
            "intervalSeconds" to interval,
            "wakeEnabled" to settings.getBoolean("wakeEnabled"),
            "wakeMinutes" to wakeMinutes.toInt(),
            "wakeSeconds" to wakeSeconds.toInt()
        )
    } catch (_: JSONException) {
        null
    }
}

internal fun Map<String, Any?>.memberIds() = (get("steps") as List<*>).map {
    (it as Map<*, *>)["practiceId"] as String
}

internal fun readPractice(id: String, value: String): Map<String, Any?>? {
    if (id.isBlank()) return null
    return try {
        val setting = JSONObject(value)
        val ru = setting.getString("ru").trim()
        val en = setting.getString("en").trim()
        val timed = setting.getBoolean("timed")
        val supportsTicks = setting.getBoolean("supportsTicks")
        val ticksByDefault = setting.getBoolean("ticksByDefault")
        val source = setting.getString("source")
        val coefficient = setting.getDouble("coefficient")
        val unitLabel = if (setting.isNull("unitLabel")) null else setting.getString("unitLabel").trim()
        val archived = setting.getBoolean("archived")
        val steps = if (!setting.has("steps")) emptyList() else {
            val items = setting.getJSONArray("steps")
            if (!timed || items.length() == 0) return null
            List(items.length()) { index ->
                val item = items.getJSONObject(index)
                val child = item.getString("practiceId")
                val seconds = item.getLong("seconds")
                // 0 seconds: the step lasts until the person moves on («по готовности»).
                if (child.isBlank() || child == id || seconds !in 0..Int.MAX_VALUE || seconds % 60L != 0L) return null
                val step = mutableMapOf<String, Any>("practiceId" to child, "seconds" to seconds.toInt())
                if (!item.isNull("tickSeconds")) {
                    val ticks = item.get("tickSeconds")
                    if (ticks !is Int || ticks < 0) return null
                    step["tickSeconds"] = ticks
                }
                step
            }
        }
        if (ru.isEmpty() || en.isEmpty() || !validPointsFormula(source, coefficient) ||
            supportsTicks && !timed || ticksByDefault && !supportsTicks ||
            source == "quantity" && unitLabel.isNullOrEmpty()
        ) return null
        // The schedule-only app saved sessions without a set identifier.
        val legacySet = if (steps.isNotEmpty()) SCHEDULE_SET else DEFAULT_SET
        mapOf(
            "remoteId" to setting.optString("remoteId").ifEmpty { null },
            "id" to id, "setId" to setting.optString("setId", legacySet), "ru" to ru, "en" to en,
            "steps" to steps,
            "manualOnly" to setting.optBoolean("manualOnly", false),
            "timed" to timed, "supportsTicks" to supportsTicks, "ticksByDefault" to ticksByDefault,
            "source" to source, "coefficient" to coefficient, "unitLabel" to unitLabel, "archived" to archived
        )
    } catch (_: JSONException) {
        null
    }
}
