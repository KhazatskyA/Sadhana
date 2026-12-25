package dev.sadhana.sadhana

import org.json.JSONArray
import org.json.JSONObject

/** Immutable snapshot shared by the activity and the alarm receiver. */
internal class CompositePlan(val russian: Boolean, val steps: List<Step>) {
    /**
     * An [open] step has no length: it lasts until the person moves on. A step
     * cut short by «Дальше» keeps the seconds it actually took, possibly 0.
     */
    data class Step(
        val id: String, val title: String, val seconds: Int, val interval: Long?,
        val open: Boolean = false, val skipped: Boolean = false
    ) {
        init {
            require(id.isNotBlank() && title.isNotBlank() && seconds >= 0)
            require(!open || seconds == 0)
            require(interval == null || interval in 1..IntervalTickWave.MAX_INTERVAL_SECONDS)
        }
    }

    init { require(steps.isNotEmpty()) }

    data class Position(val index: Int, val offset: Long)

    fun position(elapsed: Long): Position {
        var offset = 0L
        for ((index, step) in steps.withIndex()) {
            if (step.open || elapsed < offset + step.seconds) return Position(index, offset)
            offset += step.seconds
        }
        return Position(steps.size, offset)
    }

    fun announcement(index: Int): String {
        if (index == steps.size) {
            if (steps.last().skipped) return if (russian) "Занятие завершено." else "Session complete."
            val last = steps.last().title
            return if (russian) "Последняя практика «$last» завершена."
                else "The final practice, $last, is complete."
        }
        val name = steps[index].title
        if (steps[index].open) {
            return if (russian) "Начинаем практику «$name». Когда закончите, нажмите «Выполнено». Для пропуска нажмите «Дальше» и выберите «Пропустить»."
                else "Starting $name. Tap Done when finished. To skip, tap Next and choose Skip."
        }
        return if (russian) "Начинаем практику «$name»." else "Starting $name."
    }

    /** Ignore a late tap if the timer has already moved on to the next step. */
    fun advance(elapsed: Long, expectedIndex: Int, skipped: Boolean): CompositePlan {
        val (index, offset) = position(elapsed)
        if (index != expectedIndex || index >= steps.size) return this
        val taken = (elapsed - offset).coerceIn(0, Int.MAX_VALUE.toLong()).toInt()
        return CompositePlan(russian, steps.mapIndexed { i, step ->
            if (i == index) step.copy(seconds = taken, open = false, skipped = skipped) else step
        })
    }

    fun encode(): String = JSONObject().put("russian", russian).put("steps", JSONArray(steps.map {
        JSONObject().put("id", it.id).put("title", it.title)
            .put("seconds", it.seconds).put("interval", it.interval).put("open", it.open)
            .put("skipped", it.skipped)
    })).toString()

    companion object {
        fun decode(value: String): CompositePlan {
            val plan = JSONObject(value)
            val items = plan.getJSONArray("steps")
            return CompositePlan(plan.getBoolean("russian"), List(items.length()) {
                val item = items.getJSONObject(it)
                Step(item.getString("id"), item.getString("title"), item.getInt("seconds"),
                    item.optLong("interval").takeIf { seconds -> seconds > 0 }, item.optBoolean("open"),
                    item.optBoolean("skipped"))
            })
        }
    }
}
