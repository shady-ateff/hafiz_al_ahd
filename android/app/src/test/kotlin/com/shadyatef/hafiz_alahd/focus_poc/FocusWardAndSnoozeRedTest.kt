package com.shadyatef.hafiz_alahd.focus_poc

import android.app.Application
import android.content.Context
import android.content.Intent
import android.os.Looper
import android.os.SystemClock
import androidx.test.core.app.ApplicationProvider
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.LooperMode
import org.robolectric.shadows.ShadowSystemClock
import java.util.Calendar
import java.util.concurrent.TimeUnit

@RunWith(RobolectricTestRunner::class)
@Config(
    sdk = [34],
    application = Application::class,
    instrumentedPackages = ["com.shadyatef.hafiz_alahd.focus_poc"],
)
class FocusWardAndSnoozeRedTest {

    companion object {
        private const val SCHEDULE_PREFS = "focus_native_schedules_prefs"
    }

    private lateinit var application: Application

    @Before
    fun setUp() {
        application = ApplicationProvider.getApplicationContext()
        FocusAlarmScheduler.setMasterEnabled(application, true)
        clearSchedulePrefs()
        shadowOf(application).clearBroadcastIntents()
        while (shadowOf(application).nextStartedService != null) {}
        resetFocusPoCServiceIfRunning()
    }

    @After
    fun tearDown() {
        shadowOf(Looper.getMainLooper()).idle()
        resetFocusPoCServiceIfRunning()
        shadowOf(Looper.getMainLooper()).idle()
        clearSchedulePrefs()
        FocusAlarmScheduler.setMasterEnabled(application, true)
    }

    private fun clearSchedulePrefs() {
        application.getSharedPreferences(SCHEDULE_PREFS, Context.MODE_PRIVATE)
            .edit()
            .clear()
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
    fun focusPoCService_activeWardTitle_matchesStartedSessionNotDefaultMorningAdhkar() {
        val controller = Robolectric.buildService(FocusPoCService::class.java).create()
        val service = controller.get()

        val startIntent = Intent(application, FocusPoCService::class.java).apply {
            action = FocusPoCService.ACTION_START
            putExtra(FocusPoCService.EXTRA_WARD_TITLE, "ورد القرآن الكريم")
            putExtra("extra_ward_type", "quranReading")
            putExtra(FocusPoCService.EXTRA_SESSION_ID, "sess_quran_1")
        }

        service.onStartCommand(startIntent, 0, 1)

        val status = FocusPoCService.getDetailedStatus()
        assertEquals(
            "getDetailedStatus()['wardTitle'] must match the started Quran session, not default 'أذكار الصباح'",
            "ورد القرآن الكريم",
            status["wardTitle"],
        )
        assertEquals(
            "FocusPoCService.currentWardTitle must match the started session",
            "ورد القرآن الكريم",
            FocusPoCService.currentWardTitle,
        )

        controller.destroy()
    }

    @Test
    @LooperMode(LooperMode.Mode.LEGACY)
    fun focusPoCService_snoozeRemaining_immuneToBackwardClockJump() {
        val t0Millis = 1_767_000_000_000L // 2025-12-29 epoch ms
        SystemClock.setCurrentTimeMillis(t0Millis)

        val controller = Robolectric.buildService(FocusPoCService::class.java).create()
        val service = controller.get()

        val startIntent = Intent(application, FocusPoCService::class.java).apply {
            action = FocusPoCService.ACTION_START
            putExtra(FocusPoCService.EXTRA_WARD_TITLE, "ورد القرآن الكريم")
            putExtra(FocusPoCService.EXTRA_SESSION_ID, "sess_snooze_1")
        }
        service.onStartCommand(startIntent, 0, 1)

        val snoozeIntent = Intent(application, FocusPoCService::class.java).apply {
            action = FocusPoCService.ACTION_SNOOZE
            putExtra(FocusPoCService.EXTRA_SNOOZE_MINUTES, 5)
        }
        service.onStartCommand(snoozeIntent, 0, 2)

        val elapsedAtSnooze = SystemClock.elapsedRealtime()

        // Advance monotonic elapsedRealtime by 10 seconds
        ShadowSystemClock.advanceBy(10, TimeUnit.SECONDS)
        // Roll wall-clock System.currentTimeMillis BACKWARD by 48 hours independently
        val rolledBackWallMillis = (t0Millis + 10_000L) - (48L * 3600L * 1000L)
        ShadowSystemClock.setNanoTime(rolledBackWallMillis * 1_000_000L)

        assertEquals(
            "Precondition: elapsedRealtime should advance strictly by 10s",
            elapsedAtSnooze + 10_000L,
            SystemClock.elapsedRealtime(),
        )
        val wallAfterRollback = ShadowSystemClock.currentTimeMillis()
        assertTrue(
            "Precondition: wall clock should jump backward ~48h (shadowWall=$wallAfterRollback, rolledBack=$rolledBackWallMillis, t0=$t0Millis)",
            wallAfterRollback < t0Millis,
        )

        val status = FocusPoCService.getDetailedStatus()
        val exposedRemainingSec = (status["snoozeRemainingSeconds"] as? Number)?.toLong()
        val remainingSec: Long = if (exposedRemainingSec != null) {
            exposedRemainingSec
        } else {
            val monotonicField = FocusPoCService::class.java.declaredFields.firstOrNull {
                it.name == "snoozeUntilElapsedMillis" ||
                    it.name == "snoozeUntilElapsedRealtimeMillis"
            }
            if (monotonicField != null) {
                monotonicField.isAccessible = true
                (monotonicField.getLong(service) - SystemClock.elapsedRealtime()) / 1000L
            } else {
                val wallField = FocusPoCService::class.java.getDeclaredField("snoozeUntilMillis").apply {
                    isAccessible = true
                }
                (wallField.getLong(service) - ShadowSystemClock.currentTimeMillis()) / 1000L
            }
        }

        assertTrue(
            "Remaining snooze duration must stay <= 300s (expected ~290s) even after -48h wall-clock jump, got ${remainingSec}s",
            remainingSec in 250L..300L,
        )

        controller.destroy()
    }

    @Test
    fun focusAlarmReceiver_ignoresStaleBroadcastAfterTwoDayForwardJump() {
        val now = 1_767_000_000_000L
        SystemClock.setCurrentTimeMillis(now)

        val staleTriggerMillis = now - (48L * 3600L * 1000L)
        val cal = Calendar.getInstance().apply { timeInMillis = staleTriggerMillis }
        val entry = JSONObject().apply {
            put("scheduleId", "sched_forward_jump")
            put("triggerAtMillis", staleTriggerMillis)
            put("wardTitle", "ورد القرآن الكريم")
            put("wardType", "quranReading")
            put("lastFiredAtMillis", 0L)
            put("hour", cal.get(Calendar.HOUR_OF_DAY))
            put("minute", cal.get(Calendar.MINUTE))
            put("daysOfWeek", JSONArray(listOf(1, 2, 3, 4, 5, 6, 7)))
        }
        application.getSharedPreferences(SCHEDULE_PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString("sched_forward_jump", entry.toString())
            .commit()

        val fireIntent = Intent(application, FocusAlarmReceiver::class.java).apply {
            action = FocusAlarmReceiver.ACTION_FIRE_ALARM
            putExtra(FocusAlarmReceiver.EXTRA_SCHEDULE_ID, "sched_forward_jump")
            putExtra(FocusAlarmReceiver.EXTRA_WARD_TITLE, "ورد القرآن الكريم")
            putExtra(FocusAlarmReceiver.EXTRA_WARD_TYPE, "quranReading")
            putExtra("extra_trigger_at_millis", staleTriggerMillis)
        }

        FocusAlarmReceiver().onReceive(application, fireIntent)

        assertNull(
            "FocusPoCService must NOT start for a stale 24h+ alarm broadcast after a 2-day forward clock jump",
            shadowOf(application).nextStartedService,
        )
        assertFalse(FocusPoCService.isRunning)
    }
}
