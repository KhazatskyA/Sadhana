package dev.sadhana.sadhana

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.util.Log
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone
import java.util.UUID
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

internal data class AlarmPractice(val id: String, val ru: String, val en: String) {
    init {
        require(id.isNotBlank() && ru.isNotBlank() && en.isNotBlank())
    }

    fun toMap() = mapOf("id" to id, "ru" to ru, "en" to en)
}

internal data class PracticeAlarm(
    val id: String,
    val minute: Int,
    val weekdays: Int,
    val enabled: Boolean,
    val practices: List<AlarmPractice>,
    val ringMinutes: Int = DEFAULT_RING_MINUTES,
    val sound: TimerSound = TimerSoundKind.FINISH.defaultSound
) {
    init {
        require(runCatching { UUID.fromString(id).toString() == id }.getOrDefault(false))
        require(minute in 0 until 24 * 60 && weekdays in 1..127)
        require(practices.isNotEmpty() && practices.distinctBy { it.id }.size == practices.size)
        require(ringMinutes in ringMinuteOptions && sound.kind == TimerSoundKind.FINISH)
    }

    // Bits 0 to 6 represent Monday to Sunday. Consider the same weekday next week.
    fun nextAfter(now: Long, zone: TimeZone = TimeZone.getDefault()): Long {
        val day = Calendar.getInstance(zone).apply {
            timeInMillis = now
            set(Calendar.HOUR_OF_DAY, 12)
        }
        repeat(8) {
            val weekday = (day.get(Calendar.DAY_OF_WEEK) + 5) % 7
            if (weekdays and (1 shl weekday) != 0) {
                val occurrence = (day.clone() as Calendar).apply {
                    set(Calendar.HOUR_OF_DAY, minute / 60)
                    set(Calendar.MINUTE, minute % 60)
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)
                }.timeInMillis
                if (occurrence > now) return occurrence
            }
            day.add(Calendar.DAY_OF_MONTH, 1)
        }
        error("No upcoming alarm occurrence")
    }

    fun toJson(): JSONObject = JSONObject()
        .put("minute", minute)
        .put("weekdays", weekdays)
        .put("enabled", enabled)
        .put("ringMinutes", ringMinutes)
        .put("sound", sound.id)
        .put("practices", JSONArray(practices.map { JSONObject(it.toMap()) }))

    fun toMap() = mapOf(
        "id" to id, "minute" to minute, "weekdays" to weekdays, "enabled" to enabled,
        "practiceIds" to practices.map { it.id }, "ringMinutes" to ringMinutes, "sound" to sound.id
    )

    companion object {
        const val PREFIX = "practice_alarm:"
        const val DEFAULT_RING_MINUTES = 1
        private val ringMinuteOptions = setOf(1, 2, 3, 5, 10)

        fun read(id: String, value: String): PracticeAlarm? = try {
            val alarm = JSONObject(value)
            val links = alarm.getJSONArray("practices")
            PracticeAlarm(
                id, alarm.getInt("minute"), alarm.getInt("weekdays"), alarm.getBoolean("enabled"),
                List(links.length()) { index ->
                    val practice = links.getJSONObject(index)
                    AlarmPractice(practice.getString("id"), practice.getString("ru"), practice.getString("en"))
                },
                if (alarm.has("ringMinutes")) alarm.getInt("ringMinutes") else DEFAULT_RING_MINUTES,
                if (alarm.has("sound")) requireNotNull(TimerSound.find(alarm.getString("sound")))
                else TimerSoundKind.FINISH.defaultSound
            )
        } catch (_: JSONException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        }
    }
}

internal object PracticeAlarmScheduler {
    const val OPEN_TODAY = "dev.sadhana.sadhana.OPEN_TODAY"
    const val OPEN_RINGING_ALARM = "dev.sadhana.sadhana.OPEN_RINGING_ALARM"
    private const val FIRE = "dev.sadhana.sadhana.PRACTICE_ALARM"
    private const val TOKEN = "token"
    private const val WHEN = "when"

    fun ensureScheduled(context: Context, database: DiaryDatabase) {
        if (state(context).getString(TOKEN, null) == null || operation(context) == null) {
            refresh(context, database)
        }
    }

    // Keep only the nearest deadline in AlarmManager. Several schedules may share it.
    // Call while holding the diary database lock so edits and delivery see the same data.
    fun refresh(context: Context, database: DiaryDatabase, now: Long = System.currentTimeMillis()) {
        val manager = context.getSystemService(AlarmManager::class.java)
        val next = if (WakeAlarm.canSchedule(context)) {
            upcoming(database, now).minOfOrNull { it.first }
        } else null
        val state = state(context)
        if (next == null) {
            state.edit().remove(TOKEN).apply()
            operation(context)?.let {
                manager.cancel(it)
                it.cancel()
            }
            return
        }
        val token = UUID.randomUUID().toString()
        val operation = PendingIntent.getBroadcast(
            context, 0, fireIntent(context).putExtra(TOKEN, token).putExtra(WHEN, next),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_CANCEL_CURRENT or PendingIntent.FLAG_ONE_SHOT
        )
        manager.setAlarmClock(AlarmManager.AlarmClockInfo(next, openToday(context)), operation)
        state.edit().putString(TOKEN, token).apply()
    }

    private data class Reminder(
        val alarm: PracticeAlarm,
        val names: List<String>,
        val compositeNames: List<String>,
        val russian: Boolean
    )

    private fun upcoming(database: DiaryDatabase, after: Long): List<Pair<Long, Reminder>> {
        val alarms = database.practiceAlarms().filter { it.enabled }
        if (alarms.isEmpty()) return emptyList()
        val overrides = database.practiceOverrides().associateBy { it["id"] }
        val russian = (database.setting("language") ?: Locale.getDefault().language) == "ru"
        val language = if (russian) "ru" else "en"
        return alarms.mapNotNull { alarm ->
            val names = mutableListOf<String>()
            val compositeNames = mutableListOf<String>()
            for (practice in alarm.practices) {
                val override = overrides[practice.id]
                val name = when {
                    override?.get("archived") == true -> continue
                    override != null -> override[language] as String
                    practice.id.startsWith("custom_") -> continue
                    russian -> practice.ru
                    else -> practice.en
                }
                if ((override?.get("steps") as? List<*>)?.isNotEmpty() == true) compositeNames.add(name)
                else names.add(name)
            }
            if (names.isEmpty() && compositeNames.isEmpty()) null
            else alarm.nextAfter(after) to Reminder(alarm, names, compositeNames, russian)
        }
    }

    fun openToday(context: Context, ringing: Boolean = false) = PendingIntent.getActivity(
        context, 0, Intent(context, MainActivity::class.java).apply {
            action = if (ringing) OPEN_RINGING_ALARM else OPEN_TODAY
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }, PendingIntent.FLAG_IMMUTABLE
    )

    private fun state(context: Context) = context.getSharedPreferences("practice_alarm_dispatch", Context.MODE_PRIVATE)
    private fun fireIntent(context: Context) = Intent(context, Receiver::class.java).setAction(FIRE)
    private fun operation(context: Context) = PendingIntent.getBroadcast(
        context, 0, fireIntent(context),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_ONE_SHOT
    )

    class Receiver : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val database = DiaryDatabase.open(context)
            try {
                synchronized(database) {
                    if (intent.action != FIRE) {
                        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) database.regularitySchedule()
                        refresh(context, database)
                        return
                    }
                    val token = intent.getStringExtra(TOKEN) ?: return
                    if (token != state(context).getString(TOKEN, null)) return
                    val scheduled = intent.getLongExtra(WHEN, 0)
                    val now = System.currentTimeMillis()
                    val due = if (scheduled in 1..now) {
                        upcoming(database, scheduled - 1).filter { it.first == scheduled }
                    } else emptyList()
                    refresh(context, database, now)
                    val startedAt = SystemClock.elapsedRealtime()
                    PracticeAlarmService.ring(context, due.map { (_, reminder) ->
                        RingingPracticeAlarm(
                            reminder.alarm.id, reminder.names, reminder.russian, reminder.alarm.sound,
                            startedAt + reminder.alarm.ringMinutes * 60_000L, reminder.compositeNames
                        )
                    })
                }
            } catch (exception: RuntimeException) {
                Log.e("PracticeAlarm", "Could not dispatch practice alarms", exception)
            }
        }
    }
}
