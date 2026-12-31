package com.shadyatef.hafiz_alahd

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver
import es.antonborri.home_widget.HomeWidgetPlugin
import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZonedDateTime

/**
 * Handles system time/timezone changes and device boot/app-replace events for
 * Adhan/Prayer scheduling horizon invalidation, stale notification pruning, and
 * ongoing notification 8888 restoration.
 */
class PrayerTimeChangeAndBootReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "PrayerTimeBootReceiver"
        private const val FLUTTER_PREFS = "FlutterSharedPreferences"
        private const val KEY_SCHEDULED_UNTIL = "flutter.scheduled_until_date"
        private const val KEY_NEEDS_RESCHEDULE = "flutter.adhan_needs_reschedule"
        private const val SCHEDULED_NOTIFS_PREFS = "scheduled_notifications"
        private const val STALE_GRACE_MILLIS = 15L * 60L * 1000L
        private const val STICKY_ID = 8888
    }

    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        val nowMillis = System.currentTimeMillis()
        Log.i(TAG, "Received system broadcast: $action")

        when (action) {
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED -> {
                handleTimeOrTimezoneChanged(context, nowMillis)
            }
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            "android.intent.action.QUICKBOOT_POWERON",
            "com.htc.intent.action.QUICKBOOT_POWERON" -> {
                handleBootOrPackageReplaced(context, nowMillis)
            }
        }
    }

    private fun handleTimeOrTimezoneChanged(context: Context, nowMillis: Long) {
        val flutterPrefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        flutterPrefs.edit()
            .remove(KEY_SCHEDULED_UNTIL)
            .putBoolean(KEY_NEEDS_RESCHEDULE, true)
            .commit()

        pruneStaleScheduledNotifications(context, nowMillis)
        restoreOrCancelStickyNotification(context, nowMillis)
    }

    private fun handleBootOrPackageReplaced(context: Context, nowMillis: Long) {
        pruneStaleScheduledNotifications(context, nowMillis)
        restoreOrCancelStickyNotification(context, nowMillis)
    }

    private fun pruneStaleScheduledNotifications(context: Context, nowMillis: Long) {
        val prefs = context.getSharedPreferences(SCHEDULED_NOTIFS_PREFS, Context.MODE_PRIVATE)
        val rawJson = prefs.getString(SCHEDULED_NOTIFS_PREFS, null) ?: return

        try {
            val array = JSONArray(rawJson)
            val retained = JSONArray()
            val staleCutoff = nowMillis - STALE_GRACE_MILLIS
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            var removedCount = 0

            for (i in 0 until array.length()) {
                val item = array.optJSONObject(i) ?: continue
                if (hasRepeatSchedule(item)) {
                    retained.put(item)
                    continue
                }

                val triggerMillis = resolveTriggerEpochMillis(item)
                if (triggerMillis != null && triggerMillis <= staleCutoff) {
                    removedCount++
                    val notifId = item.optInt("id", -1)
                    if (notifId >= 0 && alarmManager != null) {
                        cancelPendingFlnAlarm(context, alarmManager, notifId)
                    }
                } else {
                    retained.put(item)
                }
            }

            if (removedCount > 0) {
                prefs.edit()
                    .putString(SCHEDULED_NOTIFS_PREFS, retained.toString())
                    .commit()
                Log.i(TAG, "Pruned $removedCount stale scheduled notifications (cutoff=$staleCutoff)")
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed pruning stale scheduled notifications: ${e.message}", e)
        }
    }

    private fun hasRepeatSchedule(item: JSONObject): Boolean {
        return !item.isNull("repeatInterval") ||
            !item.isNull("repeatIntervalMilliseconds") ||
            !item.isNull("matchDateTimeComponents")
    }

    private fun resolveTriggerEpochMillis(item: JSONObject): Long? {
        val scheduledDateTime = item.optString("scheduledDateTime", "")
        val timeZoneName = item.optString("timeZoneName", "")
        if (scheduledDateTime.isNotBlank() && timeZoneName.isNotBlank()) {
            try {
                return ZonedDateTime.of(
                    LocalDateTime.parse(scheduledDateTime),
                    ZoneId.of(timeZoneName),
                ).toInstant().toEpochMilli()
            } catch (_: Exception) {
                // Fall back to millisecondsSinceEpoch if unparseable
            }
        }
        if (item.has("millisecondsSinceEpoch") && !item.isNull("millisecondsSinceEpoch")) {
            val epochMs = item.optLong("millisecondsSinceEpoch", -1L)
            if (epochMs > 0L) return epochMs
        }
        return null
    }

    private fun cancelPendingFlnAlarm(
        context: Context,
        alarmManager: AlarmManager,
        notificationId: Int,
    ) {
        try {
            val intent = Intent(context, ScheduledNotificationReceiver::class.java)
            val flags = PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
            val existing = PendingIntent.getBroadcast(context, notificationId, intent, flags)
            if (existing != null) {
                alarmManager.cancel(existing)
                existing.cancel()
            }
        } catch (e: Exception) {
            Log.w(TAG, "Failed cancelling pending FLN alarm #$notificationId: ${e.message}")
        }
    }

    private fun restoreOrCancelStickyNotification(context: Context, nowMillis: Long) {
        if (!PrayerUpdateReceiver.isStickyNotificationEnabled(context)) {
            PrayerUpdateReceiver.cancelStickyCountdownNotification(context, STICKY_ID)
            return
        }

        val widgetData = HomeWidgetPlugin.getData(context)
        val nextPrayerName = widgetData.getString("next_prayer_name", null)
        val nextPrayerTime = widgetData.getString("next_prayer_time", null)
        val nextPrayerMillis = widgetData.getLong("next_prayer_millis", 0L)

        if (nextPrayerName.isNullOrBlank() ||
            nextPrayerTime.isNullOrBlank() ||
            nextPrayerMillis <= nowMillis
        ) {
            if (nextPrayerMillis > 0L && nextPrayerMillis <= nowMillis) {
                PrayerUpdateReceiver.cancelStickyCountdownNotification(context, STICKY_ID)
            }
            return
        }

        PrayerUpdateReceiver.postStickyNotificationIfValid(
            context = context,
            notificationId = STICKY_ID,
            notificationTitle = "الصلاة القادمة: $nextPrayerName",
            notificationBody = "متبقي على رفع الأذان",
            nextPrayerMillis = nextPrayerMillis,
        )
    }
}
