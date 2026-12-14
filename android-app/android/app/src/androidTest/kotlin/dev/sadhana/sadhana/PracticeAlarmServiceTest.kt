package dev.sadhana.sadhana

import android.app.Notification
import android.app.NotificationManager
import android.content.Intent
import android.os.SystemClock
import android.test.InstrumentationTestCase
import java.util.UUID

@Suppress("DEPRECATION")
class PracticeAlarmServiceTest : InstrumentationTestCase() {
    fun testDeadlineLeavesReminderAndStopActionDismissesRinging() {
        val context = instrumentation.targetContext
        val manager = context.getSystemService(NotificationManager::class.java)
        val service = Intent(context, PracticeAlarmService::class.java)
        assertTrue("Allow notifications for the test app", PracticeAlarmService.notificationsEnabled(context, false))

        fun notification() = manager.activeNotifications.singleOrNull { it.id == 2 && it.tag == null }?.notification

        fun start(duration: Long) {
            val alarm = RingingPracticeAlarm(
                UUID.randomUUID().toString(), listOf("Test practice"), false, TimerSound.BELL,
                SystemClock.elapsedRealtime() + duration, compositeNames = listOf("Morning")
            )
            instrumentation.runOnMainSync { PracticeAlarmService.ring(context, listOf(alarm)) }
        }

        try {
            start(3_000)
            awaitState("The alarm must post a stop action while ringing") {
                notification()?.actions?.singleOrNull() != null
            }
            awaitState("After the deadline, leave a dismissible reminder without a stop action") {
                notification()?.let {
                    it.actions.isNullOrEmpty() &&
                        it.flags and Notification.FLAG_ONGOING_EVENT == 0 &&
                        it.extras.getString(Notification.EXTRA_TEXT) == "Morning, Test practice"
                } == true
            }

            start(10_000)
            awaitState("The next alarm must offer a stop action") {
                notification()?.actions?.singleOrNull() != null
            }
            notification()!!.actions.single().actionIntent.send()
            awaitState("The stop action must remove the ringing notification") { notification() == null }
        } finally {
            context.stopService(service)
            manager.cancel(2)
        }
    }

    private fun awaitState(message: String, ready: () -> Boolean) {
        val timeout = SystemClock.elapsedRealtime() + 5_000
        while (!ready() && SystemClock.elapsedRealtime() < timeout) {
            SystemClock.sleep(50)
        }
        assertTrue(message, ready())
    }
}
