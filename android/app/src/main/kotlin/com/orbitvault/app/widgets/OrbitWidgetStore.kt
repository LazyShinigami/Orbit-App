package com.orbitvault.app.widgets

import android.content.Context
import android.content.Intent
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Single native persistence layer for every Orbit widget.
 *
 * Snapshots are pushed by Flutter (or derived from native pedometer data) and
 * are scoped to the signed-in Firebase uid. Widget-originated edits are applied
 * optimistically to the snapshot and queued so Flutter can merge them into the
 * real repositories and sync them to Firestore when it next runs.
 */
object OrbitWidgetStore {
    const val ACTION_CHANGED = "com.orbitvault.app.widgets.CHANGED"
    const val EXTRA_SERVICE = "com.orbitvault.app.widgets.extra.SERVICE"

    private const val PREFS = "orbit_widgets_v1"
    private const val OWNER_KEY = "owner_uid"
    private const val MUTATIONS_KEY = "mutations"
    private const val MAX_MUTATIONS = 600
    private const val SESSION_START_KEY = "pedometer_session_start"
    private const val SESSION_END_KEY = "pedometer_session_end"
    private const val SESSION_STEPS_KEY = "pedometer_session_steps"
    private const val SESSION_DISTANCE_KEY = "pedometer_session_distance"
    private const val SESSION_GOAL_KEY = "pedometer_session_goal"

    private val lock = Any()

    private fun preferences(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun snapshotKey(service: OrbitWidgetService) = "snapshot_${service.key}"
    private fun configKey(widgetId: Int) = "config_$widgetId"

    fun dateKey(date: Date = Date()): String =
        SimpleDateFormat("yyyy-MM-dd", Locale.US).format(date)

    /** Clears account-scoped data when the signed-in user changes. */
    fun prepareForUser(context: Context, uid: String): Boolean {
        if (uid.isBlank()) return false
        synchronized(lock) {
            val prefs = preferences(context)
            val current = prefs.getString(OWNER_KEY, null)
            if (current == uid) return false
            val editor = prefs.edit().putString(OWNER_KEY, uid)
            if (!current.isNullOrBlank()) {
                OrbitWidgetService.entries.forEach { service ->
                    editor.putString(snapshotKey(service), "{}")
                }
                editor.putString(MUTATIONS_KEY, "[]")
                // Keep each widget's visual configuration but drop account selections.
                prefs.all.keys
                    .filter { it.startsWith("config_") }
                    .forEach { key ->
                        val config = readJson(prefs.getString(key, "{}"))
                        val cleaned = JSONObject()
                            .put("kind", config.optString("kind"))
                            .put("theme", config.optString("theme", "system"))
                        editor.putString(key, cleaned.toString())
                    }
            }
            editor.commit()
            return true
        }
    }

    fun saveSnapshot(context: Context, service: OrbitWidgetService, json: String) {
        synchronized(lock) {
            preferences(context)
                .edit()
                .putString(snapshotKey(service), json)
                .commit()
        }
        OrbitWidgetRenderer.updateService(context, service)
    }

    fun snapshot(context: Context, service: OrbitWidgetService): JSONObject =
        synchronized(lock) { readJson(preferences(context).getString(snapshotKey(service), "{}")) }

    fun historySnapshot(context: Context): JSONObject {
        val array = JSONArray()
        runCatching {
            com.orbitvault.app.PedometerDataStore.history(context, 7)
        }.getOrElse { emptyList() }.forEach { day ->
            array.put(
                JSONObject()
                    .put("date", day["date"])
                    .put("steps", day["steps"])
                    .put("distanceMeters", day["distanceMeters"]),
            )
        }
        return JSONObject().put("history", array)
    }

    fun config(context: Context, widgetId: Int): JSONObject = synchronized(lock) {
        readJson(preferences(context).getString(configKey(widgetId), "{}"))
    }

    /**
     * Stores per-instance configuration. Multiple instances of the same widget
     * can therefore show different notes, memories or photos.
     */
    fun saveConfig(context: Context, widgetId: Int, config: JSONObject) {
        synchronized(lock) {
            preferences(context).edit().putString(configKey(widgetId), config.toString()).commit()
        }
        OrbitWidgetRenderer.updateAll(context)
    }

    fun removeConfig(context: Context, widgetId: Int) {
        synchronized(lock) {
            preferences(context).edit().remove(configKey(widgetId)).commit()
        }
    }

    /**
     * Mutations are written straight to prefs so a tap survives a process death
     * before Flutter consumes it.
     */
    fun saveMutation(context: Context, service: OrbitWidgetService, mutation: JSONObject) {
        synchronized(lock) {
            val prefs = preferences(context)
            val mutations = readArray(prefs.getString(MUTATIONS_KEY, "[]"))
            mutations.put(mutation.put("service", service.key).put("at", System.currentTimeMillis()))
            while (mutations.length() > MAX_MUTATIONS) mutations.remove(0)
            prefs.edit().putString(MUTATIONS_KEY, mutations.toString()).commit()
        }
        notifyChanged(context, service)
    }

    fun takeMutations(context: Context): String = synchronized(lock) {
        val prefs = preferences(context)
        val pending = prefs.getString(MUTATIONS_KEY, "[]") ?: "[]"
        prefs.edit().putString(MUTATIONS_KEY, "[]").commit()
        pending
    }

    /** Puts back mutations that Flutter could not apply, keeping retry order. */
    fun restoreMutations(context: Context, json: String) {
        val restored = readArray(json)
        if (restored.length() == 0) return
        synchronized(lock) {
            val prefs = preferences(context)
            val current = readArray(prefs.getString(MUTATIONS_KEY, "[]"))
            val merged = JSONArray()
            for (index in 0 until restored.length()) {
                merged.put(restored.opt(index))
            }
            for (index in 0 until current.length()) {
                merged.put(current.opt(index))
            }
            while (merged.length() > MAX_MUTATIONS) merged.remove(0)
            prefs.edit().putString(MUTATIONS_KEY, merged.toString()).commit()
        }
    }

    fun clear(context: Context) {
        synchronized(lock) {
            val prefs = preferences(context)
            val editor = prefs.edit()
            // Keep each placed widget's theme and selection so signing back in
            // restores the same layout on the same instance.
            prefs.all.keys
                .filterNot { it.startsWith("config_") }
                .forEach { editor.remove(it) }
            editor.commit()
        }
        OrbitWidgetRenderer.updateAll(context)
    }

    fun notifyChanged(context: Context, service: OrbitWidgetService) {
        context.sendBroadcast(
            Intent(ACTION_CHANGED)
                .setPackage(context.packageName)
                .putExtra(EXTRA_SERVICE, service.key),
        )
    }

    /** Applies a widget row tap optimistically and queues it for Flutter. */
    fun handleRowAction(
        context: Context,
        service: OrbitWidgetService,
        action: String,
        id: String,
        date: String,
    ): Boolean {
        val changed = when (service) {
            OrbitWidgetService.PLANNER -> togglePlannerTask(context, action, date, id)
            OrbitWidgetService.HABITS -> updateHabit(context, action, date, id)
            OrbitWidgetService.PERIOD -> logPeriod(context, action, date, id)
            else -> false
        }
        if (changed) {
            notifyChanged(context, service)
            OrbitWidgetRenderer.updateService(context, service)
        }
        return changed
    }

    private fun togglePlannerTask(context: Context, action: String, date: String, taskId: String): Boolean {
        if (action != "toggle") return false
        synchronized(lock) {
            val snapshot = readJson(
                preferences(context).getString(snapshotKey(OrbitWidgetService.PLANNER), "{}"),
            )
            val day = snapshot.optJSONObject("days")?.optJSONObject(date) ?: return false
            val tasks = day.optJSONArray("tasks") ?: return false
            var changed = false
            for (index in 0 until tasks.length()) {
                val task = tasks.optJSONObject(index) ?: continue
                if (task.optString("id") != taskId) continue
                task.put("done", !task.optBoolean("done"))
                tasks.put(index, task)
                changed = true
                break
            }
            if (!changed) return false
            day.put("tasks", tasks)
            snapshot.optJSONObject("days")?.put(date, day)
            preferences(context)
                .edit()
                .putString(snapshotKey(OrbitWidgetService.PLANNER), snapshot.toString())
                .commit()
            queueLocked(
                context,
                OrbitWidgetService.PLANNER,
                JSONObject()
                    .put("action", "toggle")
                    .put("date", date)
                    .put("taskId", taskId),
            )
            return true
        }
    }

    private fun updateHabit(context: Context, action: String, date: String, habitId: String): Boolean {
        if (action != "toggle" && action != "skip" && action != "partial") return false
        synchronized(lock) {
            val snapshot = readJson(
                preferences(context).getString(snapshotKey(OrbitWidgetService.HABITS), "{}"),
            )
            val habits = snapshot.optJSONArray("habits") ?: return false
            var next: String? = null
            for (index in 0 until habits.length()) {
                val habit = habits.optJSONObject(index) ?: continue
                if (habit.optString("id") != habitId) continue
                val current = habit.optString("state", "none")
                next = when (action) {
                    "skip" -> if (current == "skipped") "none" else "skipped"
                    "partial" -> if (current == "partial") "none" else "partial"
                    else -> if (current == "done") "none" else "done"
                }
                habit.put("state", next)
                habits.put(index, habit)
                break
            }
            if (next == null) return false
            snapshot.put("habits", habits)
            val done = (0 until habits.length()).count {
                habits.optJSONObject(it)?.optString("state") == "done"
            }
            val partial = (0 until habits.length()).count {
                habits.optJSONObject(it)?.optString("state") == "partial"
            }
            snapshot.put("done", done)
            snapshot.put("partial", partial)
            snapshot.put("total", habits.length())
            preferences(context)
                .edit()
                .putString(snapshotKey(OrbitWidgetService.HABITS), snapshot.toString())
                .commit()
            queueLocked(
                context,
                OrbitWidgetService.HABITS,
                JSONObject()
                    .put("action", "setState")
                    .put("date", date)
                    .put("habitId", habitId)
                    .put("state", next),
            )
            return true
        }
    }

    private fun logPeriod(context: Context, action: String, date: String, value: String): Boolean {
        if (action !in setOf("startPeriod", "flow", "mood", "symptom")) return false
        synchronized(lock) {
            val snapshot = readJson(
                preferences(context).getString(snapshotKey(OrbitWidgetService.PERIOD), "{}"),
            )
            snapshot.put("lastAction", action)
            snapshot.put("lastActionDate", date)
            preferences(context)
                .edit()
                .putString(snapshotKey(OrbitWidgetService.PERIOD), snapshot.toString())
                .commit()
            queueLocked(
                context,
                OrbitWidgetService.PERIOD,
                JSONObject()
                    .put("action", action)
                    .put("date", date)
                    .put("value", value),
            )
            return true
        }
    }

    private fun queueLocked(context: Context, service: OrbitWidgetService, mutation: JSONObject) {
        val prefs = preferences(context)
        val mutations = readArray(prefs.getString(MUTATIONS_KEY, "[]"))
        mutations.put(mutation.put("service", service.key).put("at", System.currentTimeMillis()))
        while (mutations.length() > MAX_MUTATIONS) mutations.remove(0)
        prefs.edit().putString(MUTATIONS_KEY, mutations.toString()).commit()
    }

    // --- Live walking session -------------------------------------------------

    fun startSession(context: Context) {
        val snapshot = com.orbitvault.app.PedometerDataStore.snapshot(context)
        synchronized(lock) {
            preferences(context).edit()
                .putLong(SESSION_START_KEY, System.currentTimeMillis())
                .putLong(SESSION_END_KEY, 0L)
                .putInt(SESSION_STEPS_KEY, snapshot.steps)
                .putFloat(SESSION_DISTANCE_KEY, snapshot.distanceMeters.toFloat())
                .putInt(SESSION_GOAL_KEY, snapshot.goal)
                .commit()
        }
        com.orbitvault.app.PedometerDataStore.setTracking(context, true)
        OrbitWidgetRenderer.updateService(context, OrbitWidgetService.PEDOMETER)
    }

    fun stopSession(context: Context) {
        synchronized(lock) {
            preferences(context).edit()
                .putLong(SESSION_END_KEY, System.currentTimeMillis())
                .commit()
        }
        com.orbitvault.app.PedometerDataStore.setTracking(context, false)
        OrbitWidgetRenderer.updateService(context, OrbitWidgetService.PEDOMETER)
    }

    fun sessionStart(context: Context): Long = synchronized(lock) {
        preferences(context).getLong(SESSION_START_KEY, 0L)
    }

    fun sessionEnd(context: Context): Long = synchronized(lock) {
        preferences(context).getLong(SESSION_END_KEY, 0L)
    }

    fun sessionActive(context: Context): Boolean = sessionStart(context) > 0L && sessionEnd(context) <= 0L

    fun sessionBaselineSteps(context: Context): Int = synchronized(lock) {
        preferences(context).getInt(SESSION_STEPS_KEY, 0)
    }

    fun sessionBaselineDistance(context: Context): Double = synchronized(lock) {
        preferences(context).getFloat(SESSION_DISTANCE_KEY, 0f).toDouble()
    }

    fun elapsedMillis(context: Context): Long {
        val start = sessionStart(context)
        if (start <= 0L) return 0L
        val end = sessionEnd(context)
        val finish = if (end > 0L) end else System.currentTimeMillis()
        return (finish - start).coerceAtLeast(0L)
    }

    private fun readJson(raw: String?): JSONObject = runCatching {
        JSONObject(raw ?: "{}")
    }.getOrElse { JSONObject() }

    private fun readArray(raw: String?): JSONArray = runCatching {
        JSONArray(raw ?: "[]")
    }.getOrElse { JSONArray() }
}
