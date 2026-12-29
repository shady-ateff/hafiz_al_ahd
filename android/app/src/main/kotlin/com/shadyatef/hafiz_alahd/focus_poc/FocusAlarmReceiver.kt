package com.shadyatef.hafiz_alahd.focus_poc

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import android.util.Log
import androidx.core.content.ContextCompat

class FocusAlarmReceiver : BroadcastReceiver() {
    companion object {
        const val TAG = "FocusAlarmReceiver"
        const val ACTION_FIRE_ALARM = "com.shadyatef.hafiz_alahd.focus_poc.ACTION_FIRE_ALARM"
        const val EXTRA_SCHEDULE_ID = "extra_schedule_id"
        const val EXTRA_WARD_TITLE = "extra_ward_title"
        const val EXTRA_WARD_TYPE = "extra_ward_type"
        const val EXTRA_EXPECTED_TRIGGER_MILLIS = "extra_expected_trigger_millis"
        const val EXTRA_BOOT_GRACE_DISPATCHED = "extra_boot_grace_dispatched"
        private const val STALE_BROADCAST_WINDOW_MILLIS = 30 * 60 * 1000L
    }

    override fun onReceive(context: Context, intent: Intent?) {
        val scheduleId = intent?.getStringExtra(EXTRA_SCHEDULE_ID) ?: "default_schedule"
        val wardTitle = intent?.getStringExtra(EXTRA_WARD_TITLE) ?: "أذكار الصباح"
        val wardType = intent?.getStringExtra(EXTRA_WARD_TYPE) ?: "morningAdhkar"
        val fromBootGrace = intent?.getBooleanExtra(EXTRA_BOOT_GRACE_DISPATCHED, false) ?: false

        if (!FocusAlarmScheduler.isMasterEnabled(context)) {
            Log.i(TAG, "Master switch disabled -> ignoring focus alarm $scheduleId")
            return
        }

        val now = System.currentTimeMillis()
        val storedEntry = FocusAlarmScheduler.getScheduleEntry(context, scheduleId)
        val expectedTrigger = intent?.getLongExtra(EXTRA_EXPECTED_TRIGGER_MILLIS, 0L) ?: 0L
        val storedTrigger = storedEntry?.optLong("triggerAtMillis", 0L) ?: 0L
        val effectiveTrigger = if (expectedTrigger > 0L) expectedTrigger else storedTrigger

        if (effectiveTrigger > 0L &&
            !fromBootGrace &&
            (now - effectiveTrigger) > STALE_BROADCAST_WINDOW_MILLIS
        ) {
            Log.w(
                TAG,
                "Ignoring stale alarm broadcast for $scheduleId " +
                    "(effectiveTrigger=$effectiveTrigger, now=$now, ageMs=${now - effectiveTrigger})"
            )
            return
        }

        if (storedEntry != null &&
            expectedTrigger > 0L &&
            storedTrigger > now + 60_000L &&
            expectedTrigger < storedTrigger
        ) {
            Log.w(
                TAG,
                "Ignoring superseded alarm broadcast for $scheduleId " +
                    "(expectedTrigger=$expectedTrigger, storedTrigger=$storedTrigger)"
            )
            return
        }

        if (!fromBootGrace) {
            if (storedEntry != null) {
                val lastFired = storedEntry.optLong("lastFiredAtMillis", 0L)
                if (storedTrigger > 0L && lastFired >= storedTrigger && (now - lastFired) < 60_000L) {
                    Log.i(TAG, "Ignoring duplicate alarm trigger for $scheduleId (lastFired=$lastFired)")
                    return
                }
            }

            // Advance recurring schedule or purge stale one-off immediately, even when Flutter is closed
            FocusAlarmScheduler.onAlarmFired(context, scheduleId, now)
        }

        Log.i(TAG, "Alarm triggered for schedule: $scheduleId ($wardTitle, $wardType)")

        // Acquire a temporary WakeLock (max 10 seconds) to ensure foreground service starts
        val powerManager = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val wakeLock = powerManager?.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "hafiz_al_ahd:FocusAlarmWakeLock"
        )
        wakeLock?.acquire(10000L)

        try {
            val sessionId = "sched_${scheduleId}_${System.currentTimeMillis()}"
            val serviceIntent = Intent(context, FocusPoCService::class.java).apply {
                action = FocusPoCService.ACTION_START
                putExtra(FocusPoCService.EXTRA_WARD_TITLE, wardTitle)
                putExtra(FocusPoCService.EXTRA_WARD_TYPE, wardType)
                putExtra(FocusPoCService.EXTRA_SESSION_ID, sessionId)
            }

            ContextCompat.startForegroundService(context, serviceIntent)
            Log.i(TAG, "Started FocusPoCService from exact alarm for session $sessionId")

            // Notify Flutter isolate if running
            FocusPoCChannelHandler.notifyEvent(
                "onScheduleFired",
                mapOf(
                    "scheduleId" to scheduleId,
                    "sessionId" to sessionId,
                    "wardTitle" to wardTitle,
                    "wardType" to wardType
                )
            )
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start service from alarm receiver: ${e.message}", e)
        } finally {
            if (wakeLock?.isHeld == true) {
                try {
                    wakeLock.release()
                } catch (e: Exception) {
                    Log.w(TAG, "WakeLock release warning: ${e.message}")
                }
            }
        }
    }
}
