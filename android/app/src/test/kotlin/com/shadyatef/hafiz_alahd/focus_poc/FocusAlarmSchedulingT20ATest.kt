package com.shadyatef.hafiz_alahd.focus_poc

import android.app.AlarmManager
import android.app.Application
import android.content.Context
import android.content.Intent
import androidx.test.core.app.ApplicationProvider
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.util.Calendar

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class FocusAlarmSchedulingT20ATest {

    companion object {
        private const val SCHEDULE_PREFS = "focus_native_schedules_prefs"
    }

    private lateinit var application: Application
    private lateinit var alarmManager: AlarmManager

    @Before
    fun setUp() {
        application = ApplicationProvider.getApplicationContext()
        alarmManager = application.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        FocusAlarmScheduler.setMasterEnabled(application, true)
        clearSchedulePrefs()
        shadowOf(application).clearBroadcastIntents()
        while (shadowOf(application).nextStartedService != null) {}
        resetFocusPoCServiceIfRunning()
    }

    @After
    fun tearDown() {
        resetFocusPoCServiceIfRunning()
        clearSchedulePrefs()
        FocusAlarmScheduler.setMasterEnabled(application, true)
    }

    private fun clearSchedulePrefs() {
        application.getSharedPreferences(SCHEDULE_PREFS, Context.MODE_PRIVATE)
            .edit()
            .clear()
            .commit()
    }

    private fun seedSchedulePref(
        scheduleId: String,
        triggerAtMillis: Long,
        wardTitle: String = "ورد القرآن",
        wardType: String = "quran",
    ) {
        val entry = JSONObject().apply {
            put("scheduleId", scheduleId)
            put("triggerAtMillis", triggerAtMillis)
            put("wardTitle", wardTitle)
            put("wardType", wardType)
        }
        application.getSharedPreferences(SCHEDULE_PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(scheduleId, entry.toString())
            .commit()
    }

    private fun resetFocusPoCServiceIfRunning() {
        if (FocusPoCService.isRunning) {
            val controller = Robolectric.buildService(FocusPoCService::class.java).create()
            val stopIntent = Intent(application, FocusPoCService::class.java).apply {
                action = FocusPoCService.ACTION_STOP
            }
            controller.get().onStartCommand(stopIntent, 0, 0)
            controller.destroy()
        }
    }

    @Test
    fun scheduleExactAlarm_rejectsPastTriggerTimestamp() {
        val pastTrigger = System.currentTimeMillis() - 60_000L

        val scheduled = FocusAlarmScheduler.scheduleExactAlarm(
            application,
            "past_1",
            pastTrigger,
            "ورد القرآن",
            "quran",
        )

        assertFalse("scheduleExactAlarm must return false for past timestamps", scheduled)
        assertNull(
            "AlarmManager must not schedule an alarm in the past",
            shadowOf(alarmManager).nextScheduledAlarm,
        )
    }

    @Test
    fun focusAlarmReceiver_clearsOrAdvancesStaleTriggerInPrefs() {
        val now = System.currentTimeMillis()
        seedSchedulePref(
            scheduleId = "sched_fired",
            triggerAtMillis = now - 5_000L,
            wardTitle = "ورد القرآن",
            wardType = "quran",
        )

        val fireIntent = Intent(application, FocusAlarmReceiver::class.java).apply {
            action = FocusAlarmReceiver.ACTION_FIRE_ALARM
            putExtra(FocusAlarmReceiver.EXTRA_SCHEDULE_ID, "sched_fired")
            putExtra(FocusAlarmReceiver.EXTRA_WARD_TITLE, "ورد القرآن")
            putExtra(FocusAlarmReceiver.EXTRA_WARD_TYPE, "quran")
        }

        FocusAlarmReceiver().onReceive(application, fireIntent)

        val prefs = application.getSharedPreferences(SCHEDULE_PREFS, Context.MODE_PRIVATE)
        val updatedRaw = prefs.getString("sched_fired", null)
        if (updatedRaw != null) {
            val updatedTrigger = JSONObject(updatedRaw).getLong("triggerAtMillis")
            assertTrue(
                "Fired schedule must either be removed or advanced strictly into the future (got $updatedTrigger <= $now)",
                updatedTrigger > now,
            )
        }
    }

    @Test
    fun timeOrTimezoneChanged_within30MinOfPastTrigger_neverReFiresAlarm() {
        val now = System.currentTimeMillis()
        seedSchedulePref(
            scheduleId = "sched_recent",
            triggerAtMillis = now - 5 * 60 * 1000L,
            wardTitle = "أذكار الصباح",
            wardType = "morningAzkar",
        )

        FocusBootReceiver().onReceive(application, Intent(Intent.ACTION_TIMEZONE_CHANGED))
        FocusBootReceiver().onReceive(application, Intent(Intent.ACTION_TIME_CHANGED))

        val firedBroadcasts = shadowOf(application).broadcastIntents.filter {
            it.action == FocusAlarmReceiver.ACTION_FIRE_ALARM
        }
        assertTrue(
            "TIMEZONE_CHANGED / TIME_CHANGED must never immediately re-fire a past trigger (fired ${firedBroadcasts.size}x)",
            firedBroadcasts.isEmpty(),
        )
    }

    @Test
    fun bootCompleted_withScheduleExpiredOver48Hours_neverSchedulesInThePast() {
        val now = System.currentTimeMillis()
        seedSchedulePref(
            scheduleId = "sched_old",
            triggerAtMillis = now - 50 * 60 * 60 * 1000L,
            wardTitle = "ورد القرآن",
            wardType = "quran",
        )

        FocusBootReceiver().onReceive(application, Intent(Intent.ACTION_BOOT_COMPLETED))

        val scheduledAlarms = shadowOf(alarmManager).scheduledAlarms
        for (alarm in scheduledAlarms) {
            assertTrue(
                "BOOT_COMPLETED must never schedule an alarm in the past (triggerAtTime=${alarm.triggerAtTime} <= now=$now)",
                alarm.triggerAtTime > now,
            )
        }
    }

    @Test
    fun focusPoCService_nullIntent_doesNotStartSession() {
        val controller = Robolectric.buildService(FocusPoCService::class.java).create()
        assertFalse("Precondition: FocusPoCService should not be running", FocusPoCService.isRunning)

        controller.get().onStartCommand(null, 0, 1)

        assertFalse(
            "FocusPoCService.onStartCommand(null, ...) must NOT start a Focus session",
            FocusPoCService.isRunning,
        )
        controller.destroy()
    }

    @Test
    fun masterDisabled_blocksReceiverAndBootRescheduling() {
        val now = System.currentTimeMillis()
        val cal = Calendar.getInstance().apply { timeInMillis = now }
        val entry = JSONObject().apply {
            put("scheduleId", "sched_disabled_master")
            put("triggerAtMillis", now + 60_000L)
            put("wardTitle", "ورد القرآن")
            put("wardType", "quranReading")
            put("hour", cal.get(Calendar.HOUR_OF_DAY))
            put("minute", cal.get(Calendar.MINUTE))
            put("daysOfWeek", JSONArray(listOf(1, 2, 3, 4, 5, 6, 7)))
        }
        application.getSharedPreferences(SCHEDULE_PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString("sched_disabled_master", entry.toString())
            .commit()

        FocusAlarmScheduler.setMasterEnabled(application, false)

        FocusBootReceiver().onReceive(application, Intent(Intent.ACTION_BOOT_COMPLETED))
        assertTrue(
            "Boot receiver must not schedule alarms while masterEnabled is false",
            shadowOf(alarmManager).scheduledAlarms.isEmpty(),
        )

        val fireIntent = Intent(application, FocusAlarmReceiver::class.java).apply {
            action = FocusAlarmReceiver.ACTION_FIRE_ALARM
            putExtra(FocusAlarmReceiver.EXTRA_SCHEDULE_ID, "sched_disabled_master")
            putExtra(FocusAlarmReceiver.EXTRA_WARD_TITLE, "ورد القرآن")
            putExtra(FocusAlarmReceiver.EXTRA_WARD_TYPE, "quranReading")
        }
        FocusAlarmReceiver().onReceive(application, fireIntent)

        assertNull(
            "FocusAlarmReceiver must not start FocusPoCService when masterEnabled is false",
            shadowOf(application).nextStartedService,
        )
        assertFalse(FocusPoCService.isRunning)
    }

    @Test
    fun recurringAlarm_advancesToNextValidWeekday_afterFiring() {
        val now = System.currentTimeMillis()
        val cal = Calendar.getInstance().apply {
            timeInMillis = now - 60_000L
        }
        val hour = cal.get(Calendar.HOUR_OF_DAY)
        val minute = cal.get(Calendar.MINUTE)
        val calDay = cal.get(Calendar.DAY_OF_WEEK)
        val todayIso = if (calDay == Calendar.SUNDAY) 7 else calDay - 1
        // Next valid weekday is 3 days after today (must skip intermediate days instead of +24h)
        val targetIso = ((todayIso - 1 + 3) % 7) + 1

        val entry = JSONObject().apply {
            put("scheduleId", "sched_recurring")
            put("triggerAtMillis", now - 5_000L)
            put("wardTitle", "ورد القرآن")
            put("wardType", "quranReading")
            put("hour", hour)
            put("minute", minute)
            put("daysOfWeek", JSONArray(listOf(todayIso, targetIso)))
        }
        application.getSharedPreferences(SCHEDULE_PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString("sched_recurring", entry.toString())
            .commit()

        val fireIntent = Intent(application, FocusAlarmReceiver::class.java).apply {
            action = FocusAlarmReceiver.ACTION_FIRE_ALARM
            putExtra(FocusAlarmReceiver.EXTRA_SCHEDULE_ID, "sched_recurring")
            putExtra(FocusAlarmReceiver.EXTRA_WARD_TITLE, "ورد القرآن")
            putExtra(FocusAlarmReceiver.EXTRA_WARD_TYPE, "quranReading")
        }
        FocusAlarmReceiver().onReceive(application, fireIntent)

        val rawUpdated = application.getSharedPreferences(SCHEDULE_PREFS, Context.MODE_PRIVATE)
            .getString("sched_recurring", null)
        assertNotNull("Recurring schedule entry must remain persisted after firing", rawUpdated)
        val updated = JSONObject(rawUpdated!!)
        val nextTrigger = updated.getLong("triggerAtMillis")
        assertTrue("Next trigger must be strictly in the future", nextTrigger > now)
        assertTrue("lastFiredAtMillis must be recorded", updated.getLong("lastFiredAtMillis") >= now)

        val nextCal = Calendar.getInstance().apply { timeInMillis = nextTrigger }
        val nextCalDay = nextCal.get(Calendar.DAY_OF_WEEK)
        val nextIso = if (nextCalDay == Calendar.SUNDAY) 7 else nextCalDay - 1
        assertEquals("Next trigger must land on the next valid weekday", targetIso, nextIso)
        assertEquals(hour, nextCal.get(Calendar.HOUR_OF_DAY))
        assertEquals(minute, nextCal.get(Calendar.MINUTE))

        val scheduledAlarms = shadowOf(alarmManager).scheduledAlarms
        assertTrue(
            "AlarmManager must hold the rescheduled future occurrence",
            scheduledAlarms.any { it.triggerAtTime == nextTrigger },
        )
    }
}
