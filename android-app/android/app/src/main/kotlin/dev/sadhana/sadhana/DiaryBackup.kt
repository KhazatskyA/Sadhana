package dev.sadhana.sadhana

import android.content.ContentValues
import android.database.Cursor
import android.database.sqlite.SQLiteConstraintException
import android.database.sqlite.SQLiteDatabase
import java.io.File
import java.io.OutputStream
import java.text.ParsePosition
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import org.json.JSONException
import org.json.JSONObject

internal class InvalidDiaryBackup : IllegalArgumentException()

internal class DiaryBackup(private val database: DiaryDatabase) {
    // The database channel holds the shared helper's lock for the whole operation.
    fun exportTo(openOutput: () -> OutputStream) {
        database.setUid(DEFAULT_SET)
        val file = File(database.writableDatabase.path)
        database.close() // Flush SQLite's WAL before copying the main file.
        check(File("${file.path}-wal").length() == 0L) { "SQLite WAL was not checkpointed" }
        openOutput().use { output -> file.inputStream().use { it.copyTo(output) } }
    }

    fun importFrom(file: File): Map<String, Int> =
        SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READONLY).use { source ->
            source.rawQuery("PRAGMA quick_check", null).use { cursor ->
                if (!cursor.moveToFirst() || cursor.getString(0) != "ok") throw InvalidDiaryBackup()
            }
            val historyColumns = source.columns("entries")
            if (!historyColumns.containsAll(requiredEntryColumns)) throw InvalidDiaryBackup()

            val target = database.writableDatabase
            val targetColumns = target.columns("entries")
            check(targetColumns.containsAll(requiredEntryColumns))
            val columns = entryColumns.filter { it in historyColumns && it in targetColumns }
            val dateFormat = SimpleDateFormat("yyyy-MM-dd", Locale.ROOT).apply {
                isLenient = false
                timeZone = TimeZone.getTimeZone("UTC")
            }
            var restored = 0
            var skipped = 0
            target.beginTransaction()
            try {
                target.delete("entries", null, null)
                skipped += restorePreferences(source, target)
                source.query("entries", columns.toTypedArray(), null, null, null, null, null)
                    .use { cursor ->
                        while (cursor.moveToNext()) {
                            val values = entryValues(cursor, columns, targetColumns, dateFormat)
                            if (values != null && target.restoreRow("entries", values)) restored++
                            else skipped++
                        }
                    }
                target.setTransactionSuccessful()
            } finally {
                target.endTransaction()
            }
            mapOf("restored" to restored, "skipped" to skipped)
        }

    private fun restorePreferences(source: SQLiteDatabase, target: SQLiteDatabase): Int {
        var skipped = 0
        for ((table, columns) in preferenceColumns) {
            if (!source.columns(table).containsAll(columns) ||
                !target.columns(table).containsAll(columns)) continue
            target.delete(table, null, null)
            source.query(table, columns.toTypedArray(), null, null, null, null, null).use { cursor ->
                while (cursor.moveToNext()) {
                    val key = cursor.text(0)
                    val value = if (table == "settings") cursor.text(1) else null
                    if (key.isNullOrBlank() || table == "settings" &&
                        (value == null || !validSetting(key, value))) {
                        skipped++
                        continue
                    }
                    val values = ContentValues().apply {
                        put(columns[0], key)
                        if (value != null) put("value", value)
                    }
                    if (!target.restoreRow(table, values)) skipped++
                }
            }
        }
        return skipped
    }

    private fun entryValues(
        cursor: Cursor, columns: List<String>, targetColumns: Set<String>, dateFormat: SimpleDateFormat
    ): ContentValues? {
        val values = ContentValues()
        for ((index, column) in columns.withIndex()) {
            when (column) {
                "day" -> {
                    val day = cursor.text(index) ?: return null
                    if (!dayPattern.matches(day) || dateFormat.parse(day, ParsePosition(0)) == null) {
                        return null
                    }
                    values.put(column, day)
                }
                "practice_id" -> values.put(column, cursor.text(index)?.takeIf { it.isNotBlank() } ?: return null)
                "id", "saved_at", "offset_minutes", "rating", "measured" -> {
                    if (cursor.getType(index) != Cursor.FIELD_TYPE_INTEGER) return null
                    values.put(column, cursor.getLong(index))
                }
                "duration_seconds", "quantity", "start_minute" -> {
                    if (cursor.isNull(index)) continue
                    if (cursor.getType(index) != Cursor.FIELD_TYPE_INTEGER) return null
                    values.put(column, cursor.getLong(index))
                }
                "distance_km" -> {
                    if (cursor.isNull(index)) continue
                    if (cursor.getType(index) !in Cursor.FIELD_TYPE_INTEGER..Cursor.FIELD_TYPE_FLOAT) return null
                    values.put(column, cursor.getDouble(index).takeIf { it.isFinite() } ?: return null)
                }
                "comment", "unit_label", "composite_id", "run_id", "alarm_id" -> {
                    if (cursor.isNull(index)) continue
                    values.put(column, cursor.text(index) ?: return null)
                }
            }
        }
        if (values.getAsLong("id") <= 0) return null
        if (values.getAsLong("saved_at") !in -maxSavedAt..maxSavedAt) return null
        if (values.getAsLong("offset_minutes")?.let { it !in -1440L..1440L } == true) return null
        if (values.containsKey("quantity") && values.getAsString("unit_label").isNullOrBlank()) return null
        // Legacy files may lack the saved offset or the timer flag.
        for (column in legacyZeroDefaults) {
            if (column in targetColumns && !values.containsKey(column)) values.put(column, 0)
        }
        return values
    }

    private fun SQLiteDatabase.columns(table: String): Set<String> {
        val ordinaryTable = rawQuery(
            "SELECT sql FROM sqlite_master WHERE name = ? AND type = 'table'", arrayOf(table)
        ).use { cursor -> cursor.moveToFirst() && cursor.getString(0).startsWith("CREATE TABLE ", true) }
        if (!ordinaryTable) return emptySet()
        return rawQuery("PRAGMA table_info($table)", null).use { cursor ->
            val name = cursor.getColumnIndexOrThrow("name")
            buildSet { while (cursor.moveToNext()) add(cursor.getString(name)) }
        }
    }

    private fun SQLiteDatabase.restoreRow(table: String, values: ContentValues): Boolean = try {
        insertWithOnConflict(table, null, values, SQLiteDatabase.CONFLICT_ABORT) != -1L
    } catch (_: SQLiteConstraintException) {
        false
    }

    private fun Cursor.text(index: Int): String? =
        if (getType(index) == Cursor.FIELD_TYPE_STRING) getString(index) else null

    private fun validSetting(key: String, value: String): Boolean = when {
        key == "language" -> value == "ru" || value == "en"
        key == "last_practice_set" -> value.isNotBlank()
        key == "timer_focus" -> value == "minutes" || value == "seconds"
        key == "theme" -> value == "system" || value == "light" || value == "dark"
        key == "interval" -> value.toLongOrNull()?.let { it > 0 } == true
        key.startsWith("wake_minutes:") -> value.toIntOrNull()?.let { it > 0 } == true
        key.startsWith("timer_settings:") -> readTimerSettings(key.removePrefix("timer_settings:"), value) != null
        key.startsWith(SET_UID_PREFIX) -> setUidPattern.matches(value)
        key.startsWith(SET_PREFIX) -> readSet(key.removePrefix(SET_PREFIX), value) != null
        key.startsWith("practice:") -> readPractice(key.removePrefix("practice:"), value) != null
        key.startsWith(PracticeReminder.PREFIX) ->
            PracticeReminder.read(key.removePrefix(PracticeReminder.PREFIX), value) != null
        key.startsWith(PracticeAlarm.PREFIX) ->
            PracticeAlarm.read(key.removePrefix(PracticeAlarm.PREFIX), value) != null
        key.startsWith(REGULARITY_SCHEDULE_PREFIX) ->
            readRegularitySchedule(key.removePrefix(REGULARITY_SCHEDULE_PREFIX), value) != null
        key.startsWith("points_formula:") -> try {
            val formula = JSONObject(value)
            validPointsFormula(formula.getString("source"), formula.getDouble("coefficient"))
        } catch (_: JSONException) {
            false
        }
        else -> false
    }

    private companion object {
        val requiredEntryColumns = setOf("id", "practice_id", "day", "saved_at", "rating")
        val entryColumns = requiredEntryColumns +
            listOf("offset_minutes", "measured", "duration_seconds", "distance_km", "comment",
                "quantity", "unit_label", "composite_id", "run_id", "start_minute", "alarm_id")
        val preferenceColumns = mapOf(
            "active" to listOf("id"),
            "settings" to listOf("key", "value")
        )
        val legacyZeroDefaults = listOf("offset_minutes", "measured")
        val dayPattern = Regex("[0-9]{4}-[0-9]{2}-[0-9]{2}")
        const val maxSavedAt = 8_639_999_900_000_000L
    }
}
