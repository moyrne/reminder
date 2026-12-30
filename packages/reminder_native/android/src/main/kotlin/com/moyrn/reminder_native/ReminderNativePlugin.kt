package com.moyrn.reminder_native

import com.moyrn.reminder.ReminderNativeBridge
import io.flutter.embedding.engine.plugins.FlutterPlugin

class ReminderNativePlugin : FlutterPlugin {
    private var bridge: ReminderNativeBridge? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        bridge?.dispose()
        bridge = ReminderNativeBridge(binding.applicationContext, binding.binaryMessenger)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        bridge?.dispose()
        bridge = null
    }
}
