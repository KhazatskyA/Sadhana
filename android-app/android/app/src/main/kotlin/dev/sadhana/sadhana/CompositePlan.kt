package dev.sadhana.sadhana

import org.json.JSONArray
import org.json.JSONObject

/** Immutable snapshot shared by the activity and the alarm receiver. */
internal class CompositePlan(val russian: Boolean, val steps: List<Step>) {
    data class Step(val id: String, val title: String, val seconds: Int, val interval: Long?) {
        init {
            require(id.isNotBlank() && title.isNotBlank() && seconds > 0 && seconds % 60 == 0)
            require(interval == null || interval in 1..IntervalTickWave.MAX_INTERVAL_SECONDS)
        }
    }

    init { require(steps.isNotEmpty()) }

    data class Position(val index: Int, val offset: Long)

    fun position(elapsed: Long): Position {
        var offset = 0L
        for ((index, step) in steps.withIndex()) {
            if (elapsed < offset + step.seconds) return Position(index, offset)
            offset += step.seconds
        }
        return Position(steps.size, offset)
    }

    fun announcement(index: Int): String {
        if (index == steps.size) {
            val last = steps.last().title
            return if (russian) "Последняя практика «$last» завершена."
                else "The final practice, $last, is complete."
        }
        val name = steps[index].title
        return if (russian) "Начинаем практику «$name»." else "Starting $name."
    }

    fun encode(): String = JSONObject().put("russian", russian).put("steps", JSONArray(steps.map {
        JSONObject().put("id", it.id).put("title", it.title)
            .put("seconds", it.seconds).put("interval", it.interval)
    })).toString()

    companion object {
        fun decode(value: String): CompositePlan {
            val plan = JSONObject(value)
            val items = plan.getJSONArray("steps")
            return CompositePlan(plan.getBoolean("russian"), List(items.length()) {
                val item = items.getJSONObject(it)
                Step(item.getString("id"), item.getString("title"), item.getInt("seconds"),
                    item.optLong("interval").takeIf { seconds -> seconds > 0 })
            })
        }
    }
}
