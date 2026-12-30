package com.moyrn.reminder

import android.content.Context
import android.util.Log
import org.json.JSONObject

/**
 * Pure SharedPreferences mirror of reminder rules used by headless native sync.
 * Never opens SQLite: only the main Dart engine touches reminder.sqlite.
 */
object ReminderRules {
    fun putAll(context: Context, arguments: Any?): Boolean {
        val list = arguments as? List<*> ?: return false
        val prefs = context.applicationContext
            .getSharedPreferences(PREFS_RULES, Context.MODE_PRIVATE)
        val editor = prefs.edit().clear()
        for (item in list) {
            val map = item as? Map<*, *> ?: continue
            val id = (map["id"] as? Number)?.toInt() ?: continue
            if (id <= 0) continue
            editor.putString(id.toString(), ruleToJson(map, id).toString())
        }
        // apply() 同步更新内存快照（跨线程立即可见）并异步合并磁盘写，避免在 Android 主线程同步写盘。
        editor.apply()
        return true
    }

    fun put(context: Context, arguments: Any?): Boolean {
        val map = arguments as? Map<*, *> ?: return false
        val id = (map["id"] as? Number)?.toInt() ?: return false
        if (id <= 0) return false
        context.applicationContext
            .getSharedPreferences(PREFS_RULES, Context.MODE_PRIVATE)
            .edit()
            .putString(id.toString(), ruleToJson(map, id).toString())
            .apply()
        return true
    }

    fun remove(context: Context, arguments: Any?): Boolean {
        val id = (arguments as? Number)?.toInt() ?: return false
        context.applicationContext
            .getSharedPreferences(PREFS_RULES, Context.MODE_PRIVATE)
            .edit()
            .remove(id.toString())
            .apply()
        return true
    }

    fun getAll(context: Context): List<Map<String, Any?>> {
        val prefs = context.applicationContext
            .getSharedPreferences(PREFS_RULES, Context.MODE_PRIVATE)
        val result = ArrayList<Map<String, Any?>>()
        val keys = prefs.all.keys.sortedBy { it.toIntOrNull() ?: 0 }
        for (key in keys) {
            try {
                val raw = prefs.getString(key, null) ?: continue
                val obj = JSONObject(raw)
                val id = obj.optInt("id", key.toIntOrNull() ?: 0)
                if (id <= 0) continue
                result.add(
                    mapOf(
                        "id" to id,
                        "title" to obj.optString("title", ""),
                        "note" to obj.optString("note", ""),
                        "startLocal" to obj.optString("startLocal", ""),
                        "ruleJson" to obj.optString("ruleJson", ""),
                        "enabled" to obj.optBoolean("enabled", true)
                    )
                )
            } catch (e: Exception) {
                Log.w("ReminderRules", "Skipping invalid rule mirror entry key=$key", e)
            }
        }
        return result
    }

    private fun ruleToJson(map: Map<*, *>, id: Int): JSONObject {
        return JSONObject()
            .put("id", id)
            .put("title", map["title"] as? String ?: "")
            .put("note", map["note"] as? String ?: "")
            .put("startLocal", map["startLocal"] as? String ?: "")
            .put("ruleJson", map["ruleJson"] as? String ?: "")
            .put("enabled", map["enabled"] as? Boolean ?: true)
    }
}
