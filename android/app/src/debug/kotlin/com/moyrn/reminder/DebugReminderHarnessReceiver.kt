package com.moyrn.reminder

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Debug-only test harness invoked via `adb shell am broadcast -W` from
 * `tool/verify_emulator.py`. Not compiled into release builds.
 * Only touches SharedPreferences snapshots/rules and AlarmManager; never SQLite.
 */
class DebugReminderHarnessReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val appContext = context.applicationContext
        try {
            when (intent.action) {
                ACTION_SCHEDULE -> scheduleQueue(appContext, intent)
                ACTION_CANCEL -> cancelQueue(appContext, intent.getIntExtra("id", -1))
                else -> Log.w(TAG, "Unknown debug action: ${intent.action}")
            }
        } catch (t: Throwable) {
            Log.e(TAG, "Debug harness failed", t)
            setResultCode(500)
            setResultData(t.message ?: t.javaClass.simpleName)
        }
    }

    private fun scheduleQueue(context: Context, intent: Intent) {
        val id = intent.getIntExtra("id", -1)
        require(id > 0) { "id must be positive" }
        val title = intent.getStringExtra("title") ?: "DebugReminder"
        val now = System.currentTimeMillis()
        val delays = (intent.getStringExtra("delaysSec") ?: "")
            .split(',')
            .mapNotNull { it.trim().toLongOrNull() }
            .filter { it != 0L }
            .map { now + it * 1000L }
            .distinct()
            .sorted()

        val exhaustive = intent.getBooleanExtra("exhaustive", true)
        val exact = intent.getBooleanExtra("exact", true)
        val next = delays.firstOrNull() ?: 0L

        val snapshot = ReminderSnapshot(
            id = id,
            title = title,
            note = "debug note",
            timestamps = delays,
            nextTriggerMillis = next,
            exhaustive = exhaustive,
            exact = exact,
            sound = true,
            vibrate = true,
            effectiveExact = exact && ReminderAlarms.canScheduleExactAlarms(context),
        )

        context.getSharedPreferences(PREFS_SNAPSHOTS, Context.MODE_PRIVATE)
            .edit()
            .putString(id.toString(), snapshot.toJson().toString())
            .commit()

        ReminderAlarms.cancel(context, id)
        if (next > now) {
            ReminderAlarms.arm(context, id, next, exact)
        }
        context.getSystemService(NotificationManager::class.java)?.cancel(id)

        // 只有专门测试后台镜像同步的场景才写规则镜像（默认队列测试不写，避免后台镜像同步重算覆盖测试队列）。
        if (intent.getBooleanExtra("writeMirror", false)) {
            ReminderRules.put(
                context,
                mapOf<String, Any?>(
                    "id" to id,
                    "title" to title,
                    "note" to "debug note",
                    "startLocal" to (intent.getStringExtra("startLocal") ?: formatLocal(now)),
                    "ruleJson" to (intent.getStringExtra("ruleJson") ?: DEFAULT_DAILY_RULE),
                    "enabled" to true,
                ),
            )
        } else {
            ReminderRules.remove(context, id)
        }
        Log.i(TAG, "Scheduled debug queue id=$id count=${delays.size} next=$next")
    }

    private fun cancelQueue(context: Context, id: Int) {
        if (id <= 0) return
        ReminderAlarms.cancel(context, id)
        context.getSharedPreferences(PREFS_SNAPSHOTS, Context.MODE_PRIVATE)
            .edit()
            .remove(id.toString())
            .commit()
        context.getSystemService(NotificationManager::class.java)?.cancel(id)
        ReminderRules.remove(context, id)
    }

    private fun formatLocal(epochMillis: Long): String {
        return SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US)
            .format(Date(epochMillis))
    }

    companion object {
        private const val TAG = "DebugReminderHarness"
        private const val ACTION_SCHEDULE = "com.moyrn.reminder.debug.SCHEDULE_QUEUE"
        private const val ACTION_CANCEL = "com.moyrn.reminder.debug.CANCEL_QUEUE"
        private const val DEFAULT_DAILY_RULE =
            "{\"type\":\"daily\",\"interval\":1,\"weekdays\":[],\"monthDay\":null," +
                "\"lastDayOfMonth\":false,\"endLocalDate\":null}"
    }
}
