package com.moyrn.reminder

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

class SystemEventReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "SystemEventReceiver"
        private const val ACTION_EXACT_ALARM_PERMISSION_CHANGED =
            "android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val appContext = context.applicationContext
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            ACTION_EXACT_ALARM_PERMISSION_CHANGED -> {
                scheduleMaintenanceWatchdog(appContext)
                try {
                    restoreAllSnapshotsNatively(appContext, deliverRecentMissed = false)
                } catch (e: Exception) {
                    Log.w(TAG, "Failed to restore alarms on ${intent.action}", e)
                }
                scheduleReminderSyncJob(appContext, 2000L)
            }
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED -> {
                try {
                    cancelCurrentPendingIntentsKeepSnapshots(appContext)
                } catch (e: Exception) {
                    Log.w(TAG, "Failed to cancel PendingIntents on ${intent.action}", e)
                }
                scheduleReminderSyncJob(appContext, 0L)
            }
            else -> Unit
        }
    }

    private fun cancelCurrentPendingIntentsKeepSnapshots(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_SNAPSHOTS, Context.MODE_PRIVATE)
        for (key in prefs.all.keys.toList()) {
            val keyId = key.toIntOrNull()
            if (keyId != null) {
                ReminderAlarms.cancel(context, keyId)
            }
        }
    }
}
