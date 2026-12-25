package dev.sadhana.sadhana

import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteException
import android.content.Context
import android.test.InstrumentationTestCase
import io.flutter.plugin.common.MethodCall
import java.io.File

@Suppress("DEPRECATION")
class DiaryBackupTest : InstrumentationTestCase() {
    private val databaseName = "test_diary_backup.db"
    private val sourceName = "test_diary_backup_source.db"
    private lateinit var backupFile: File

    override fun setUp() {
        super.setUp()
        backupFile = File.createTempFile("test-diary-backup-", ".db", instrumentation.targetContext.cacheDir)
    }

    override fun tearDown() {
        instrumentation.targetContext.deleteDatabase(databaseName)
        instrumentation.targetContext.deleteDatabase(sourceName)
        SQLiteDatabase.deleteDatabase(backupFile)
        super.tearDown()
    }

    fun testExportsWalAndRestoresHistoryAndSettings() {
        val context = instrumentation.targetContext
        DiaryDatabase(context, sourceName).use { source ->
            source.setWriteAheadLoggingEnabled(true)
            val practice = source.savePractice(MethodCall("savePractice", mapOf(
                "ru" to "Отжимания", "en" to "Push-ups",
                "timed" to true, "supportsTicks" to true, "ticksByDefault" to false,
                "source" to "quantity", "coefficient" to 0.5, "unitLabel" to "reps",
                "archived" to false
            )))
            val practiceId = practice["id"] as String
            assertEquals(listOf(practiceId), source.preferences()["active"])
            source.writableDatabase.execSQL(
                """
                INSERT INTO entries (id, practice_id, day, saved_at, offset_minutes, rating, start_minute,
                                     duration_seconds, measured, comment, quantity, unit_label)
                VALUES (7, ?, '2026-11-10', 1794319200000, 180, 0, 485, 61, 1, 'Morning', 12, 'reps')
                """.trimIndent(),
                arrayOf(practiceId)
            )
            source.savePractice(MethodCall("savePractice", practice + ("archived" to true)))
            assertEquals(emptyList<String>(), source.preferences()["active"])
            source.setSetting("language", "ru")
            source.setSetting("last_practice_set", DEFAULT_SET)
            assertEquals(DEFAULT_SET, source.preferences()["lastPracticeSet"])
            source.setSetting("interval", "45")
            source.setSetting("wake_minutes:running", "5")
            source.setTimerSettings(practiceId, mapOf(
                "ticksEnabled" to true, "intervalSeconds" to 6,
                "wakeEnabled" to false, "wakeMinutes" to 20
            ))
            source.setTimerSettings("lesson_4", mapOf(
                "ticksEnabled" to false, "intervalSeconds" to 10,
                "wakeEnabled" to true, "wakeMinutes" to 3
            ))
            source.setFormula("running", "kilometers", 2.5)
            val alarm = PracticeAlarm(
                "d9328115-9cbf-46a5-9be5-cf923c2d7b29", 450, 21, true,
                listOf(AlarmPractice("kirtan", "Киртан", "Kirtan")), 5, TimerSound.KALIMBA
            )
            source.savePracticeAlarm(alarm)
            // Older backups store the schedule without playback settings.
            val legacyAlarm = PracticeAlarm(
                "0d4c579d-45cd-4153-bd44-080cc68b39d3", 460, 127, false, alarm.practices
            )
            val legacyJson = legacyAlarm.toJson().apply {
                remove("ringMinutes")
                remove("sound")
            }
            source.setSetting(PracticeAlarm.PREFIX + legacyAlarm.id, legacyJson.toString())
            source.setSetting(REGULARITY_SCHEDULE_PREFIX + "2026-11-01", """{"kirtan":127}""")
            val savedSchedule = source.progress("9999-12-31")["schedules"]
            DiaryBackup(source).exportTo { backupFile.outputStream() }
            assertEquals(listOf(mapOf("day" to "2026-11-10", "count" to 1L)), source.days())
            DiaryDatabase(context, databaseName).use { target ->
                target.writableDatabase.execSQL(
                    """
                    INSERT INTO entries (practice_id, day, saved_at, offset_minutes, rating, measured)
                    VALUES ('kirtan', '2026-11-11', 0, 0, 1, 0)
                    """.trimIndent()
                )
                target.setActive("kirtan", true)
                assertEquals(mapOf("restored" to 1, "skipped" to 0), DiaryBackup(target).importFrom(backupFile))
                assertEquals(source.preferences(), target.preferences())
                assertEquals(listOf(alarm, legacyAlarm), target.practiceAlarms())
                assertEquals(savedSchedule, target.progress("9999-12-31")["schedules"])
                assertEquals(mapOf(
                    practiceId to mapOf(
                        "ticksEnabled" to true, "intervalSeconds" to 6L,
                        "wakeEnabled" to false, "wakeMinutes" to 20, "wakeSeconds" to 0
                    ),
                    "lesson_4" to mapOf(
                        "ticksEnabled" to false, "intervalSeconds" to 10L,
                        "wakeEnabled" to true, "wakeMinutes" to 3, "wakeSeconds" to 0
                    )
                ), target.preferences()["timerSettings"])
                assertEquals(source.days(), target.days())
                val entry = target.practiceEntries(practiceId).single()
                assertEquals(485, entry["start_minute"])
                assertEquals(12L, entry["quantity"])
                assertEquals("reps", entry["unit_label"])
                assertEquals(source.practiceEntries(practiceId), target.practiceEntries(practiceId))
                assertTrue(target.practiceEntries("kirtan").isEmpty())
            }
        }
    }

    fun testCompositeSavesInOrderRollsBackOnFailureAndSurvivesRestore() {
        val context = instrumentation.targetContext
        val ids = listOf("kirtan", "asanas", "kirtan")
        val steps = ids.map { mapOf("practiceId" to it, "seconds" to 60) }
        DiaryDatabase(context, sourceName).use { source ->
            val parent = source.savePractice(MethodCall("savePractice", mapOf(
                "ru" to "Утро", "en" to "Morning", "timed" to true,
                "supportsTicks" to false, "ticksByDefault" to false,
                "source" to "completion", "coefficient" to 0.0, "archived" to false,
                "steps" to steps
            )))
            val id = parent["id"] as String
            assertEquals(steps, parent["steps"])
            val rows = ids.mapIndexed { index, child ->
                mapOf("practice_id" to child, "rating" to 1 + index * 2,
                    "measured" to true, "duration_seconds" to 60 * (index + 1))
            }
            val revised = steps.mapIndexed { i, step -> if (i == 2) step + ("seconds" to 180) else step }
            fun savedSteps() = source.practiceOverrides().single { it["id"] == id }["steps"]
            fun save(items: List<Map<String, Any>>) = source.saveComposite(MethodCall(
                "saveComposite", mapOf("practiceId" to id, "entries" to items,
                    "updatedPlan" to (parent + ("steps" to revised)))
            ))
            try {
                save(rows.mapIndexed { index, row -> if (index == 0) row + ("rating" to 10) else row })
                fail("Invalid rating should roll back the entire set")
            } catch (_: IllegalArgumentException) {
                assertTrue(source.days().isEmpty())
                assertEquals(steps, savedSteps())
            }
            save(rows)
            assertEquals(revised, savedSteps())
            val entries = source.practiceEntries(id)
            assertEquals(ids, entries.map { it["practice_id"] })
            assertEquals(listOf(1, 3, 5), entries.map { it["rating"] })
            assertEquals(listOf(60L, 120L, 180L), entries.map { it["duration_seconds"] })
            assertEquals(1, entries.map { it["run_id"] }.distinct().size)
            assertEquals(2, source.practiceEntries("kirtan").size)
            assertEquals(3L, source.days().single()["count"])
            DiaryBackup(source).exportTo { backupFile.outputStream() }
            DiaryDatabase(context, databaseName).use { target ->
                assertEquals(3, DiaryBackup(target).importFrom(backupFile)["restored"])
                assertEquals(source.preferences(), target.preferences())
                assertEquals(entries, target.practiceEntries(id))
            }
        }
    }

    fun testUpgradesVersionOneDiaryKeepingBuiltInHistory() {
        val context = instrumentation.targetContext
        context.openOrCreateDatabase(databaseName, Context.MODE_PRIVATE, null).use { old ->
            old.execSQL("CREATE TABLE settings (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)")
            old.execSQL("CREATE TABLE active (id TEXT PRIMARY KEY NOT NULL)")
            old.execSQL(
                """
                CREATE TABLE entries (id INTEGER PRIMARY KEY, practice_id TEXT, day TEXT,
                                      saved_at INTEGER, offset_minutes INTEGER, rating INTEGER,
                                      duration_seconds INTEGER, measured INTEGER, distance_km REAL,
                                      comment TEXT)
                """.trimIndent()
            )
            old.execSQL("INSERT INTO active VALUES ('running')")
            old.execSQL("INSERT INTO entries VALUES (1, 'running', '2026-11-10', 0, 0, 4, 60, 1, 2.5, NULL)")
            old.version = 1
        }
        DiaryDatabase(context, databaseName).use { database ->
            assertEquals(4, database.readableDatabase.version)
            assertEquals(listOf("running"), database.preferences()["active"])
            val entry = database.practiceEntries("running").single()
            assertEquals(2.5, entry["distance_km"])
            assertEquals(60L, entry["duration_seconds"])
            assertNull(entry["quantity"])
            assertNull(entry["unit_label"])
        }
    }

    fun testImportsCompatibleRowsIntoChangedSchema() {
        SQLiteDatabase.openOrCreateDatabase(backupFile, null).use { source ->
            source.execSQL(
                """
                CREATE TABLE entries (day TEXT, id INTEGER PRIMARY KEY, rating INTEGER, practice_id TEXT,
                                      saved_at INTEGER, comment TEXT, removed_field TEXT)
                """.trimIndent()
            )
            source.execSQL(
                """
                INSERT INTO entries VALUES
                ('2026-11-10', 7, 3, 'kirtan', 0, 'Keep', 'unused'),
                ('2026-11-11', 8, 9, 'kirtan', 0, 'Rejected by new schema', NULL),
                ('bad date', 9, 2, 'kirtan', 0, 'Incompatible date', NULL)
                """.trimIndent()
            )
        }
        DiaryDatabase(instrumentation.targetContext, databaseName).use { target ->
            target.setSetting("language", "ru")
            target.writableDatabase.execSQL(
                "ALTER TABLE entries ADD COLUMN next_version INTEGER NOT NULL DEFAULT 21"
            )
            target.writableDatabase.execSQL(
                """
                CREATE TRIGGER new_rating_limit BEFORE INSERT ON entries WHEN new.rating > 8
                BEGIN SELECT RAISE(ABORT, 'rating limit'); END
                """.trimIndent()
            )
            assertEquals(mapOf("restored" to 1, "skipped" to 2), DiaryBackup(target).importFrom(backupFile))
            assertEquals("ru", target.preferences()["language"])
            val row = target.practiceEntries("kirtan").single()
            assertEquals("Keep", row["comment"])
            assertEquals(0, row["measured"])
            target.readableDatabase.rawQuery("SELECT next_version FROM entries", null).use { cursor ->
                assertTrue(cursor.moveToFirst())
                assertEquals(21, cursor.getInt(0))
            }
        }
    }

    fun testUnreadableOrUnrelatedFilePreservesHistory() {
        DiaryDatabase(instrumentation.targetContext, databaseName).use { target ->
            target.writableDatabase.execSQL(
                """
                INSERT INTO entries (practice_id, day, saved_at, offset_minutes, rating, measured)
                VALUES ('kirtan', '2026-11-11', 0, 0, 1, 0)
                """.trimIndent()
            )
            backupFile.writeText("not a SQLite file")
            try {
                DiaryBackup(target).importFrom(backupFile)
                fail("Invalid file was accepted")
            } catch (_: SQLiteException) { }
            SQLiteDatabase.deleteDatabase(backupFile)
            SQLiteDatabase.openOrCreateDatabase(backupFile, null).use { source ->
                source.execSQL("CREATE TABLE unrelated (name TEXT)")
            }
            try {
                DiaryBackup(target).importFrom(backupFile)
                fail("Unrelated database was accepted")
            } catch (_: InvalidDiaryBackup) { }
            assertEquals(1, target.practiceEntries("kirtan").size)
        }
    }

    fun testWriteErrorRollsBackHistoryAndSettings() {
        val context = instrumentation.targetContext
        DiaryDatabase(context, sourceName).use { source ->
            source.setSetting("language", "en")
            source.writableDatabase.execSQL(
                """
                INSERT INTO entries (practice_id, day, saved_at, offset_minutes, rating, measured)
                VALUES ('running', '2026-11-10', 0, 0, 1, 0)
                """.trimIndent()
            )
            DiaryBackup(source).exportTo { backupFile.outputStream() }
        }
        DiaryDatabase(context, databaseName).use { target ->
            target.setSetting("language", "ru")
            target.writableDatabase.execSQL(
                """
                INSERT INTO entries (practice_id, day, saved_at, offset_minutes, rating, measured)
                VALUES ('kirtan', '2026-11-11', 0, 0, 1, 0)
                """.trimIndent()
            )
            target.writableDatabase.execSQL(
                """
                CREATE TRIGGER broken_insert BEFORE INSERT ON entries
                BEGIN INSERT INTO missing_table VALUES (1); END
                """.trimIndent()
            )
            try {
                DiaryBackup(target).importFrom(backupFile)
                fail("Write error was ignored")
            } catch (_: SQLiteException) { }
            assertEquals("ru", target.preferences()["language"])
            assertEquals(1, target.practiceEntries("kirtan").size)
            assertTrue(target.practiceEntries("running").isEmpty())
        }
    }
}
