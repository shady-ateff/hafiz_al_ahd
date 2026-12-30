package com.shadyatef.hafiz_alahd

import android.app.AlarmManager
import android.app.Application
import android.app.Notification
import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.test.core.app.ApplicationProvider
import es.antonborri.home_widget.HomeWidgetPlugin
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
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowAlarmManager
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class T2_0cTimeChangeAndBootRedTest {

    companion object {
        private const val FLUTTER_PREFS = "FlutterSharedPreferences"
        private const val SCHEDULED_NOTIFS_PREFS = "scheduled_notifications"
        private const val STICKY_ID = 8888
    }

    private lateinit var application: Application
    private lateinit var alarmManager: AlarmManager
    private lateinit var notificationManager: NotificationManager

    @Before
    fun setUp() {
        application = ApplicationProvider.getApplicationContext()
        alarmManager = application.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        ShadowAlarmManager.setCanScheduleExactAlarms(true)
        notificationManager =
            application.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        clearAllTestState()
    }

    @After
    fun tearDown() {
        clearAllTestState()
    }

    private fun clearAllTestState() {
        application.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
            .edit()
            .clear()
            .commit()
        application.getSharedPreferences(SCHEDULED_NOTIFS_PREFS, Context.MODE_PRIVATE)
            .edit()
            .clear()
            .commit()
        HomeWidgetPlugin.getData(application).edit().clear().commit()
        notificationManager.cancelAll()
        shadowOf(application).clearBroadcastIntents()
    }

    private fun resolveNonFocusAppReceivers(action: String): List<Class<out BroadcastReceiver>> {
        val intent = Intent(action)
        val resolveInfos = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            application.packageManager.queryBroadcastReceivers(
                intent,
                PackageManager.ResolveInfoFlags.of(0L),
            )
        } else {
            @Suppress("DEPRECATION")
            application.packageManager.queryBroadcastReceivers(intent, 0)
        }

        return resolveInfos
            .sortedByDescending { it.priority }
            .mapNotNull { it.activityInfo }
            .filter { info ->
                info.packageName == application.packageName &&
                    !info.name.contains("focus_poc")
            }
            .mapNotNull { info ->
                @Suppress("UNCHECKED_CAST")
                runCatching {
                    Class.forName(info.name) as Class<out BroadcastReceiver>
                }.getOrNull()
            }
    }

    private fun dispatchIntentToReceivers(intent: Intent, receivers: List<Class<out BroadcastReceiver>>) {
        for (clazz in receivers) {
            val receiver = clazz.getDeclaredConstructor().newInstance()
            receiver.onReceive(application, intent)
        }
    }

    private fun formatUtcLocalIso(epochMillis: Long): String {
        val fmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }
        return fmt.format(Date(epochMillis))
    }

    private fun buildFlnNotificationJson(id: Int, triggerAtMillis: Long, title: String): JSONObject {
        return JSONObject().apply {
            put("id", id)
            put("title", title)
            put("body", "إشعار مجدول")
            put("channelId", "prayer_channel_v10_iqama_sound")
            put("channelName", "إشعارات الصلاة")
            put("icon", "ic_stat_icon")
            put("iconResourceId", android.R.drawable.ic_lock_idle_alarm)
            put("scheduleMode", "exactAllowWhileIdle")
            put("scheduledDateTime", formatUtcLocalIso(triggerAtMillis))
            put("timeZoneName", "UTC")
            put("millisecondsSinceEpoch", triggerAtMillis)
            put("payload", "iqama_${id}_الظهر")
        }
    }

    @Test
    fun timeSetAndTimezoneChanged_clearScheduledUntilDateAndMarkRescheduleRequired() {
        val flutterPrefs = application.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        flutterPrefs.edit()
            .putString("flutter.scheduled_until_date", "2099-01-05T23:59:59.000")
            .putLong("flutter.last_known_timezone_offset_minutes", 120L)
            .commit()

        // 1. ACTION_TIME_SET (Intent.ACTION_TIME_CHANGED)
        val timeSetReceivers = resolveNonFocusAppReceivers(Intent.ACTION_TIME_CHANGED)
        assertTrue(
            "Expected at least one Prayer/Notification BroadcastReceiver registered for ACTION_TIME_SET",
            timeSetReceivers.isNotEmpty(),
        )
        dispatchIntentToReceivers(Intent(Intent.ACTION_TIME_CHANGED), timeSetReceivers)

        assertNull(
            "ACTION_TIME_SET must clear flutter.scheduled_until_date so Adhan/Prayer alarms reschedule on clock return",
            flutterPrefs.getString("flutter.scheduled_until_date", null),
        )

        // 2. Re-seed horizon and test ACTION_TIMEZONE_CHANGED
        flutterPrefs.edit()
            .putString("flutter.scheduled_until_date", "2099-01-05T23:59:59.000")
            .commit()

        val tzReceivers = resolveNonFocusAppReceivers(Intent.ACTION_TIMEZONE_CHANGED)
        assertTrue(
            "Expected at least one Prayer/Notification BroadcastReceiver registered for ACTION_TIMEZONE_CHANGED",
            tzReceivers.isNotEmpty(),
        )
        dispatchIntentToReceivers(Intent(Intent.ACTION_TIMEZONE_CHANGED), tzReceivers)

        assertNull(
            "ACTION_TIMEZONE_CHANGED must clear flutter.scheduled_until_date so Prayer schedules recompute",
            flutterPrefs.getString("flutter.scheduled_until_date", null),
        )
    }

    @Test
    fun stalePastPrayerOrNotificationTrigger_isDroppedInsteadOfFiringBurst() {
        val now = System.currentTimeMillis()

        val staleMillis = now - (3L * 3600L * 1000L) // 3 hours in the past (e.g. post +48h clock jump)
        val futureMillis = now + (3L * 3600L * 1000L) // 3 hours in the future

        // Seed FLN scheduled_notifications cache with one 3h-stale notification and one future notification
        val cachedArray = JSONArray().apply {
            put(buildFlnNotificationJson(26123012, staleMillis, "إقامة صلاة الظهر"))
            put(buildFlnNotificationJson(26123022, futureMillis, "إقامة صلاة العصر"))
        }
        application.getSharedPreferences(SCHEDULED_NOTIFS_PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(SCHEDULED_NOTIFS_PREFS, cachedArray.toString())
            .commit()

        val bootReceivers = resolveNonFocusAppReceivers(Intent.ACTION_BOOT_COMPLETED)
        dispatchIntentToReceivers(Intent(Intent.ACTION_BOOT_COMPLETED), bootReceivers)

        val staleCutoff = now - (15L * 60L * 1000L)
        val armedAlarms = shadowOf(alarmManager).scheduledAlarms
        assertTrue(
            "Future notification must stay armed after BOOT_COMPLETED",
            armedAlarms.any { it.triggerAtTime > now },
        )
        assertFalse(
            "Stale 3h-old notification must NEVER be re-armed into AlarmManager to fire in a burst",
            armedAlarms.any { it.triggerAtTime <= staleCutoff },
        )

        // Also assert PrayerUpdateReceiver ignores stale next_prayer_millis in the past
        val staleUpdateIntent = Intent(application, PrayerUpdateReceiver::class.java).apply {
            putExtra("next_prayer_name", "الفجر")
            putExtra("next_prayer_time", "05:13 ص")
            putExtra("next_prayer_millis", staleMillis)
            putExtra("notification_id", STICKY_ID)
        }
        PrayerUpdateReceiver().onReceive(application, staleUpdateIntent)

        assertNull(
            "PrayerUpdateReceiver must drop stale past prayer triggers instead of posting notification 8888",
            shadowOf(notificationManager).getNotification(STICKY_ID),
        )
    }

    @Test
    fun bootCompleted_restoresPersistentNotification8888WhenEnabled_andSkipsWhenDisabled() {
        val now = System.currentTimeMillis()
        val futurePrayerMillis = now + (2L * 3600L * 1000L)

        HomeWidgetPlugin.getData(application).edit()
            .putString("next_prayer_name", "العصر")
            .putString("next_prayer_time", "03:15 م")
            .putLong("next_prayer_millis", futurePrayerMillis)
            .putString("fajr_time", "05:13 ص")
            .putString("dhuhr_time", "12:00 م")
            .putString("asr_time", "03:15 م")
            .putString("maghrib_time", "05:30 م")
            .putString("isha_time", "07:00 م")
            .putBoolean("sticky_notification_enabled", true)
            .commit()

        val flutterPrefs = application.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        flutterPrefs.edit()
            .putBoolean("flutter.sticky_notification_enabled", true)
            .commit()

        // 1. Enabled on BOOT_COMPLETED -> must restore ongoing notification 8888
        val bootReceivers = resolveNonFocusAppReceivers(Intent.ACTION_BOOT_COMPLETED)
        dispatchIntentToReceivers(Intent(Intent.ACTION_BOOT_COMPLETED), bootReceivers)

        val restored = shadowOf(notificationManager).getNotification(STICKY_ID)
        assertNotNull(
            "BOOT_COMPLETED must restore ongoing sticky notification ID 8888 when enabled",
            restored,
        )
        assertTrue(
            "Restored notification 8888 must have FLAG_ONGOING_EVENT set",
            ((restored?.flags ?: 0) and Notification.FLAG_ONGOING_EVENT) != 0,
        )

        // 2. Disabled on BOOT_COMPLETED -> must NOT restore notification 8888
        notificationManager.cancelAll()
        HomeWidgetPlugin.getData(application).edit()
            .putBoolean("sticky_notification_enabled", false)
            .commit()
        flutterPrefs.edit()
            .putBoolean("flutter.sticky_notification_enabled", false)
            .commit()

        dispatchIntentToReceivers(Intent(Intent.ACTION_BOOT_COMPLETED), bootReceivers)
        assertNull(
            "BOOT_COMPLETED must NOT post notification 8888 when sticky notification is disabled",
            shadowOf(notificationManager).getNotification(STICKY_ID),
        )
    }
}
