package dev.sadhana.sadhana

import android.test.InstrumentationTestCase
import java.io.File
import io.flutter.plugin.common.MethodCall

@Suppress("DEPRECATION")
class PracticeSetsTest : InstrumentationTestCase() {
    private val name = "test_practice_sets.db"
    private val document = """
        {"version":1,"name":"Yoga","url":"https://example.org/yoga","description":"Morning",
         "practices":[
            {"id":"plan","ru":"План","en":"Plan","timed":true,"supportsTicks":false,"ticksByDefault":false,
             "source":"completion","coefficient":0,"steps":[{"practiceId":"a","seconds":60,"tickSeconds":7},{"practiceId":"a","seconds":120,"tickSeconds":0}]},
            {"id":"a","ru":"Шаг","en":"Step","timed":true,"supportsTicks":false,"ticksByDefault":false,
             "source":"minutes","coefficient":0.2,"steps":[]}
         ]}
    """.trimIndent()

    fun testRefreshKeepsHistoryAndMatchesByWireId() {
        val context = instrumentation.targetContext
        val uid = "a".repeat(48)
        try {
            DiaryDatabase(context, name).use { db ->
                val id = db.saveSet(null, document, uid)
                val members = db.practiceOverrides()
                val child = members.single { it["remoteId"] == "a" }["id"] as String
                db.setActive(child, true)
                fun save(minute: Int, entry: Long? = null) = db.save(MethodCall("save", mapOf(
                    "id" to entry, "practice_id" to child, "rating" to 5, "start_minute" to minute
                )))
                save(130)
                val original = db.practiceEntries(child).single()
                save(0, original["id"] as Long)
                assertEquals(0, db.practiceEntries(child).single()["start_minute"])
                assertEquals(original["saved_at"], db.practiceEntries(child).single()["saved_at"])
                assertTrue(runCatching { save(1440) }.isFailure)
                val renamed = document.replace("Step", "New").replace("Yoga", "Updated")
                assertTrue(runCatching { db.saveSet(id, renamed, "b".repeat(48), members) }.isFailure)
                db.saveSet(id, renamed, uid, members)
                val updated = db.practiceOverrides()
                assertEquals(child, updated.single { it["en"] == "New" }["id"])
                assertEquals(listOf(child, child), updated.single { it["en"] == "Plan" }.memberIds())
                assertEquals(listOf(child), db.preferences()["active"])
                val metadata = (db.preferences()["sets"] as List<*>).single() as Map<*, *>
                assertEquals(uid, metadata["uid"])
                assertEquals("Updated", metadata["name"])
                db.saveSet(id, """{"name":"Empty","practices":[]}""", uid, updated)
                assertTrue(db.practiceOverrides().all { it["archived"] == true })
                assertEquals(emptyList<String>(), db.preferences()["active"])
                assertEquals(1, db.practiceEntries(child).size)
            }
        } finally {
            context.deleteDatabase(name)
        }
    }

    fun testImportIsAtomicAndSurvivesBackup() {
        val context = instrumentation.targetContext
        val file = File.createTempFile("set-test-", ".db", context.cacheDir)
        try {
            DiaryDatabase(context, name).use { db ->
                val first = db.saveSet(null, document)
                val second = db.saveSet(null, document)
                assertFalse(first == second)
                val uid = db.setUid(first)
                assertTrue(setUidPattern.matches(uid))
                assertFalse(uid == db.setUid(second))
                val defaultUid = db.preferences()["defaultSetUid"]
                assertTrue(runCatching { db.saveSet(null, document.replace("\"id\":\"a\"", "\"id\":\"b\"")) }.isFailure)
                val rows = db.practiceOverrides()
                assertEquals(4, rows.size)
                assertEquals(4, rows.map { it["id"] }.distinct().size)
                for (id in listOf(first, second)) {
                    val members = rows.filter { it["setId"] == id }
                    val child = members.single { it["en"] == "Step" }
                    val steps = members.single { it["en"] == "Plan" }["steps"] as List<*>
                    assertEquals(2, steps.size)
                    assertEquals(listOf(7, 0), steps.map { (it as Map<*, *>)["tickSeconds"] })
                    assertTrue(steps.all { (it as Map<*, *>)["practiceId"] == child["id"] })
                }
                assertEquals(emptyList<String>(), db.preferences()["active"])
                DiaryBackup(db).exportTo { file.outputStream() }
                db.saveSet(first, """{"name":"Edited"}""")
                assertEquals(0, DiaryBackup(db).importFrom(file)["skipped"])
                val sets = db.preferences()["sets"] as List<*>
                assertEquals(2, sets.size)
                assertEquals(defaultUid, db.preferences()["defaultSetUid"])
                assertEquals(uid, db.setUid(first))
                assertTrue(sets.all { (it as Map<*, *>)["name"] == "Yoga" })
                assertEquals(rows, db.practiceOverrides())
                val firstStep = rows.first { it["setId"] == first && it["en"] == "Step" }["id"] as String
                db.setActive(firstStep, true)
                db.archiveSet(first)
                assertEquals(emptyList<String>(), db.preferences()["active"])
                assertEquals(1, (db.preferences()["sets"] as List<*>).size)
                assertEquals(2, db.practiceOverrides().count { it["archived"] == true })
            }
        } finally {
            context.deleteDatabase(name)
            file.delete()
        }
    }
}
