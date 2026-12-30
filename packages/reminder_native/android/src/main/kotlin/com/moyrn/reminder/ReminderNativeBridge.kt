package com.moyrn.reminder

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobScheduler
import android.Manifest
import android.annotation.SuppressLint
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import android.widget.Toast
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.TimeZone
import java.util.Date
import java.util.Locale

const val TAG = "ReminderNative"
const val BRIDGE_CHANNEL_NAME = "com.moyrn.reminder/native_scheduler"
const val SYNC_CONTROL_CHANNEL_NAME = "com.moyrn.reminder/sync_job_control"
const val NOTIFICATION_CHANNEL_ID = "reminder_alarm_high_v2"
const val LEGACY_NOTIFICATION_CHANNEL_ID = "reminder_default"
const val PREFS_SNAPSHOTS = "reminder_snapshots"
const val PREFS_RULES = "reminder_rules"
const val PREFS_SYNC = "reminder_sync"
const val KEY_CALLBACK_HANDLE = "callback_handle"
const val KEY_LAST_MAINTENANCE_REQUEST = "last_maintenance_requested_at"
const val SYNC_JOB_ID = 4201
const val ACTION_ALARM_FIRE = "com.moyrn.reminder.action.FIRE"
const val ACTION_TEST_ALARM = "com.moyrn.reminder.action.TEST_ALARM"
const val TEST_ALARM_REQUEST_CODE = 2000000002
const val TEST_NOTIFICATION_ID = 1000000001
const val ACTION_WATCHDOG_TICK = "com.moyrn.reminder.action.WATCHDOG_TICK"
const val EXTRA_ALARM_ID = "id"
const val EXTRA_TRIGGER_MILLIS = "triggerMillis"

private const val PREFS_LAUNCH = "reminder_launch"
private const val KEY_LAUNCH_REMINDER_ID = "launch_reminder_id"

// Fully-qualified names of app-module components (plugin module must not depend on app classes).
private const val APP_CLASS_RECEIVER = "com.moyrn.reminder.ReminderAlarmReceiver"
private const val APP_CLASS_MAIN_ACTIVITY = "com.moyrn.reminder.MainActivity"
private const val APP_CLASS_SYNC_SERVICE = "com.moyrn.reminder.ReminderSyncJobService"
private const val APP_CLASS_WATCHDOG_RECEIVER = "com.moyrn.reminder.MaintenanceWatchdogReceiver"
private const val WATCHDOG_INTERVAL_MS = 15 * 60 * 1000L
private const val MISSED_CATCH_UP_GRACE_MS = 30 * 60 * 1000L

/** 本地诊断日志（仅存私有 SharedPreferences，不上传、不申请权限，容量环形上限 120 条）。 */
object ReminderDiagLog {
    private const val PREFS_DIAG = "reminder_diag_log"
    private const val KEY_ENTRIES = "entries"
    private const val MAX_ENTRIES = 120
    private val lock = Any()
    private val timeFmt = SimpleDateFormat("MM-dd HH:mm:ss.SSS", Locale.US)

    fun fmt(ms: Long): String = if (ms <= 0L) "-" else synchronized(lock) { timeFmt.format(Date(ms)) }

    fun record(context: Context, tag: String, detail: String) {
        val app = context.applicationContext
        val now = System.currentTimeMillis()
        synchronized(lock) {
            try {
                val prefs = app.getSharedPreferences(PREFS_DIAG, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_ENTRIES, "[]") ?: "[]"
                val oldArr = try {
                    JSONArray(raw)
                } catch (_: Exception) {
                    JSONArray()
                }
                val merged = JSONArray()
                val startIdx = (oldArr.length() - (MAX_ENTRIES - 1)).coerceAtLeast(0)
                for (i in startIdx until oldArr.length()) {
                    merged.put(oldArr.opt(i))
                }
                merged.put(
                    JSONObject()
                        .put("ts", now)
                        .put("tag", tag)
                        .put("detail", detail)
                )
                prefs.edit().putString(KEY_ENTRIES, merged.toString()).commit()
            } catch (t: Throwable) {
                Log.w("ReminderDiag", "record failed", t)
            }
        }
    }

    fun getAll(context: Context): List<Map<String, Any?>> {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_DIAG, Context.MODE_PRIVATE)
        val out = mutableListOf<Map<String, Any?>>()
        synchronized(lock) {
            val raw = prefs.getString(KEY_ENTRIES, "[]") ?: "[]"
            val arr = try {
                JSONArray(raw)
            } catch (_: Exception) {
                JSONArray()
            }
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                out.add(
                    mapOf(
                        "ts" to o.optLong("ts"),
                        "tag" to o.optString("tag"),
                        "detail" to o.optString("detail")
                    )
                )
            }
        }
        return out.asReversed()
    }

    fun clear(context: Context) {
        synchronized(lock) {
            context.applicationContext
                .getSharedPreferences(PREFS_DIAG, Context.MODE_PRIVATE)
                .edit()
                .remove(KEY_ENTRIES)
                .commit()
        }
    }
}

data class ReminderSnapshot(
    val id: Int,
    val title: String,
    val note: String,
    val timestamps: List<Long>,
    val nextTriggerMillis: Long,
    val exhaustive: Boolean,
    val exact: Boolean,
    val sound: Boolean,
    val vibrate: Boolean,
    val effectiveExact: Boolean = exact,
    val lastTriggerMillis: Long = 0L,
    val autoDisabled: Boolean = false
) {
    fun toJson(): JSONObject {
        val array = JSONArray()
        for (ts in timestamps) {
            array.put(ts)
        }
        return JSONObject()
            .put("id", id)
            .put("title", title)
            .put("note", note)
            .put("timestamps", array)
            .put("nextTriggerMillis", nextTriggerMillis)
            .put("exhaustive", exhaustive)
            .put("exact", exact)
            .put("sound", sound)
            .put("vibrate", vibrate)
            .put("effectiveExact", effectiveExact)
            .put("lastTriggerMillis", lastTriggerMillis)
            .put("autoDisabled", autoDisabled)
    }

    fun toMap(): Map<String, Any?> = mapOf(
        "id" to id,
        "title" to title,
        "note" to note,
        "timestamps" to ArrayList(timestamps),
        "nextTriggerMillis" to nextTriggerMillis,
        "exhaustive" to exhaustive,
        "exact" to exact,
        "sound" to sound,
        "vibrate" to vibrate,
        "effectiveExact" to effectiveExact,
        "lastTriggerMillis" to lastTriggerMillis,
        "autoDisabled" to autoDisabled
    )

    companion object {
        fun fromJson(json: JSONObject): ReminderSnapshot {
            val tsArray = json.optJSONArray("timestamps")
            val timestamps = ArrayList<Long>()
            if (tsArray != null) {
                for (i in 0 until tsArray.length()) {
                    timestamps.add(tsArray.optLong(i))
                }
            }
            val next = if (json.has("nextTriggerMillis")) {
                json.optLong("nextTriggerMillis", 0L)
            } else {
                timestamps.firstOrNull() ?: 0L
            }
            return ReminderSnapshot(
                id = json.optInt("id"),
                title = json.optString("title", ""),
                note = json.optString("note", ""),
                timestamps = timestamps,
                nextTriggerMillis = next,
                exhaustive = json.optBoolean("exhaustive", false),
                exact = json.optBoolean("exact", false),
                sound = json.optBoolean("sound", true),
                vibrate = json.optBoolean("vibrate", true),
                effectiveExact = json.optBoolean("effectiveExact", json.optBoolean("exact", false)),
                lastTriggerMillis = json.optLong("lastTriggerMillis", 0L),
                autoDisabled = json.optBoolean("autoDisabled", false)
            )
        }
    }
}

object ReminderAlarms {
    fun canScheduleExactAlarms(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        val am = context.getSystemService(AlarmManager::class.java) ?: return false
        return am.canScheduleExactAlarms()
    }

    fun arm(context: Context, id: Int, triggerMillis: Long, exact: Boolean) {
        if (id <= 0 || triggerMillis <= 0L) return
        val appContext = context.applicationContext
        val am = appContext.getSystemService(AlarmManager::class.java) ?: return
        val pendingIntent = buildAlarmPendingIntent(
            appContext,
            id,
            triggerMillis,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val canExactNow = canScheduleExactAlarms(appContext)
        val useExact = exact && canExactNow
        try {
            if (useExact) {
                // 使用系统最高优先级闹钟通道 setAlarmClock（与系统时钟同档位，抗后台冻结与省电延迟；
                // 仅使用已授予的 SCHEDULE_EXACT_ALARM，无需无限制省电或新增权限）。
                val showPi = PendingIntent.getActivity(
                    appContext,
                    id,
                    Intent().apply {
                        component = ComponentName(appContext.packageName, APP_CLASS_MAIN_ACTIVITY)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    },
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                am.setAlarmClock(AlarmManager.AlarmClockInfo(triggerMillis, showPi), pendingIntent)
                ReminderDiagLog.record(
                    appContext,
                    "ARM",
                    "排入精确闹钟 id=$id 目标=${ReminderDiagLog.fmt(triggerMillis)} 方式=setAlarmClock (exact=$exact canExact=$canExactNow)"
                )
            } else {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerMillis, pendingIntent)
                ReminderDiagLog.record(
                    appContext,
                    "WARN",
                    "排入非精确闹钟 id=$id 目标=${ReminderDiagLog.fmt(triggerMillis)} 方式=setAndAllowWhileIdle (exact参数=$exact canExact=$canExactNow)——非精确模式系统允许延迟"
                )
            }
        } catch (e: SecurityException) {
            Log.w(TAG, "Exact alarm denied for id=$id, falling back to inexact", e)
            ReminderDiagLog.record(appContext, "WARN", "SecurityException 精确权限被拒 id=$id，降级为非精确 setAndAllowWhileIdle")
            try {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerMillis, pendingIntent)
            } catch (inner: Exception) {
                Log.w(TAG, "Fallback inexact alarm failed for id=$id", inner)
                ReminderDiagLog.record(appContext, "WARN", "降级非精确闹钟也失败 id=$id: ${inner.message}")
            }
        } catch (e: Exception) {
            Log.w(TAG, "Failed to arm alarm for id=$id", e)
            ReminderDiagLog.record(appContext, "WARN", "闹钟注册失败 id=$id: ${e.javaClass.simpleName} ${e.message}")
        }
    }

    fun isArmed(context: Context, id: Int): Boolean {
        if (id <= 0) return false
        val appContext = context.applicationContext
        val pi = PendingIntent.getBroadcast(
            appContext,
            id,
            buildAlarmIntent(appContext, id, 0L),
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        return pi != null
    }

    fun cancel(context: Context, id: Int) {
        if (id <= 0) return
        val appContext = context.applicationContext
        val am = appContext.getSystemService(AlarmManager::class.java)
        val pendingIntent = PendingIntent.getBroadcast(
            appContext,
            id,
            buildAlarmIntent(appContext, id, 0L),
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        if (pendingIntent != null) {
            am?.cancel(pendingIntent)
            pendingIntent.cancel()
        }
        ReminderDiagLog.record(context.applicationContext, "CANCEL", "取消系统闹钟与 PendingIntent id=$id")
    }

    private fun buildAlarmIntent(context: Context, id: Int, triggerMillis: Long): Intent {
        return Intent().apply {
            component = ComponentName(context.packageName, APP_CLASS_RECEIVER)
            action = ACTION_ALARM_FIRE
            data = Uri.parse("com.moyrn.reminder://alarm/$id")
            putExtra(EXTRA_ALARM_ID, id)
            putExtra(EXTRA_TRIGGER_MILLIS, triggerMillis)
        }
    }

    private fun buildAlarmPendingIntent(
        context: Context,
        id: Int,
        triggerMillis: Long,
        flags: Int
    ): PendingIntent {
        return PendingIntent.getBroadcast(context, id, buildAlarmIntent(context, id, triggerMillis), flags)
    }
}

fun ensureReminderNotificationChannel(context: Context) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        val nm = context.getSystemService(NotificationManager::class.java) ?: return
        // 升级渠道标识以获得横幅级默认重要级别（系统不允许覆盖已存在渠道的重要级别）。
        if (nm.getNotificationChannel(LEGACY_NOTIFICATION_CHANNEL_ID) != null) {
            nm.deleteNotificationChannel(LEGACY_NOTIFICATION_CHANNEL_ID)
        }
        val channel = NotificationChannel(
            NOTIFICATION_CHANNEL_ID,
            "提醒通知",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "周期与一次性提醒（横幅、声音与振动）"
            setSound(Settings.System.DEFAULT_NOTIFICATION_URI, null)
            enableVibration(true)
        }
        nm.createNotificationChannel(channel)
    }
}

fun scheduleReminderSyncJob(context: Context, delayMs: Long): Boolean {
    return try {
        val appContext = context.applicationContext
        val js = appContext.getSystemService(JobScheduler::class.java) ?: return false
        val jobInfo = JobInfo.Builder(
            SYNC_JOB_ID,
            ComponentName(appContext.packageName, APP_CLASS_SYNC_SERVICE)
        ).setMinimumLatency(delayMs.coerceAtLeast(0L)).build()
        js.schedule(jobInfo) == JobScheduler.RESULT_SUCCESS
    } catch (e: Exception) {
        Log.w(TAG, "Failed to schedule sync job", e)
        false
    }
}

/**
 * Inexact non-wakeup watchdog. Unlike exact alarms, Android does NOT cancel
 * inexact alarms when SCHEDULE_EXACT_ALARM is revoked, so this keeps healing
 * reminders even if the OS kills the app on exact-alarm permission revocation.
 */
fun scheduleMaintenanceWatchdog(context: Context) {
    try {
        val appContext = context.applicationContext
        val am = appContext.getSystemService(AlarmManager::class.java) ?: return
        val intent = Intent().apply {
            component = ComponentName(appContext.packageName, APP_CLASS_WATCHDOG_RECEIVER)
            action = ACTION_WATCHDOG_TICK
        }
        val pi = PendingIntent.getBroadcast(
            appContext,
            2000000001,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        am.setInexactRepeating(
            AlarmManager.RTC,
            System.currentTimeMillis() + WATCHDOG_INTERVAL_MS,
            WATCHDOG_INTERVAL_MS,
            pi
        )
    } catch (e: Exception) {
        Log.w(TAG, "Failed to schedule native maintenance watchdog", e)
    }
}

/**
 * Synchronous native reconciliation of all reminder snapshots.
 * Preserves desired `exact` while recording effective `effectiveExact`.
 * When deliverRecentMissed is true, at most ONE most-recent reminder missed
 * within the last 30 minutes is delivered per reminder (never a backlog burst).
 */
fun restoreAllSnapshotsNatively(context: Context, deliverRecentMissed: Boolean) {
    val appContext = context.applicationContext
    val now = System.currentTimeMillis()
    val canExact = ReminderAlarms.canScheduleExactAlarms(appContext)
    val prefs = appContext.getSharedPreferences(PREFS_SNAPSHOTS, Context.MODE_PRIVATE)

    for ((key, value) in prefs.all.entries.toList()) {
        try {
            val raw = value as? String ?: continue
            val snapshot = ReminderSnapshot.fromJson(JSONObject(raw))
            val id = if (snapshot.id > 0) snapshot.id else (key.toIntOrNull() ?: continue)
            val remaining = snapshot.timestamps.filter { it > now }
            val next = remaining.firstOrNull() ?: 0L
            val recentMissed = if (deliverRecentMissed) {
                snapshot.timestamps.filter { it <= now && it > now - MISSED_CATCH_UP_GRACE_MS }.maxOrNull()
            } else {
                null
            }
            val updated = snapshot.copy(
                timestamps = remaining,
                nextTriggerMillis = next,
                effectiveExact = snapshot.exact && canExact,
                lastTriggerMillis = if (recentMissed != null) now else snapshot.lastTriggerMillis,
                autoDisabled = snapshot.autoDisabled || (next <= 0L && snapshot.exhaustive)
            )
            prefs.edit().putString(key, updated.toJson().toString()).commit()

            if (next > now) {
                ReminderAlarms.arm(appContext, id, next, snapshot.exact)
            } else {
                ReminderAlarms.cancel(appContext, id)
            }

            if (recentMissed != null) {
                postCatchUpNotificationBestEffort(appContext, snapshot, now)
                ReminderDiagLog.record(
                    appContext,
                    "CATCHUP",
                    "看门狗补漏弹通知 id=$id 原错过时间=${ReminderDiagLog.fmt(recentMissed)} 补弹时间=${ReminderDiagLog.fmt(now)}"
                )
            }
        } catch (e: Exception) {
            Log.w(TAG, "Failed to restore snapshot key=$key", e)
        }
    }
}

@SuppressLint("MissingPermission")
private fun postCatchUpNotificationBestEffort(context: Context, snapshot: ReminderSnapshot, now: Long) {
    try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        ensureReminderNotificationChannel(context)
        val iconId = context.resources.getIdentifier("ic_notification", "drawable", context.packageName)
        val launch = Intent().apply {
            component = ComponentName(context.packageName, "com.moyrn.reminder.MainActivity")
            putExtra("reminder_id", snapshot.id)
        }
        val contentIntent = PendingIntent.getActivity(
            context,
            snapshot.id,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = NotificationCompat.Builder(context, NOTIFICATION_CHANNEL_ID)
            .setSmallIcon(if (iconId != 0) iconId else android.R.drawable.ic_dialog_info)
            .setContentTitle(snapshot.title)
            .setContentText(snapshot.note.ifEmpty { "错过的提醒（已自动跳过更早的重复周期）" })
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setContentIntent(contentIntent)
            .setWhen(now)
        context.getSystemService(NotificationManager::class.java)?.notify(snapshot.id, builder.build())
    } catch (t: Throwable) {
        Log.w(TAG, "Failed to post catch-up notification for id=${snapshot.id}", t)
    }
}

class ReminderNativeBridge(context: Context, messenger: BinaryMessenger) {
    private val appContext: Context = context.applicationContext
    private val channel: MethodChannel = MethodChannel(messenger, BRIDGE_CHANNEL_NAME)

    init {
        channel.setMethodCallHandler { call, result -> onMethodCall(call, result) }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }

    fun detach() = dispose()

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "initialize" -> {
                    ensureReminderNotificationChannel(appContext)
                    scheduleMaintenanceWatchdog(appContext)
                    result.success(true)
                }
                "scheduleReminder" -> result.success(scheduleReminder(call.arguments))
                "cancelReminder" -> result.success(cancelReminder(call.arguments))
                "cancelNotification" -> result.success(cancelNotification(call.arguments))
                "getScheduledReminders" -> result.success(getScheduledReminders())
                "replaceReminderRules" -> result.success(ReminderRules.putAll(appContext, call.arguments))
                "upsertReminderRule" -> result.success(ReminderRules.put(appContext, call.arguments))
                "removeReminderRule" -> result.success(ReminderRules.remove(appContext, call.arguments))
                "getReminderRules" -> result.success(ReminderRules.getAll(appContext))
                "canScheduleExactAlarms" -> result.success(ReminderAlarms.canScheduleExactAlarms(appContext))
                "isIgnoringBatteryOptimizations" -> result.success(isIgnoringBatteryOptimizations())
                "getDatabasePath" -> result.success(appContext.getDatabasePath("reminder.sqlite").absolutePath)
                "getLocalTimezone" -> result.success(TimeZone.getDefault().id)
                "openExactAlarmSettings" -> result.success(openExactAlarmSettings())
                "openNotificationSettings" -> result.success(openNotificationSettings())
                "openBatteryOptimizationSettings" -> result.success(openBatteryOptimizationSettings())
                "openAppDetailsSettings" -> result.success(openAppDetailsSettings())
                "openAutoStartSettings" -> result.success(openAutoStartSettings())
                "scheduleTestAlarm" -> result.success(scheduleTestAlarm(call.arguments))
                "saveSyncCallbackHandle" -> result.success(saveSyncCallbackHandle(call.arguments))
                "scheduleMaintenanceSync" -> result.success(scheduleMaintenanceSync(call.arguments))
                "consumeLaunchReminderId" -> result.success(consumeLaunchReminderId())
                "getDiagnosticLogs" -> result.success(ReminderDiagLog.getAll(appContext))
                "clearDiagnosticLogs" -> {
                    ReminderDiagLog.clear(appContext)
                    result.success(true)
                }
                "getDiagnosticState" -> result.success(getDiagnosticState())
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            Log.e(TAG, "MethodChannel error on ${call.method}", e)
            result.error("REMINDER_NATIVE_ERROR", e.message ?: e.javaClass.simpleName, null)
        }
    }

    private fun snapshotPrefs() = appContext.getSharedPreferences(PREFS_SNAPSHOTS, Context.MODE_PRIVATE)

    private fun scheduleReminder(arguments: Any?): Boolean {
        return try {
            val args = arguments as? Map<*, *> ?: return false
            val id = (args["id"] as? Number)?.toInt() ?: return false
            if (id < 1) return false
            val title = args["title"] as? String ?: ""
            val note = args["note"] as? String ?: ""
            val timestamps = (args["timestamps"] as? List<*>)
                ?.mapNotNull { (it as? Number)?.toLong() }
                ?.take(64)
                ?: emptyList()
            val now = System.currentTimeMillis()
            // 保留过去 30 秒内的刚到期时间交给 AlarmManager 立即投递，防止 T-几毫秒计算、T+几毫秒写入导致闹钟被丢弃；
            // 超过 30 秒的更早周期不补发，避免堆积轰炸。
            val futureTimestamps = timestamps.filter { it > now - 30_000L }
            val exhaustive = args["exhaustive"] as? Boolean ?: false
            val exact = args["exact"] as? Boolean ?: false
            val sound = args["sound"] as? Boolean ?: true
            val vibrate = args["vibrate"] as? Boolean ?: true
            val nextTriggerMillis = futureTimestamps.firstOrNull() ?: 0L
            val effectiveExact = exact && ReminderAlarms.canScheduleExactAlarms(appContext)
            val existing = snapshotPrefs().getString(id.toString(), null)?.let { raw ->
                try {
                    ReminderSnapshot.fromJson(JSONObject(raw))
                } catch (_: Exception) {
                    null
                }
            }

            // 幂等跳过：若触发队列和精确参数与当前快照一致且系统 PendingIntent 仍在，不重复重写 AlarmManager。
            if (existing != null &&
                existing.timestamps == futureTimestamps &&
                existing.nextTriggerMillis == nextTriggerMillis &&
                existing.effectiveExact == effectiveExact &&
                (nextTriggerMillis <= 0L || ReminderAlarms.isArmed(appContext, id))
            ) {
                ReminderDiagLog.record(
                    appContext,
                    "SKIP",
                    "幂等跳过 id=$id（队列相同且 PendingIntent 仍在）下次=${ReminderDiagLog.fmt(nextTriggerMillis)}"
                )
                if (existing.title != title ||
                    existing.note != note ||
                    existing.sound != sound ||
                    existing.vibrate != vibrate ||
                    existing.exhaustive != exhaustive
                ) {
                    snapshotPrefs().edit().putString(
                        id.toString(),
                        existing.copy(
                            title = title,
                            note = note,
                            sound = sound,
                            vibrate = vibrate,
                            exhaustive = exhaustive
                        ).toJson().toString()
                    ).apply()
                }
                return true
            }

            val previousLastTrigger = existing?.lastTriggerMillis ?: 0L
            // 防跨时段冻结/暂停恢复后写入过期队列：在真正写快照与排入系统前重新取系统时间过滤。
            val nowBeforeWrite = System.currentTimeMillis()
            val freshTimestamps = timestamps.filter { it > nowBeforeWrite - 30_000L }
            if (freshTimestamps != futureTimestamps) {
                ReminderDiagLog.record(
                    appContext,
                    "WARN",
                    "写入快照前重新过滤了过期时间 id=$id（可能经历进程暂停/长耗时）原下次=${ReminderDiagLog.fmt(nextTriggerMillis)} 新下次=${ReminderDiagLog.fmt(freshTimestamps.firstOrNull() ?: 0L)}"
                )
            }
            val writeNextTriggerMillis = freshTimestamps.firstOrNull() ?: 0L

            val snapshot = ReminderSnapshot(
                id = id,
                title = title,
                note = note,
                timestamps = freshTimestamps,
                nextTriggerMillis = writeNextTriggerMillis,
                exhaustive = exhaustive,
                exact = exact,
                sound = sound,
                vibrate = vibrate,
                effectiveExact = effectiveExact,
                lastTriggerMillis = previousLastTrigger,
                autoDisabled = freshTimestamps.isEmpty() && exhaustive
            )
            // apply() 先同步更新内存 Map，再由系统异步合并落盘，避免在 MethodChannel 主线程上 O(N²) 写 XML。
            snapshotPrefs()
                .edit()
                .putString(id.toString(), snapshot.toJson().toString())
                .apply()

            if (writeNextTriggerMillis > 0L) {
                // 略早于当前时间（30 秒宽限内）时 AlarmManager 会立即投递，token 与快照保持一致。
                ReminderAlarms.arm(appContext, id, writeNextTriggerMillis, exact)
            } else {
                ReminderAlarms.cancel(appContext, id)
            }
            true
        } catch (e: Exception) {
            Log.e(TAG, "scheduleReminder failed", e)
            false
        }
    }

    private fun cancelReminder(arguments: Any?): Boolean {
        val id = (arguments as? Number)?.toInt() ?: return false
        ReminderAlarms.cancel(appContext, id)
        snapshotPrefs().edit().remove(id.toString()).commit()
        // 注意：这里绝不清除已展示的通知。后台同步/自动结束调用 cancelReminder 时，
        // 不能把用户尚未查看的通知从通知栏擦除；通知清理由业务层显式调用 cancelNotification。
        return true
    }

    private fun cancelNotification(arguments: Any?): Boolean {
        val id = (arguments as? Number)?.toInt() ?: return false
        appContext.getSystemService(NotificationManager::class.java)?.cancel(id)
        return true
    }

    private fun getScheduledReminders(): List<Map<String, Any?>> {
        val result = ArrayList<Map<String, Any?>>()
        for ((_, value) in snapshotPrefs().all) {
            val raw = value as? String ?: continue
            try {
                result.add(ReminderSnapshot.fromJson(JSONObject(raw)).toMap())
            } catch (e: Exception) {
                Log.w(TAG, "Skipping invalid snapshot JSON", e)
            }
        }
        return result.sortedBy { (it["id"] as? Int) ?: 0 }
    }

    private fun isIgnoringBatteryOptimizations(): Boolean {
        val pm = appContext.getSystemService(PowerManager::class.java) ?: return false
        return pm.isIgnoringBatteryOptimizations(appContext.packageName)
    }

    private fun openExactAlarmSettings(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                val intent = Intent(
                    Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                    Uri.parse("package:${appContext.packageName}")
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                appContext.startActivity(intent)
                return true
            } catch (e: Exception) {
                Log.w(TAG, "Failed to open exact alarm settings, falling back", e)
            }
        }
        return openAppDetailsSettings()
    }

    private fun openNotificationSettings(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, appContext.packageName)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                appContext.startActivity(intent)
                return true
            } catch (e: Exception) {
                Log.w(TAG, "Failed to open notification settings, falling back", e)
            }
        }
        return openAppDetailsSettings()
    }

    private fun openBatteryOptimizationSettings(): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            appContext.startActivity(intent)
            true
        } catch (e: Exception) {
            Log.w(TAG, "Failed to open battery optimization settings, falling back", e)
            openAppDetailsSettings()
        }
    }

    private fun openAppDetailsSettings(): Boolean {
        return try {
            val intent = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:${appContext.packageName}")
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            appContext.startActivity(intent)
            true
        } catch (e: Exception) {
            Log.w(TAG, "Failed to open app details settings", e)
            false
        }
    }

    private data class AutoStartTarget(
        val pkg: String,
        val cls: String,
        val withPackageExtras: Boolean = false
    )

    private fun openAutoStartSettings(): String {
        val manufacturer = (Build.MANUFACTURER ?: "").lowercase()
        val brand = (Build.BRAND ?: "").lowercase()
        val targets = mutableListOf<AutoStartTarget>()

        if (manufacturer.contains("xiaomi") || brand.contains("redmi") || brand.contains("xiaomi")) {
            targets.add(AutoStartTarget("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity"))
            targets.add(AutoStartTarget("com.miui.securitycenter", "com.miui.appmanager.ApplicationsDetailsActivity", true))
        }
        if (manufacturer.contains("huawei") || manufacturer.contains("honor") || brand.contains("honor")) {
            targets.add(AutoStartTarget("com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"))
            targets.add(AutoStartTarget("com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupAppControlActivity"))
            targets.add(AutoStartTarget("com.huawei.systemmanager", "com.huawei.systemmanager.appcontrol.activity.StartupAppControlActivity"))
        }
        if (manufacturer.contains("oppo") || brand.contains("oppo") || brand.contains("oneplus") || brand.contains("realme")) {
            targets.add(AutoStartTarget("com.oplus.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity"))
            targets.add(AutoStartTarget("com.oplus.safecenter", "com.oplus.safecenter.permission.startup.StartupAppListActivity"))
            targets.add(AutoStartTarget("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity"))
            targets.add(AutoStartTarget("com.coloros.safecenter", "com.coloros.safecenter.startupapp.StartupAppListActivity"))
            targets.add(AutoStartTarget("com.oppo.safe", "com.oppo.safe.permission.startup.StartupAppListActivity"))
        }
        if (manufacturer.contains("vivo") || brand.contains("vivo") || brand.contains("iqoo")) {
            targets.add(AutoStartTarget("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"))
            targets.add(AutoStartTarget("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity"))
        }

        for (target in targets) {
            try {
                val intent = Intent().apply {
                    component = ComponentName(target.pkg, target.cls)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    if (target.withPackageExtras) {
                        putExtra("package_name", appContext.packageName)
                        putExtra("package", appContext.packageName)
                    }
                }
                appContext.startActivity(intent)
                Toast.makeText(appContext, "请在列表中开启「提醒」的自启动", Toast.LENGTH_LONG).show()
                return "autostart"
            } catch (e: Exception) {
                Log.i(TAG, "AutoStart activity unavailable: ${target.pkg}/${target.cls} (${e.javaClass.simpleName})")
            }
        }
        return "unsupported"
    }

    private fun scheduleTestAlarm(arguments: Any?): Boolean {
        return try {
            val args = arguments as? Map<*, *>
            val delaySeconds = ((args?.get("delaySeconds") as? Number)?.toInt() ?: 10)
                .coerceIn(1, 3600)
            val targetMs = System.currentTimeMillis() + delaySeconds * 1000L
            val intent = Intent().apply {
                component = ComponentName(appContext.packageName, APP_CLASS_RECEIVER)
                action = ACTION_TEST_ALARM
                putExtra(EXTRA_TRIGGER_MILLIS, targetMs)
            }
            val pi = PendingIntent.getBroadcast(
                appContext,
                TEST_ALARM_REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val am = appContext.getSystemService(AlarmManager::class.java) ?: return false
            val canExactNow = ReminderAlarms.canScheduleExactAlarms(appContext)
            if (canExactNow) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, targetMs, pi)
                ReminderDiagLog.record(
                    appContext,
                    "ARM",
                    "排入10秒测试闹钟（精确） 计划=${ReminderDiagLog.fmt(targetMs)} 排入时刻=${ReminderDiagLog.fmt(System.currentTimeMillis())}"
                )
            } else {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, targetMs, pi)
                ReminderDiagLog.record(
                    appContext,
                    "WARN",
                    "排入10秒测试闹钟（非精确，canExact=false） 计划=${ReminderDiagLog.fmt(targetMs)}"
                )
            }
            true
        } catch (e: Exception) {
            Log.w(TAG, "Failed to schedule test alarm", e)
            false
        }
    }

    private fun getDiagnosticState(): Map<String, Any?> {
        val snapshots = mutableListOf<Map<String, Any?>>()
        for ((key, value) in snapshotPrefs().all.entries.toList()) {
            val raw = value as? String ?: continue
            try {
                val s = ReminderSnapshot.fromJson(JSONObject(raw))
                snapshots.add(
                    mapOf(
                        "key" to key,
                        "id" to s.id,
                        "title" to s.title,
                        "nextMs" to s.nextTriggerMillis,
                        "lastMs" to s.lastTriggerMillis,
                        "exact" to s.exact,
                        "effectiveExact" to s.effectiveExact,
                        "autoDisabled" to s.autoDisabled,
                        "count" to s.timestamps.size,
                        "first3" to s.timestamps.take(3).joinToString(", ") { ReminderDiagLog.fmt(it) }
                    )
                )
            } catch (_: Exception) {
            }
        }
        return mapOf(
            "nowMs" to System.currentTimeMillis(),
            "canScheduleExact" to ReminderAlarms.canScheduleExactAlarms(appContext),
            "isIgnoringBatteryOpt" to isIgnoringBatteryOptimizations(),
            "snapshots" to snapshots
        )
    }

    private fun saveSyncCallbackHandle(arguments: Any?): Boolean {
        val handle = (arguments as? Number)?.toLong() ?: return false
        return appContext.getSharedPreferences(PREFS_SYNC, Context.MODE_PRIVATE)
            .edit()
            .putLong(KEY_CALLBACK_HANDLE, handle)
            .commit()
    }

    private fun scheduleMaintenanceSync(arguments: Any?): Boolean {
        val args = arguments as? Map<*, *>
        val delayMs = (args?.get("delayMs") as? Number)?.toLong() ?: 1000L
        // 先持久化“已收到维护请求”的时间戳，避免 JobScheduler 配额延迟掩盖回调是否已执行。
        appContext.getSharedPreferences(PREFS_SYNC, Context.MODE_PRIVATE)
            .edit()
            .putLong(KEY_LAST_MAINTENANCE_REQUEST, System.currentTimeMillis())
            .commit()
        return scheduleReminderSyncJob(appContext, delayMs)
    }

    private fun consumeLaunchReminderId(): Int? {
        val prefs = appContext.getSharedPreferences(PREFS_LAUNCH, Context.MODE_PRIVATE)
        val id = prefs.getInt(KEY_LAUNCH_REMINDER_ID, 0)
        prefs.edit().remove(KEY_LAUNCH_REMINDER_ID).commit()
        return if (id > 0) id else null
    }
}
