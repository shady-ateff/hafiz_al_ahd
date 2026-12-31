package com.shadyatef.hafiz_alahd

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.os.Build
import androidx.core.app.NotificationCompat
import es.antonborri.home_widget.HomeWidgetPlugin
import java.lang.ref.WeakReference

class PrayerUpdateReceiver : BroadcastReceiver() {
    companion object {
        private const val TAG = "PrayerUpdateReceiver"
        private const val FLUTTER_PREFS = "FlutterSharedPreferences"
        private const val KEY_FLUTTER_STICKY_ENABLED = "flutter.sticky_notification_enabled"
        private const val KEY_WIDGET_STICKY_ENABLED = "sticky_notification_enabled"
        private const val STICKY_CHANNEL_ID = "sticky_countdown_channel_v1"
        private const val STICKY_ID = 8888

        @Volatile
        private var cachedSafeIconResId: Int = 0

        @Volatile
        private var cachedLargeIconRef: WeakReference<Bitmap>? = null

        fun isStickyNotificationEnabled(context: Context): Boolean {
            val flutterPrefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
            if (flutterPrefs.contains(KEY_FLUTTER_STICKY_ENABLED)) {
                return flutterPrefs.getBoolean(KEY_FLUTTER_STICKY_ENABLED, true)
            }
            val widgetData = HomeWidgetPlugin.getData(context)
            if (widgetData.contains(KEY_WIDGET_STICKY_ENABLED)) {
                return widgetData.getBoolean(KEY_WIDGET_STICKY_ENABLED, true)
            }
            return true
        }

        fun cancelStickyCountdownNotification(context: Context, notificationId: Int = STICKY_ID) {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.cancel(notificationId)
            if (notificationId != 999) {
                manager.cancel(999)
            }
        }

        fun postStickyNotificationIfValid(
            context: Context,
            notificationId: Int,
            notificationTitle: String,
            notificationBody: String,
            nextPrayerMillis: Long,
        ): Boolean {
            if (!isStickyNotificationEnabled(context)) {
                cancelStickyCountdownNotification(context, notificationId)
                return false
            }

            val nowMillis = System.currentTimeMillis()
            if (nextPrayerMillis <= 0L || nextPrayerMillis <= nowMillis) {
                android.util.Log.i(
                    TAG,
                    "Ignoring stale prayer update for #$notificationId (nextPrayerMillis=$nextPrayerMillis <= now=$nowMillis)",
                )
                return false
            }

            val tapIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntentFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val pendingTapIntent = PendingIntent.getActivity(
                context,
                0,
                tapIntent,
                pendingIntentFlags,
            )

            val safeIcon = cachedSafeIconResId.takeIf { it != 0 } ?: (
                context.resources
                    .getIdentifier("ic_stat_icon", "drawable", context.packageName)
                    .takeIf { it != 0 } ?: R.mipmap.ic_launcher
                ).also { cachedSafeIconResId = it }
            val largeIconBitmap = cachedLargeIconRef?.get()?.takeUnless { it.isRecycled }
                ?: android.graphics.BitmapFactory
                    .decodeResource(context.resources, R.mipmap.ic_launcher)
                    ?.also { cachedLargeIconRef = WeakReference(it) }

            val notificationManager =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                notificationManager.getNotificationChannel(STICKY_CHANNEL_ID) == null
            ) {
                val channel = NotificationChannel(
                    STICKY_CHANNEL_ID,
                    "العد التنازلي للصلاة",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "يعرض الوقت المتبقي للصلاة القادمة"
                    setSound(null, null)
                    enableVibration(false)
                    setShowBadge(false)
                }
                notificationManager.createNotificationChannel(channel)
            }

            val builder = NotificationCompat.Builder(context, STICKY_CHANNEL_ID)
                .setContentTitle(notificationTitle)
                .setContentText(notificationBody)
                .setSmallIcon(safeIcon)
                .setLargeIcon(largeIconBitmap)
                .setOngoing(true)
                .setAutoCancel(false)
                .setOnlyAlertOnce(true)
                .setSilent(true)
                .setShowWhen(true)
                .setWhen(nextPrayerMillis)
                .setUsesChronometer(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setContentIntent(pendingTapIntent)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                builder.setChronometerCountDown(true)
            }

            notificationManager.notify(notificationId, builder.build())
            if (notificationId != 999) {
                notificationManager.cancel(999)
            }
            return true
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val nextPrayerName = intent.getStringExtra("next_prayer_name") ?: return
        val nextPrayerTime = intent.getStringExtra("next_prayer_time") ?: return
        val nextPrayerMillis = intent.getLongExtra("next_prayer_millis", 0L)

        // Drop stale triggers in the past before overwriting widget/notification state
        if (nextPrayerMillis <= System.currentTimeMillis()) {
            android.util.Log.i(
                TAG,
                "Dropped stale PrayerUpdateReceiver broadcast for '$nextPrayerName' (nextPrayerMillis=$nextPrayerMillis)",
            )
            return
        }

        val fajr = intent.getStringExtra("fajr_time") ?: "--:--"
        val dhuhr = intent.getStringExtra("dhuhr_time") ?: "--:--"
        val asr = intent.getStringExtra("asr_time") ?: "--:--"
        val maghrib = intent.getStringExtra("maghrib_time") ?: "--:--"
        val isha = intent.getStringExtra("isha_time") ?: "--:--"

        val notificationId = intent.getIntExtra("notification_id", STICKY_ID)
        val notificationTitle = intent.getStringExtra("notification_title") ?: nextPrayerName
        val notificationBody = intent.getStringExtra("notification_body") ?: "الصلاة القادمة"

        // 1. Save data directly to HomeWidget SharedPreferences natively
        val widgetData = HomeWidgetPlugin.getData(context)
        val editor = widgetData.edit()
        editor.putString("next_prayer_name", nextPrayerName)
        editor.putString("next_prayer_time", nextPrayerTime)
        editor.putLong("next_prayer_millis", nextPrayerMillis)
        editor.putString("fajr_time", fajr)
        editor.putString("dhuhr_time", dhuhr)
        editor.putString("asr_time", asr)
        editor.putString("maghrib_time", maghrib)
        editor.putString("isha_time", isha)
        editor.apply()

        // 2. Broadcast immediately to AppWidgetProvider only if home widgets are placed
        val appWidgetManager = AppWidgetManager.getInstance(context)
        val componentName = ComponentName(context, PrayerWidgetProvider::class.java)
        val appWidgetIds = appWidgetManager.getAppWidgetIds(componentName)
        if (appWidgetIds.isNotEmpty()) {
            val updateIntent = Intent(context, PrayerWidgetProvider::class.java).apply {
                action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, appWidgetIds)
            }
            context.sendBroadcast(updateIntent)
        }

        // 3. Immediately refresh the Sticky Notification without launching Flutter Engine
        postStickyNotificationIfValid(
            context = context,
            notificationId = notificationId,
            notificationTitle = notificationTitle,
            notificationBody = notificationBody,
            nextPrayerMillis = nextPrayerMillis,
        )
    }
}