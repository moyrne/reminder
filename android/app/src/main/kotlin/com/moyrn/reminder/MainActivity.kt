package com.moyrn.reminder

import android.content.Context
import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureLaunchReminder(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureLaunchReminder(intent)
    }

    private fun captureLaunchReminder(intent: Intent?) {
        val reminderId = intent?.getIntExtra("reminder_id", -1) ?: -1
        if (reminderId > 0) {
            getSharedPreferences("reminder_launch", Context.MODE_PRIVATE)
                .edit()
                .putInt("launch_reminder_id", reminderId)
                .commit()
        }
    }
}
