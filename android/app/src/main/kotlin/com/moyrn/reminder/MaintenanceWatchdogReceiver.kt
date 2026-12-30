package com.moyrn.reminder

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Inexact periodic native watchdog. Survives SCHEDULE_EXACT_ALARM revocation
 * and heals missing reminder alarms without starting a Flutter engine.
 */
class MaintenanceWatchdogReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_WATCHDOG_TICK) return
        val appContext = context.applicationContext
        try {
            restoreAllSnapshotsNatively(appContext, deliverRecentMissed = true)
            scheduleMaintenanceWatchdog(appContext)
        } catch (t: Throwable) {
            android.util.Log.w("MaintenanceWatchdog", "Watchdog restore failed", t)
        }
    }
}
