package dev.sadhana.sadhana

import android.test.InstrumentationTestCase

@Suppress("DEPRECATION")
class PointsFormulaTest : InstrumentationTestCase() {
    private val databaseName = "test_points_formula.db"

    override fun tearDown() {
        instrumentation.targetContext.deleteDatabase(databaseName)
        super.tearDown()
    }

    fun testFormulasPersistWithoutChangingExistingEntries() {
        val context = instrumentation.targetContext
        context.deleteDatabase(databaseName)
        DiaryDatabase(context, databaseName).use { database ->
            assertEquals(emptyMap<String, Any>(), database.preferences()["formulas"])
            database.setActive("lesson_2", true)
            database.setFormula("lesson_2", "completion", 2.5)
            database.setFormula("running", "kilometers", 0.75)
            for (coefficient in listOf(-1.0, Double.NaN, Double.POSITIVE_INFINITY)) {
                try {
                    database.setFormula("lesson_2", "completion", coefficient)
                    fail("Invalid coefficient must be rejected")
                } catch (_: IllegalArgumentException) { }
            }
        }
        DiaryDatabase(context, databaseName).use { restored ->
            val preferences = restored.preferences()
            assertEquals(listOf("lesson_2"), preferences["active"])
            assertEquals(mapOf(
                "lesson_2" to mapOf("source" to "completion", "coefficient" to 2.5),
                "running" to mapOf("source" to "kilometers", "coefficient" to 0.75)
            ), preferences["formulas"])
            assertTrue(restored.days().isEmpty())
        }
    }
}
