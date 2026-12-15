package dev.sadhana.sadhana

import android.test.InstrumentationTestCase
import java.io.File

@Suppress("DEPRECATION")
class PracticeSetsTest : InstrumentationTestCase() {
    private val name = "test_practice_sets.db"
    private val document = """
        {"version":1,"name":"Yoga","url":"https://example.org/yoga","description":"Morning",
         "practices":[
            {"id":"plan","ru":"План","en":"Plan","timed":true,"supportsTicks":false,"ticksByDefault":false,
             "source":"completion","coefficient":0,"steps":[{"practiceId":"a","seconds":60},{"practiceId":"a","seconds":120}]},
            {"id":"a","ru":"Шаг","en":"Step","timed":true,"supportsTicks":false,"ticksByDefault":false,
             "source":"minutes","coefficient":0.2,"steps":[]}
         ]}
    """.trimIndent()

    fun testImportIsAtomicAndSurvivesBackup() {
        val context = instrumentation.targetContext
        val file = File.createTempFile("set-test-", ".db", context.cacheDir)
        try {
            DiaryDatabase(context, name).use { db ->
                val first = db.saveSet(null, document)
                val second = db.saveSet(null, document)
                assertFalse(first == second)
                assertTrue(runCatching { db.saveSet(null, document.replace("\"id\":\"a\"", "\"id\":\"b\"")) }.isFailure)
                val rows = db.practiceOverrides()
                assertEquals(4, rows.size)
                assertEquals(4, rows.map { it["id"] }.distinct().size)
                for (id in listOf(first, second)) {
                    val members = rows.filter { it["setId"] == id }
                    val child = members.single { it["en"] == "Step" }
                    val steps = members.single { it["en"] == "Plan" }["steps"] as List<*>
                    assertEquals(2, steps.size)
                    assertTrue(steps.all { (it as Map<*, *>)["practiceId"] == child["id"] })
                }
                assertEquals(emptyList<String>(), db.preferences()["active"])
                DiaryBackup(db).exportTo { file.outputStream() }
                db.saveSet(first, """{"name":"Edited"}""")
                assertEquals(0, DiaryBackup(db).importFrom(file)["skipped"])
                val sets = db.preferences()["sets"] as List<*>
                assertEquals(2, sets.size)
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
