package com.orbitvault.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Interactive Orbit Pulse widget.
 *
 * The widget owns a small persisted snapshot of today's habits. Its check and
 * skip buttons mutate that snapshot and queue the exact change for Flutter,
 * which merges it into the local repository and Firestore. Keeping the queue in
 * SharedPreferences means taps survive app restarts and device reboots.
 */
class OrbitPulseWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        appWidgetIds.forEach { updateWidget(context, appWidgetManager, it) }
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_TOGGLE -> {
                val habitId = intent.getStringExtra(EXTRA_HABIT_ID) ?: return
                toggleHabit(context, habitId)
            }
            ACTION_SKIP -> {
                val habitId = intent.getStringExtra(EXTRA_HABIT_ID) ?: return
                setHabitState(context, habitId, "skipped")
            }
            ACTION_REFRESH -> updateAll(context)
            Intent.ACTION_DATE_CHANGED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED -> updateAll(context)
            else -> super.onReceive(context, intent)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        updateWidget(context, appWidgetManager, appWidgetId, newOptions)
    }

    companion object {
        const val ACTION_CHANGED = "com.orbitvault.app.ORBIT_PULSE_WIDGET_CHANGED"
        const val ACTION_TOGGLE = "com.orbitvault.app.ORBIT_PULSE_WIDGET_TOGGLE"
        const val ACTION_SKIP = "com.orbitvault.app.ORBIT_PULSE_WIDGET_SKIP"
        const val ACTION_REFRESH = "com.orbitvault.app.ORBIT_PULSE_WIDGET_REFRESH"
        const val EXTRA_HABIT_ID = "com.orbitvault.app.extra.PULSE_HABIT_ID"

        private const val PREFS = "orbit_pulse_widget"
        private const val SNAPSHOT_KEY = "today"
        private const val MUTATIONS_KEY = "mutations"
        private const val OWNER_KEY = "owner_uid"
        private const val MAX_MUTATIONS = 500

        private val lock = Any()

        private fun dateKey(date: Date = Date()): String =
            SimpleDateFormat("yyyy-MM-dd", Locale.US).format(date)

        private fun preferences(context: Context) =
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        /**
         * Scopes the cached widget data to the signed-in account. Switching
         * accounts clears the previous snapshot and pending changes.
         */
        fun prepareForUser(context: Context, uid: String): Boolean {
            if (uid.isBlank()) return false
            synchronized(lock) {
                val prefs = preferences(context)
                val current = prefs.getString(OWNER_KEY, null)
                if (current == uid) return false
                val editor = prefs.edit().putString(OWNER_KEY, uid)
                if (!current.isNullOrBlank()) {
                    editor.putString(SNAPSHOT_KEY, "{}")
                    editor.putString(MUTATIONS_KEY, "[]")
                }
                editor.commit()
                return true
            }
        }

        fun clear(context: Context) {
            synchronized(lock) {
                preferences(context).edit().clear().commit()
            }
            updateAll(context)
        }

        fun updateToday(
            context: Context,
            date: String,
            habits: List<Map<String, Any?>>,
            done: Int,
            partial: Int,
            total: Int,
            streak: Int,
            goal: String,
        ) {
            synchronized(lock) {
                val array = JSONArray()
                habits.take(30).forEach { habit ->
                    array.put(
                        JSONObject().apply {
                            put("id", habit["id"]?.toString() ?: "")
                            put("name", habit["name"]?.toString() ?: "Habit")
                            put("state", habit["state"]?.toString() ?: "none")
                            put(
                                "streak",
                                (habit["streak"] as? Number)?.toInt() ?: 0,
                            )
                        },
                    )
                }
                val snapshot = JSONObject().apply {
                    put("date", date)
                    put("habits", array)
                    put("done", done)
                    put("partial", partial)
                    put("total", total)
                    put("streak", streak)
                    put("goal", goal)
                    put("updatedAt", System.currentTimeMillis())
                }
                preferences(context)
                    .edit()
                    .putString(SNAPSHOT_KEY, snapshot.toString())
                    .commit()
            }
            updateAll(context)
        }

        fun getPendingChanges(context: Context): String = synchronized(lock) {
            val prefs = preferences(context)
            val pending = prefs.getString(MUTATIONS_KEY, "[]") ?: "[]"
            prefs.edit().putString(MUTATIONS_KEY, "[]").commit()
            pending
        }

        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, OrbitPulseWidgetProvider::class.java),
            )
            ids.forEach { updateWidget(context, manager, it) }
        }

        private fun toggleHabit(context: Context, habitId: String) {
            val current = stateFor(context, habitId)
            val next = if (current == "done" || current == "partial") {
                "none"
            } else {
                "done"
            }
            setHabitState(context, habitId, next)
        }

        private fun stateFor(context: Context, habitId: String): String =
            synchronized(lock) {
                val habits = readSnapshot(context).optJSONArray("habits")
                    ?: JSONArray()
                (0 until habits.length())
                    .mapNotNull { habits.optJSONObject(it) }
                    .firstOrNull { it.optString("id") == habitId }
                    ?.optString("state", "none")
                    ?: "none"
            }

        private fun setHabitState(
            context: Context,
            habitId: String,
            state: String,
        ) {
            synchronized(lock) {
                val snapshot = readSnapshot(context)
                val date = snapshot.optString("date", dateKey())
                val habits = snapshot.optJSONArray("habits") ?: return
                var changed = false
                for (index in 0 until habits.length()) {
                    val habit = habits.optJSONObject(index) ?: continue
                    if (habit.optString("id") != habitId) continue
                    habit.put("state", state)
                    habits.put(index, habit)
                    changed = true
                    break
                }
                if (!changed) return
                snapshot.put("habits", habits)
                snapshot.put("date", date)
                recomputeCounts(snapshot, habits)
                snapshot.put("updatedAt", System.currentTimeMillis())
                preferences(context)
                    .edit()
                    .putString(SNAPSHOT_KEY, snapshot.toString())
                    .commit()
                recordMutationLocked(context, habitId, date, state)
            }
            notifyChanged(context)
            updateAll(context)
        }

        private fun recomputeCounts(snapshot: JSONObject, habits: JSONArray) {
            var done = 0
            var partial = 0
            for (index in 0 until habits.length()) {
                when (habits.optJSONObject(index)?.optString("state", "none")) {
                    "done" -> done++
                    "partial" -> partial++
                }
            }
            snapshot.put("done", done)
            snapshot.put("partial", partial)
            snapshot.put("total", habits.length())
        }

        private fun recordMutationLocked(
            context: Context,
            habitId: String,
            date: String,
            state: String,
        ) {
            val prefs = preferences(context)
            val mutations = runCatching {
                JSONArray(prefs.getString(MUTATIONS_KEY, "[]"))
            }.getOrElse { JSONArray() }
            mutations.put(
                JSONObject().apply {
                    put("habitId", habitId)
                    put("date", date)
                    put("state", state)
                    put("at", System.currentTimeMillis())
                },
            )
            while (mutations.length() > MAX_MUTATIONS) mutations.remove(0)
            prefs.edit().putString(MUTATIONS_KEY, mutations.toString()).commit()
        }

        private fun readSnapshot(context: Context): JSONObject =
            runCatching {
                JSONObject(preferences(context).getString(SNAPSHOT_KEY, "{}"))
            }.getOrElse { JSONObject() }

        private fun notifyChanged(context: Context) {
            context.sendBroadcast(
                Intent(ACTION_CHANGED).setPackage(context.packageName),
            )
        }

        private fun updateWidget(
            context: Context,
            manager: AppWidgetManager,
            appWidgetId: Int,
            options: Bundle = manager.getAppWidgetOptions(appWidgetId),
        ) {
            try {
                val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
                val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
                val layout = when {
                    width >= 240 -> R.layout.orbit_pulse_widget_wide
                    height >= 175 -> R.layout.orbit_pulse_widget_tall
                    else -> R.layout.orbit_pulse_widget
                }
                val rowCount = if (layout == R.layout.orbit_pulse_widget) 2 else 4
                val views = RemoteViews(context.packageName, layout)
                val today = dateKey()
                val snapshot = readSnapshot(context)
                val fresh = snapshot.optString("date", "") == today
                val rawHabits = if (fresh) {
                    snapshot.optJSONArray("habits") ?: JSONArray()
                } else {
                    JSONArray()
                }
                val habits = (0 until rawHabits.length())
                    .mapNotNull { rawHabits.optJSONObject(it) }
                val done = if (fresh) snapshot.optInt("done", 0) else 0
                val total = if (fresh) snapshot.optInt("total", habits.size) else 0
                val partial = if (fresh) snapshot.optInt("partial", 0) else 0
                val streak = if (fresh) snapshot.optInt("streak", 0) else 0
                val goal = if (fresh) snapshot.optString("goal", "") else ""

                views.setTextViewText(R.id.orbit_pulse_widget_subtitle, if (fresh) {
                    when {
                        total == 0 -> "A FRESH DAY · OPEN ORBIT TO PLAN"
                        done >= total -> "ALL $total COMPLETE · NICE WORK"
                        else -> "$done / $total COMPLETE" + if (partial > 0) " · $partial PARTIAL" else ""
                    }
                } else {
                    "A FRESH DAY · OPEN ORBIT TO REFRESH"
                })
                views.setProgressBar(
                    R.id.orbit_pulse_widget_progress,
                    100,
                    if (total == 0) 0 else done * 100 / total,
                    false,
                )
                views.setTextViewText(
                    R.id.orbit_pulse_widget_streak,
                    if (streak > 0) "BEST ACTIVE STREAK · $streak DAYS" else "START A STREAK",
                )
                views.setTextViewText(
                    R.id.orbit_pulse_widget_goal,
                    goal.ifBlank { "Set a goal and give it a little momentum." },
                )

                val rowIds = intArrayOf(
                    R.id.orbit_pulse_habit_row_1,
                    R.id.orbit_pulse_habit_row_2,
                    R.id.orbit_pulse_habit_row_3,
                    R.id.orbit_pulse_habit_row_4,
                )
                val checkIds = intArrayOf(
                    R.id.orbit_pulse_habit_check_1,
                    R.id.orbit_pulse_habit_check_2,
                    R.id.orbit_pulse_habit_check_3,
                    R.id.orbit_pulse_habit_check_4,
                )
                val textIds = intArrayOf(
                    R.id.orbit_pulse_habit_text_1,
                    R.id.orbit_pulse_habit_text_2,
                    R.id.orbit_pulse_habit_text_3,
                    R.id.orbit_pulse_habit_text_4,
                )
                val skipIds = intArrayOf(
                    R.id.orbit_pulse_habit_skip_1,
                    R.id.orbit_pulse_habit_skip_2,
                    R.id.orbit_pulse_habit_skip_3,
                    R.id.orbit_pulse_habit_skip_4,
                )

                for (index in rowIds.indices) {
                    val visible = fresh && index < rowCount && index < habits.size
                    views.setViewVisibility(
                        rowIds[index],
                        if (visible) View.VISIBLE else View.GONE,
                    )
                    if (!visible) continue
                    val habit = habits[index]
                    val id = habit.optString("id")
                    val state = habit.optString("state", "none")
                    val label = habit.optString("name", "Habit")
                    val habitStreak = habit.optInt("streak", 0)
                    views.setTextViewText(
                        textIds[index],
                        label + if (habitStreak > 1) "  ·  $habitStreak" else "",
                    )
                    views.setTextViewText(
                        checkIds[index],
                        when (state) {
                            "done" -> "✓"
                            "partial" -> "◐"
                            "skipped" -> "–"
                            else -> "○"
                        },
                    )
                    views.setTextColor(
                        checkIds[index],
                        when (state) {
                            "done" -> 0xFF8EE6D1.toInt()
                            "partial" -> 0xFFFFD978.toInt()
                            "skipped" -> 0xFF8B8798.toInt()
                            else -> 0xFFAA96FF.toInt()
                        },
                    )
                    views.setTextColor(
                        textIds[index],
                        if (state == "done") 0xFF8B8798.toInt() else 0xFFD0CCDC.toInt(),
                    )
                    views.setOnClickPendingIntent(
                        rowIds[index],
                        openAppIntent(context, appWidgetId),
                    )
                    views.setOnClickPendingIntent(
                        checkIds[index],
                        toggleIntent(
                            context,
                            appWidgetId * 100 + index,
                            id,
                        ),
                    )
                    views.setOnClickPendingIntent(
                        skipIds[index],
                        skipIntent(
                            context,
                            appWidgetId * 100 + index + 40,
                            id,
                        ),
                    )
                }

                views.setViewVisibility(
                    R.id.orbit_pulse_widget_empty,
                    if (fresh && habits.isEmpty()) View.VISIBLE else View.GONE,
                )
                views.setOnClickPendingIntent(
                    R.id.orbit_pulse_widget_open,
                    openAppIntent(context, appWidgetId),
                )
                views.setOnClickPendingIntent(
                    R.id.orbit_pulse_widget_refresh,
                    refreshIntent(context, appWidgetId),
                )
                views.setOnClickPendingIntent(
                    R.id.orbit_pulse_widget_root,
                    openAppIntent(context, appWidgetId),
                )
                manager.updateAppWidget(appWidgetId, views)
            } catch (_: Exception) {
                try {
                    val fallback = RemoteViews(
                        context.packageName,
                        R.layout.orbit_pulse_widget,
                    )
                    fallback.setTextViewText(
                        R.id.orbit_pulse_widget_subtitle,
                        "OPEN ORBIT TO REFRESH PULSE",
                    )
                    fallback.setTextViewText(
                        R.id.orbit_pulse_widget_empty,
                        "Tap to open Orbit Pulse",
                    )
                    manager.updateAppWidget(appWidgetId, fallback)
                } catch (_: Exception) {
                    // The launcher will retry on its next update.
                }
            }
        }

        private fun openAppIntent(context: Context, appWidgetId: Int): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                putExtra(MainActivity.EXTRA_OPEN_ORBIT_PULSE_FROM_WIDGET, true)
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP,
                )
            }
            return PendingIntent.getActivity(
                context,
                7200 + appWidgetId,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun refreshIntent(context: Context, appWidgetId: Int): PendingIntent {
            val intent = Intent(context, OrbitPulseWidgetProvider::class.java).apply {
                action = ACTION_REFRESH
            }
            return PendingIntent.getBroadcast(
                context,
                7300 + appWidgetId,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun toggleIntent(
            context: Context,
            requestCode: Int,
            habitId: String,
        ): PendingIntent {
            val intent = Intent(context, OrbitPulseWidgetProvider::class.java).apply {
                action = ACTION_TOGGLE
                putExtra(EXTRA_HABIT_ID, habitId)
            }
            return PendingIntent.getBroadcast(
                context,
                7400 + requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun skipIntent(
            context: Context,
            requestCode: Int,
            habitId: String,
        ): PendingIntent {
            val intent = Intent(context, OrbitPulseWidgetProvider::class.java).apply {
                action = ACTION_SKIP
                putExtra(EXTRA_HABIT_ID, habitId)
            }
            return PendingIntent.getBroadcast(
                context,
                7800 + requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }
}
