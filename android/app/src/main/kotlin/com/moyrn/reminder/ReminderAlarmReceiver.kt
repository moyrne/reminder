package com.moyrn.reminder

import android.Manifest
import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import org.json.JSONObject

class ReminderAlarmReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val enterMs = System.currentTimeMillis()
        val action = intent.action
        if (action != ACTION_ALARM_FIRE &&
            action != ACTION_TEST_ALARM &&
            intent.component?.className != ReminderAlarmReceiver::class.java.name
        ) {
            return
        }

        if (action == ACTION_TEST_ALARM) {
            try {
                showTestNotification(context.applicationContext)
                val testPlanMs = intent.getLongExtra(EXTRA_TRIGGER_MILLIS, 0L)
                ReminderDiagLog.record(
                    context.applicationContext,
                    "FIRE",
                    "10秒测试提醒已执行 计划=${ReminderDiagLog.fmt(testPlanMs)} 接收器进入=${ReminderDiagLog.fmt(enterMs)}" +
                        (if (testPlanMs > 0L) " 比计划晚=${enterMs - testPlanMs}ms" else "")
                )
            } catch (t: Throwable) {
                Log.e(TAG, "Failed to show test notification", t)
                ReminderDiagLog.record(context.applicationContext, "WARN", "测试提醒发通知异常: ${t.message}")
            }
            return
        }

        try {
            handleAlarm(context.applicationContext, intent, enterMs)
        } catch (t: Throwable) {
            Log.e(TAG, "Unhandled error in ReminderAlarmReceiver", t)
            ReminderDiagLog.record(context.applicationContext, "WARN", "接收器异常: ${t.message}")
        }
    }

    private fun handleAlarm(context: Context, intent: Intent, enterMs: Long) {
        var id = intent.getIntExtra(EXTRA_ALARM_ID, -1)
        if (id <= 0) {
            id = intent.data?.lastPathSegment?.toIntOrNull() ?: -1
        }
        if (id <= 0) return

        val prefs = context.getSharedPreferences(PREFS_SNAPSHOTS, Context.MODE_PRIVATE)
        val raw = prefs.getString(id.toString(), null) ?: return
        val snapshot = try {
            ReminderSnapshot.fromJson(JSONObject(raw))
        } catch (e: Exception) {
            Log.w(TAG, "Invalid snapshot JSON for id=$id", e)
            return
        }

        val nextTriggerMillis = snapshot.nextTriggerMillis
        if (nextTriggerMillis <= 0L) {
            ReminderDiagLog.record(context, "WARN", "收到广播但快照 nextTriggerMillis<=0 id=$id（快照可能已被同步清掉）")
            return
        }

        val now = System.currentTimeMillis()
        val extraTriggerMillis = intent.getLongExtra(EXTRA_TRIGGER_MILLIS, -1L)

        // Idempotency: stale PendingIntent or duplicate delivery.
        if (extraTriggerMillis != nextTriggerMillis) {
            ReminderDiagLog.record(
                context,
                "STALE",
                "收到广播但 token 不匹配已忽略 id=$id：广播携带=${ReminderDiagLog.fmt(extraTriggerMillis)} 快照next=${ReminderDiagLog.fmt(nextTriggerMillis)} 进入=${ReminderDiagLog.fmt(enterMs)}"
            )
            if (nextTriggerMillis > now) {
                ReminderAlarms.arm(context, id, nextTriggerMillis, snapshot.exact)
            }
            return
        }

        // Post notification immediately; never let notification failure block next alarm.
        var notifyError: String? = null
        try {
            showNotification(context, snapshot, now)
        } catch (t: Throwable) {
            Log.w(TAG, "Failed to post notification for id=$id", t)
            notifyError = t.message
        }
        ReminderDiagLog.record(
            context,
            if (notifyError == null) "FIRE" else "WARN",
            "正常闹钟接收器已执行 id=$id 计划=${ReminderDiagLog.fmt(extraTriggerMillis)} " +
                "接收器进入=${ReminderDiagLog.fmt(enterMs)} 比计划晚=${enterMs - extraTriggerMillis}ms" +
                (if (notifyError == null) " 已调用系统通知接口" else " 发通知异常=$notifyError")
        )

        // Drop past/missed occurrences; only future timestamps strictly > now remain.
        val remaining = snapshot.timestamps.filter { it > now }
        val nextRemaining = remaining.firstOrNull() ?: 0L
        // 防并发写回“幽灵快照”：若通知展示期间用户已删除或改期该快照，则不再写回旧状态。
        val latestRaw = prefs.getString(id.toString(), null) ?: return
        val latestSnapshot = try {
            ReminderSnapshot.fromJson(JSONObject(latestRaw))
        } catch (_: Exception) {
            return
        }
        if (latestSnapshot.nextTriggerMillis != nextTriggerMillis) return

        val updatedSnapshot = snapshot.copy(
            timestamps = remaining,
            nextTriggerMillis = nextRemaining,
            lastTriggerMillis = now,
            autoDisabled = remaining.isEmpty() && snapshot.exhaustive
        )
        val committed = prefs.edit()
            .putString(id.toString(), updatedSnapshot.toJson().toString())
            .commit()
        if (!committed) {
            Log.w(TAG, "Snapshot commit returned false for id=$id")
        }

        if (remaining.isNotEmpty()) {
            ReminderAlarms.arm(context, id, remaining.first(), snapshot.exact)
        } else {
            ReminderAlarms.cancel(context, id)
        }

        // 不直接写 SQLite；由主 Dart 引擎下次通过快照字段统一同步数据库。
    }

    @SuppressLint("MissingPermission")
    private fun showNotification(context: Context, snapshot: ReminderSnapshot, now: Long) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            Log.w(TAG, "POST_NOTIFICATIONS not granted; skip showing notification id=${snapshot.id}")
            return
        }

        ensureReminderNotificationChannel(context)

        val launchIntent = Intent(context, MainActivity::class.java).apply {
            putExtra("reminder_id", snapshot.id)
        }
        val contentIntent = PendingIntent.getActivity(
            context,
            snapshot.id,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val contentText = if (snapshot.note.isNotEmpty()) snapshot.note else "点击查看提醒"
        val builder = NotificationCompat.Builder(context, NOTIFICATION_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(snapshot.title)
            .setContentText(contentText)
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setContentIntent(contentIntent)
            .setWhen(now)

        // On Android O+ sound/vibration are governed by the notification channel.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            if (snapshot.sound) {
                builder.setSound(Settings.System.DEFAULT_NOTIFICATION_URI)
            }
            if (snapshot.vibrate) {
                builder.setVibrate(longArrayOf(0, 250, 250, 250))
            }
        }

        NotificationManagerCompat.from(context).notify(snapshot.id, builder.build())
    }

    @SuppressLint("MissingPermission")
    private fun showTestNotification(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            Log.w(TAG, "POST_NOTIFICATIONS not granted; skip test notification")
            return
        }
        ensureReminderNotificationChannel(context)

        // 测试通知不带 reminder_id，点击只回首页，不进入不存在的提醒详情。
        val launchIntent = Intent(context, MainActivity::class.java)
        val contentIntent = PendingIntent.getActivity(
            context,
            TEST_ALARM_REQUEST_CODE,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val now = System.currentTimeMillis()
        val builder = NotificationCompat.Builder(context, NOTIFICATION_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("准时测试提醒")
            .setContentText("如果你在该时间听到声音并看到横幅，说明当前配置可以准时提醒")
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setContentIntent(contentIntent)
            .setWhen(now)
        NotificationManagerCompat.from(context).notify(TEST_NOTIFICATION_ID, builder.build())
    }

}
