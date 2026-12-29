package com.shadyatef.hafiz_alahd.focus_poc

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.TimeZone

/**
 * Native alarm scheduler providing exact Doze-safe alarm registration,
 * recurrence metadata persistence, past-time protection, and boot restoration.
 */
object FocusAlarmScheduler {
    private const val TAG = "FocusAlarmScheduler"
    private const val PREFS_NAME = "focus_native_schedules_prefs"
    private const val SETTINGS_PREFS_NAME = "focus_native_settings_prefs"
    private const val KEY_MASTER_ENABLED = "master_enabled"
    private const val GRACE_PERIOD_MILLIS = 30 * 60 * 1000L

    fun setMasterEnabled(context: Context, enabled: Boolean) {
        context.getSharedPreferences(SETTINGS_PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_MASTER_ENABLED, enabled)
            .commit()
        if (!enabled) {
            cancelAllNativeAlarms(context)
        }
        Log.i(TAG, "Native focus masterEnabled set to $enabled")
    }

    fun isMasterEnabled(context: Context): Boolean {
        return context.getSharedPreferences(SETTINGS_PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_MASTER_ENABLED, true)
    }

    fun getScheduleEntry(context: Context, scheduleId: String): JSONObject? {
        val raw = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(scheduleId, null) ?: return null
        return try {
            JSONObject(raw)
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Pure helper returning the earliest local trigger timestamp strictly > [afterMillis]
     * matching [hour]:[minute] on any ISO weekday (1=Mon .. 7=Sun) in [daysOfWeek].
     */
    fun computeNextTriggerMillis(
        hour: Int,
        minute: Int,
        daysOfWeek: List<Int>,
        afterMillis: Long,
        timeZone: TimeZone = TimeZone.getDefault(),
    ): Long? {
        if (hour !in 0..23 || minute !in 0..59) return null
        val validDays = daysOfWeek.filter { it in 1..7 }.toSet()
        if (validDays.isEmpty()) return null

        for (dayOffset in 0..14) {
            val candidate = Calendar.getInstance(timeZone).apply {
                timeInMillis = afterMillis
                add(Calendar.DAY_OF_YEAR, dayOffset)
                set(Calendar.HOUR_OF_DAY, hour)
                set(Calendar.MINUTE, minute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val calDay = candidate.get(Calendar.DAY_OF_WEEK)
            val isoWeekday = if (calDay == Calendar.SUNDAY) 7 else calDay - 1
            if (validDays.contains(isoWeekday) && candidate.timeInMillis > afterMillis) {
                return candidate.timeInMillis
            }
        }
        return null
    }

    fun scheduleExactAlarm(
        context: Context,
        scheduleId: String,
        triggerAtMillis: Long,
        wardTitle: String,
        wardType: String,
        hour: Int? = null,
        minute: Int? = null,
        daysOfWeek: List<Int>? = null,
    ): Boolean {
        return try {
            val now = System.currentTimeMillis()
            if (triggerAtMillis <= now) {
                Log.w(TAG, "Refusing to schedule past alarm for $scheduleId ($triggerAtMillis <= $now)")
                return false
            }

            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            if (alarmManager == null) {
                Log.e(TAG, "AlarmManager not available")
                return false
            }

            val intent = Intent(context, FocusAlarmReceiver::class.java).apply {
                action = FocusAlarmReceiver.ACTION_FIRE_ALARM
                putExtra(FocusAlarmReceiver.EXTRA_SCHEDULE_ID, scheduleId)
                putExtra(FocusAlarmReceiver.EXTRA_WARD_TITLE, wardTitle)
                putExtra(FocusAlarmReceiver.EXTRA_WARD_TYPE, wardType)
                putExtra(FocusAlarmReceiver.EXTRA_EXPECTED_TRIGGER_MILLIS, triggerAtMillis)
            }

            val requestCode = scheduleId.hashCode()
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setExactAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMillis,
                        pendingIntent
                    )
                } else {
                    alarmManager.setExact(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMillis,
                        pendingIntent
                    )
                }
            } catch (_: SecurityException) {
                alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAtMillis, pendingIntent)
            }

            val existing = getScheduleEntry(context, scheduleId)
            val preservedLastFired = existing?.optLong("lastFiredAtMillis", 0L) ?: 0L
            val resolvedHour = hour ?: existing?.let { if (it.has("hour")) it.optInt("hour") else null }
            val resolvedMinute = minute ?: existing?.let { if (it.has("minute")) it.optInt("minute") else null }
            val resolvedDays = daysOfWeek ?: extractDaysOfWeek(existing)

            saveScheduleEntry(
                context = context,
                scheduleId = scheduleId,
                triggerAtMillis = triggerAtMillis,
                wardTitle = wardTitle,
                wardType = wardType,
                lastFiredAtMillis = preservedLastFired,
                hour = resolvedHour,
                minute = resolvedMinute,
                daysOfWeek = resolvedDays,
            )
            Log.i(TAG, "Exact alarm scheduled for $scheduleId at $triggerAtMillis ($wardTitle)")
            true
        } catch (e: Exception) {
            Log.e(TAG, "Failed to schedule exact alarm: ${e.message}", e)
            false
        }
    }

    fun cancelAlarm(context: Context, scheduleId: String): Boolean {
        return try {
            cancelPendingIntentOnly(context, scheduleId)
            removeScheduleEntry(context, scheduleId)
            Log.i(TAG, "Alarm cancelled for schedule $scheduleId")
            true
        } catch (e: Exception) {
            Log.e(TAG, "Failed to cancel alarm: ${e.message}", e)
            false
        }
    }

    fun cancelAllNativeAlarms(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val keys = prefs.all.keys.toList()
        for (scheduleId in keys) {
            try {
                cancelPendingIntentOnly(context, scheduleId)
            } catch (e: Exception) {
                Log.w(TAG, "Error cancelling pending intent for $scheduleId: ${e.message}")
            }
        }
    }

    fun onAlarmFired(context: Context, scheduleId: String, firedAtMillis: Long) {
        val obj = getScheduleEntry(context, scheduleId)
        if (obj == null) {
            cancelPendingIntentOnly(context, scheduleId)
            return
        }

        val oldTriggerAtMillis = obj.optLong("triggerAtMillis", 0L)
        val wardTitle = obj.optString("wardTitle", "أذكار الصباح")
        val wardType = obj.optString("wardType", "morningAzkar")
        val hour = if (obj.has("hour")) obj.optInt("hour", -1) else -1
        val minute = if (obj.has("minute")) obj.optInt("minute", -1) else -1
        val daysOfWeek = extractDaysOfWeek(obj)

        if (isMasterEnabled(context) &&
            hour in 0..23 &&
            minute in 0..59 &&
            !daysOfWeek.isNullOrEmpty()
        ) {
            val searchAfter = maxOf(firedAtMillis, oldTriggerAtMillis) + 60_000L
            val nextMillis = computeNextTriggerMillis(hour, minute, daysOfWeek, searchAfter)
            if (nextMillis != null) {
                saveScheduleEntry(
                    context = context,
                    scheduleId = scheduleId,
                    triggerAtMillis = nextMillis,
                    wardTitle = wardTitle,
                    wardType = wardType,
                    lastFiredAtMillis = firedAtMillis,
                    hour = hour,
                    minute = minute,
                    daysOfWeek = daysOfWeek,
                )
                val scheduled = scheduleExactAlarm(
                    context = context,
                    scheduleId = scheduleId,
                    triggerAtMillis = nextMillis,
                    wardTitle = wardTitle,
                    wardType = wardType,
                    hour = hour,
                    minute = minute,
                    daysOfWeek = daysOfWeek,
                )
                if (!scheduled) {
                    cancelAlarm(context, scheduleId)
                }
                return
            }
        }

        cancelAlarm(context, scheduleId)
    }

    fun rescheduleAllOnBoot(context: Context, action: String? = null) {
        if (!isMasterEnabled(context)) {
            Log.i(TAG, "Master switch disabled; cancelling all native alarms on $action")
            cancelAllNativeAlarms(context)
            return
        }

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val entriesSnapshot = prefs.all.toMap()
        val now = System.currentTimeMillis()
        val isTimeOrTzChange =
            action == Intent.ACTION_TIME_CHANGED || action == Intent.ACTION_TIMEZONE_CHANGED
        val isPackageReplaced = action == Intent.ACTION_MY_PACKAGE_REPLACED

        Log.i(TAG, "Rescheduling ${entriesSnapshot.size} focus schedules (action=$action)")

        for ((scheduleId, jsonStr) in entriesSnapshot) {
            if (jsonStr !is String) continue
            try {
                val obj = JSONObject(jsonStr)
                val triggerAtMillis = obj.getLong("triggerAtMillis")
                val wardTitle = obj.getString("wardTitle")
                val wardType = obj.getString("wardType")
                val lastFiredAtMillis = obj.optLong("lastFiredAtMillis", 0L)
                val hour = if (obj.has("hour")) obj.optInt("hour", -1) else -1
                val minute = if (obj.has("minute")) obj.optInt("minute", -1) else -1
                val daysOfWeek = extractDaysOfWeek(obj)
                val hasRecurrence =
                    hour in 0..23 && minute in 0..59 && !daysOfWeek.isNullOrEmpty()

                when {
                    isTimeOrTzChange -> {
                        if (hasRecurrence) {
                            val nextMillis = computeNextTriggerMillis(
                                hour,
                                minute,
                                daysOfWeek!!,
                                now
                            )
                            if (nextMillis != null) {
                                scheduleExactAlarm(
                                    context,
                                    scheduleId,
                                    nextMillis,
                                    wardTitle,
                                    wardType,
                                    hour,
                                    minute,
                                    daysOfWeek,
                                )
                            } else {
                                cancelAlarm(context, scheduleId)
                            }
                        } else if (triggerAtMillis > now) {
                            scheduleExactAlarm(context, scheduleId, triggerAtMillis, wardTitle, wardType)
                        } else {
                            cancelAlarm(context, scheduleId)
                        }
                    }

                    isPackageReplaced -> {
                        if (triggerAtMillis > now) {
                            scheduleExactAlarm(
                                context,
                                scheduleId,
                                triggerAtMillis,
                                wardTitle,
                                wardType,
                                if (hour in 0..23) hour else null,
                                if (minute in 0..59) minute else null,
                                daysOfWeek,
                            )
                        } else if (hasRecurrence) {
                            val nextMillis = computeNextTriggerMillis(
                                hour,
                                minute,
                                daysOfWeek!!,
                                now
                            )
                            if (nextMillis != null) {
                                scheduleExactAlarm(
                                    context,
                                    scheduleId,
                                    nextMillis,
                                    wardTitle,
                                    wardType,
                                    hour,
                                    minute,
                                    daysOfWeek,
                                )
                            } else {
                                cancelAlarm(context, scheduleId)
                            }
                        } else {
                            cancelAlarm(context, scheduleId)
                        }
                    }

                    else -> {
                        if (triggerAtMillis > now) {
                            scheduleExactAlarm(
                                context,
                                scheduleId,
                                triggerAtMillis,
                                wardTitle,
                                wardType,
                                if (hour in 0..23) hour else null,
                                if (minute in 0..59) minute else null,
                                daysOfWeek,
                            )
                        } else {
                            val elapsed = now - triggerAtMillis
                            val neverFiredForTrigger = lastFiredAtMillis < triggerAtMillis
                            if (elapsed <= GRACE_PERIOD_MILLIS && neverFiredForTrigger) {
                                Log.w(TAG, "Schedule $scheduleId missed within grace (${elapsed / 1000}s ago). Triggering once.")
                                val triggerIntent = Intent(context, FocusAlarmReceiver::class.java).apply {
                                    this.action = FocusAlarmReceiver.ACTION_FIRE_ALARM
                                    putExtra(FocusAlarmReceiver.EXTRA_SCHEDULE_ID, scheduleId)
                                    putExtra(FocusAlarmReceiver.EXTRA_WARD_TITLE, wardTitle)
                                    putExtra(FocusAlarmReceiver.EXTRA_WARD_TYPE, wardType)
                                    putExtra(FocusAlarmReceiver.EXTRA_EXPECTED_TRIGGER_MILLIS, triggerAtMillis)
                                    putExtra(FocusAlarmReceiver.EXTRA_BOOT_GRACE_DISPATCHED, true)
                                }
                                onAlarmFired(context, scheduleId, now)
                                context.sendBroadcast(triggerIntent)
                            } else if (hasRecurrence) {
                                val nextMillis = computeNextTriggerMillis(
                                    hour,
                                    minute,
                                    daysOfWeek!!,
                                    now
                                )
                                if (nextMillis != null) {
                                    scheduleExactAlarm(
                                        context,
                                        scheduleId,
                                        nextMillis,
                                        wardTitle,
                                        wardType,
                                        hour,
                                        minute,
                                        daysOfWeek,
                                    )
                                } else {
                                    cancelAlarm(context, scheduleId)
                                }
                            } else {
                                Log.i(TAG, "Removing stale non-recurring schedule $scheduleId (elapsed=${elapsed}ms)")
                                cancelAlarm(context, scheduleId)
                            }
                        }
                    }
                }
            } catch (e: Exception) {
                Log.e(TAG, "Failed to parse schedule entry for $scheduleId: ${e.message}", e)
            }
        }
    }

    private fun cancelPendingIntentOnly(context: Context, scheduleId: String) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val intent = Intent(context, FocusAlarmReceiver::class.java).apply {
            action = FocusAlarmReceiver.ACTION_FIRE_ALARM
        }
        val requestCode = scheduleId.hashCode()
        val pendingIntent = PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        if (pendingIntent != null && alarmManager != null) {
            alarmManager.cancel(pendingIntent)
            pendingIntent.cancel()
        }
    }

    private fun extractDaysOfWeek(obj: JSONObject?): List<Int>? {
        if (obj == null || !obj.has("daysOfWeek")) return null
        val arr = obj.optJSONArray("daysOfWeek") ?: return null
        val list = mutableListOf<Int>()
        for (i in 0 until arr.length()) {
            val d = arr.optInt(i, -1)
            if (d in 1..7) list.add(d)
        }
        return list.ifEmpty { null }
    }

    private fun saveScheduleEntry(
        context: Context,
        scheduleId: String,
        triggerAtMillis: Long,
        wardTitle: String,
        wardType: String,
        lastFiredAtMillis: Long = 0L,
        hour: Int? = null,
        minute: Int? = null,
        daysOfWeek: List<Int>? = null,
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val obj = JSONObject().apply {
            put("scheduleId", scheduleId)
            put("triggerAtMillis", triggerAtMillis)
            put("wardTitle", wardTitle)
            put("wardType", wardType)
            put("lastFiredAtMillis", lastFiredAtMillis)
            if (hour != null) put("hour", hour)
            if (minute != null) put("minute", minute)
            if (!daysOfWeek.isNullOrEmpty()) {
                put("daysOfWeek", JSONArray(daysOfWeek))
            }
        }
        prefs.edit().putString(scheduleId, obj.toString()).commit()
    }

    private fun removeScheduleEntry(context: Context, scheduleId: String) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().remove(scheduleId).commit()
    }
}
