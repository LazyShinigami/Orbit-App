package com.orbitvault.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Interactive Day Planner widget.
 *
 * The widget owns a small persisted copy of each day so its buttons and the
 * native editor can work while Flutter is not running. Every mutation is also
 * queued for the Flutter app, which merges it into the local planner and syncs
 * Firestore when the app next becomes active.
 */
class DayPlannerWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        ids.forEach { updateWidget(context, manager, it) }
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_TOGGLE -> {
                val date = intent.getStringExtra(EXTRA_DATE) ?: return
                val taskId = intent.getStringExtra(EXTRA_TASK_ID) ?: return
                toggleTask(context, date, taskId)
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
        manager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        updateWidget(context, manager, appWidgetId, newOptions)
    }

    companion object {
        const val ACTION_CHANGED = "com.orbitvault.app.DAY_PLANNER_WIDGET_CHANGED"
        const val ACTION_TOGGLE = "com.orbitvault.app.DAY_PLANNER_WIDGET_TOGGLE"
        const val ACTION_REFRESH = "com.orbitvault.app.DAY_PLANNER_WIDGET_REFRESH"
        const val EXTRA_DATE = "com.orbitvault.app.extra.PLANNER_DATE"
        const val EXTRA_TASK_ID = "com.orbitvault.app.extra.PLANNER_TASK_ID"
        const val EXTRA_DELETE_ONLY = "com.orbitvault.app.extra.PLANNER_DELETE_ONLY"

        private const val PREFS = "orbit_day_planner_widget"
        private const val DAYS_KEY = "days"
        private const val MUTATIONS_KEY = "mutations"
        private const val OWNER_KEY = "owner_uid"
        private const val MAX_MUTATIONS = 300

        private val lock = Any()

        private fun dateKey(date: Date = Date()): String =
            SimpleDateFormat("yyyy-MM-dd", Locale.US).format(date)

        private fun preferences(context: Context) =
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        /**
         * Keeps the widget's cached plan scoped to the signed-in account.
         * Switching users clears the previous account's cached tasks so they
         * cannot leak into the next account's planner.
         */
        fun prepareForUser(context: Context, uid: String): Boolean {
            if (uid.isBlank()) return false
            synchronized(lock) {
                val prefs = preferences(context)
                val current = prefs.getString(OWNER_KEY, null)
                if (current == uid) return false
                val editor = prefs.edit().putString(OWNER_KEY, uid)
                if (!current.isNullOrBlank()) {
                    editor.putString(DAYS_KEY, "{}")
                    editor.putString(MUTATIONS_KEY, "[]")
                }
                editor.commit()
                return true
            }
        }

        /** Removes cached planner data, for example when the user signs out. */
        fun clear(context: Context) {
            synchronized(lock) {
                preferences(context).edit().clear().commit()
            }
            updateAll(context)
        }

        fun updateDay(
            context: Context,
            date: String,
            intention: String,
            tasks: List<Map<String, Any?>>,
        ) {
            synchronized(lock) {
                val days = readDays(context)
                val taskArray = JSONArray()
                tasks.take(100).forEach { task -> taskArray.put(copyTask(task)) }
                days.put(
                    date,
                    JSONObject().apply {
                        put("intention", intention.take(100))
                        put("tasks", taskArray)
                        put("updatedAt", System.currentTimeMillis())
                    },
                )
                preferences(context).edit().putString(DAYS_KEY, days.toString()).commit()
            }
            updateAll(context)
        }

        fun getPendingChanges(context: Context): String = synchronized(lock) {
            val preferences = preferences(context)
            val pending = preferences.getString(MUTATIONS_KEY, "[]") ?: "[]"
            preferences.edit().putString(MUTATIONS_KEY, "[]").commit()
            pending
        }

        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, DayPlannerWidgetProvider::class.java),
            )
            ids.forEach { updateWidget(context, manager, it) }
        }

        fun loadDay(context: Context, date: String): JSONObject? = synchronized(lock) {
            readDays(context).optJSONObject(date)
        }

        fun taskById(context: Context, date: String, taskId: String): JSONObject? =
            synchronized(lock) {
                val tasks = loadDay(context, date)?.optJSONArray("tasks") ?: return null
                (0 until tasks.length())
                    .mapNotNull { tasks.optJSONObject(it) }
                    .firstOrNull { it.optString("id") == taskId }
            }

        fun nextPriorityRank(
            context: Context,
            date: String,
            excludingTaskId: String? = null,
        ): Int? = synchronized(lock) {
            val tasks = loadDay(context, date)?.optJSONArray("tasks") ?: JSONArray()
            val used = (0 until tasks.length())
                .mapNotNull { tasks.optJSONObject(it) }
                .filter { it.optString("id") != excludingTaskId }
                .map { it.optInt("priorityRank", 0) }
                .toSet()
            (1..3).firstOrNull { it !in used }
        }

        fun saveTask(context: Context, date: String, task: JSONObject) {
            synchronized(lock) {
                val days = readDays(context)
                val day = days.optJSONObject(date) ?: JSONObject().apply {
                    put("intention", "")
                    put("tasks", JSONArray())
                }
                val tasks = day.optJSONArray("tasks") ?: JSONArray()
                val rank = task.optInt("priorityRank", 0)
                if (rank in 1..3) {
                    // Only three priorities exist per day; assigning a rank
                    // releases any older owner instead of duplicating it.
                    for (index in 0 until tasks.length()) {
                        val other = tasks.optJSONObject(index) ?: continue
                        if (other.optString("id") == task.optString("id")) continue
                        if (other.optInt("priorityRank", 0) == rank) {
                            other.put("priorityRank", JSONObject.NULL)
                            tasks.put(index, other)
                            recordMutationLocked(context, date, "upsert", other)
                        }
                    }
                }
                var replaced = false
                for (index in 0 until tasks.length()) {
                    if (tasks.optJSONObject(index)?.optString("id") == task.optString("id")) {
                        tasks.put(index, task)
                        replaced = true
                        break
                    }
                }
                if (!replaced) tasks.put(task)
                day.put("tasks", tasks)
                day.put("updatedAt", System.currentTimeMillis())
                days.put(date, day)
                preferences(context).edit().putString(DAYS_KEY, days.toString()).commit()
                recordMutationLocked(context, date, "upsert", task)
            }
            notifyChanged(context)
            updateAll(context)
        }

        fun deleteTask(context: Context, date: String, taskId: String): Boolean {
            val removed = synchronized(lock) {
                val days = readDays(context)
                val day = days.optJSONObject(date) ?: return false
                val tasks = day.optJSONArray("tasks") ?: JSONArray()
                var found: JSONObject? = null
                val remaining = JSONArray()
                for (index in 0 until tasks.length()) {
                    val task = tasks.optJSONObject(index) ?: continue
                    if (task.optString("id") == taskId) {
                        found = task
                    } else {
                        remaining.put(task)
                    }
                }
                if (found == null) return false
                day.put("tasks", remaining)
                day.put("updatedAt", System.currentTimeMillis())
                days.put(date, day)
                preferences(context).edit().putString(DAYS_KEY, days.toString()).commit()
                recordMutationLocked(context, date, "delete", JSONObject().put("id", taskId))
                true
            }
            if (removed) {
                notifyChanged(context)
                updateAll(context)
            }
            return removed
        }

        private fun toggleTask(context: Context, date: String, taskId: String) {
            synchronized(lock) {
                val days = readDays(context)
                val day = days.optJSONObject(date) ?: return
                val tasks = day.optJSONArray("tasks") ?: return
                var changed: JSONObject? = null
                for (index in 0 until tasks.length()) {
                    val task = tasks.optJSONObject(index) ?: continue
                    if (task.optString("id") == taskId) {
                        task.put("done", !task.optBoolean("done"))
                        tasks.put(index, task)
                        changed = task
                        break
                    }
                }
                if (changed == null) return
                day.put("tasks", tasks)
                day.put("updatedAt", System.currentTimeMillis())
                days.put(date, day)
                preferences(context).edit().putString(DAYS_KEY, days.toString()).commit()
                recordMutationLocked(context, date, "upsert", changed)
            }
            notifyChanged(context)
            updateAll(context)
        }

        private fun recordMutationLocked(
            context: Context,
            date: String,
            type: String,
            task: JSONObject,
        ) {
            val preferences = preferences(context)
            val mutations = runCatching {
                JSONArray(preferences.getString(MUTATIONS_KEY, "[]"))
            }.getOrElse { JSONArray() }
            mutations.put(
                JSONObject().apply {
                    put("date", date)
                    put("type", type)
                    put("task", task)
                    put("at", System.currentTimeMillis())
                },
            )
            while (mutations.length() > MAX_MUTATIONS) mutations.remove(0)
            preferences.edit().putString(MUTATIONS_KEY, mutations.toString()).commit()
        }

        private fun readDays(context: Context): JSONObject =
            runCatching {
                JSONObject(preferences(context).getString(DAYS_KEY, "{}"))
            }.getOrElse { JSONObject() }

        private fun copyTask(map: Map<String, Any?>): JSONObject = JSONObject().apply {
            put("id", map["id"]?.toString() ?: "")
            put("title", map["title"]?.toString() ?: "")
            put("category", map["category"]?.toString() ?: "personal")
            put("done", map["done"] as? Boolean ?: false)
            put("createdAt", map["createdAt"]?.toString() ?: "")
            val start = (map["startMinutes"] as? Number)?.toInt() ?: -1
            put("startMinutes", if (start >= 0) start else JSONObject.NULL)
            val end = (map["endMinutes"] as? Number)?.toInt() ?: -1
            put("endMinutes", if (end > 0) end else JSONObject.NULL)
            put("durationMinutes", (map["durationMinutes"] as? Number)?.toInt() ?: 30)
            put("note", map["note"]?.toString() ?: "")
            put("important", map["important"] as? Boolean ?: false)
            put("priority", (map["priority"] as? Number)?.toInt() ?: 10)
            put("energy", map["energy"]?.toString() ?: "medium")
            val rank = (map["priorityRank"] as? Number)?.toInt() ?: 0
            put("priorityRank", if (rank in 1..3) rank else JSONObject.NULL)
        }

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
                    width >= 220 -> R.layout.planner_widget_wide
                    height >= 170 -> R.layout.planner_widget_tall
                    else -> R.layout.planner_widget
                }
                val rowCount = when (layout) {
                    R.layout.planner_widget -> 1
                    R.layout.planner_widget_wide -> 3
                    else -> 4
                }
                val views = RemoteViews(context.packageName, layout)
                val today = dateKey()
                val data = loadDay(context, today)
                val rawTasks = data?.optJSONArray("tasks") ?: JSONArray()
                val tasks = (0 until rawTasks.length())
                    .mapNotNull { rawTasks.optJSONObject(it) }
                    .sortedWith(
                        compareBy(
                            { it.optInt("startMinutes", Int.MAX_VALUE) },
                            { it.optInt("priorityRank", 9) },
                        ),
                    )
                val done = tasks.count { it.optBoolean("done") }
                val total = tasks.size

                views.setTextViewText(
                    R.id.planner_widget_date,
                    "TODAY · " + SimpleDateFormat("EEE, MMM d", Locale.getDefault())
                        .format(Date())
                        .uppercase(Locale.getDefault()),
                )
                views.setTextViewText(
                    R.id.planner_widget_progress_text,
                    if (total == 0) "A FRESH PAGE" else "$done / $total DONE",
                )
                views.setProgressBar(
                    R.id.planner_widget_progress,
                    100,
                    if (total == 0) 0 else done * 100 / total,
                    false,
                )
                val intention = data?.optString("intention", "")?.trim().orEmpty()
                views.setTextViewText(
                    R.id.planner_widget_intention,
                    intention.ifBlank { "Make room for what matters." },
                )

                val rowIds = intArrayOf(
                    R.id.planner_task_row_1,
                    R.id.planner_task_row_2,
                    R.id.planner_task_row_3,
                    R.id.planner_task_row_4,
                )
                val checkIds = intArrayOf(
                    R.id.planner_task_check_1,
                    R.id.planner_task_check_2,
                    R.id.planner_task_check_3,
                    R.id.planner_task_check_4,
                )
                val textIds = intArrayOf(
                    R.id.planner_task_text_1,
                    R.id.planner_task_text_2,
                    R.id.planner_task_text_3,
                    R.id.planner_task_text_4,
                )
                val deleteIds = intArrayOf(
                    R.id.planner_task_delete_1,
                    R.id.planner_task_delete_2,
                    R.id.planner_task_delete_3,
                    R.id.planner_task_delete_4,
                )

                for (index in rowIds.indices) {
                    val visible = index < rowCount && index < tasks.size
                    views.setViewVisibility(rowIds[index], if (visible) android.view.View.VISIBLE else android.view.View.GONE)
                    if (!visible) continue
                    val task = tasks[index]
                    val doneTask = task.optBoolean("done")
                    val minute = task.optInt("startMinutes", -1)
                    val energy = when (task.optString("energy", "medium")) {
                        "low" -> "L"
                        "high" -> "H"
                        else -> "M"
                    }
                    val rank = task.optInt("priorityRank", 0)
                    val prefix = buildString {
                        if (minute >= 0) append(timeLabel(minute)).append("  ")
                        if (rank in 1..3) append("★$rank  ")
                        append(task.optString("title", "Plan"))
                        append("  · $energy")
                    }
                    views.setTextViewText(textIds[index], prefix)
                    views.setTextViewText(checkIds[index], if (doneTask) "●" else "○")
                    views.setTextColor(
                        checkIds[index],
                        if (doneTask) 0xFF8EE6D1.toInt() else 0xFFA3A0BA.toInt(),
                    )
                    views.setTextColor(
                        textIds[index],
                        when {
                            doneTask -> 0xFF8B8798.toInt()
                            rank in 1..3 -> 0xFFFFD978.toInt()
                            else -> 0xFFD0CCDC.toInt()
                        },
                    )
                    views.setOnClickPendingIntent(
                        rowIds[index],
                        activityIntent(
                            context,
                            appWidgetId * 100 + index + 20,
                            today,
                            task.optString("id"),
                            false,
                        ),
                    )
                    views.setOnClickPendingIntent(
                        checkIds[index],
                        toggleIntent(context, appWidgetId * 100 + index + 10, today, task.optString("id")),
                    )
                    views.setOnClickPendingIntent(
                        deleteIds[index],
                        activityIntent(
                            context,
                            appWidgetId * 100 + index + 30,
                            today,
                            task.optString("id"),
                            true,
                        ),
                    )
                }

                views.setViewVisibility(
                    R.id.planner_widget_empty,
                    if (tasks.isEmpty()) android.view.View.VISIBLE else android.view.View.GONE,
                )
                views.setOnClickPendingIntent(
                    R.id.planner_widget_action,
                    openAppIntent(context, appWidgetId),
                )
                views.setOnClickPendingIntent(
                    R.id.planner_widget,
                    openAppIntent(context, appWidgetId),
                )
                views.setOnClickPendingIntent(
                    R.id.planner_widget_add,
                    activityIntent(context, appWidgetId * 100 + 1, today, null, false),
                )
                views.setOnClickPendingIntent(
                    R.id.planner_widget_refresh,
                    refreshIntent(context, appWidgetId),
                )
                manager.updateAppWidget(appWidgetId, views)
            } catch (e: Exception) {
                // A date/JSON/pending-intent/remote call must never prevent the
                // widget from rendering.
                try {
                    val fallback = RemoteViews(context.packageName, R.layout.planner_widget)
                    fallback.setTextViewText(R.id.planner_widget_date, "TODAY")
                    fallback.setTextViewText(R.id.planner_widget_progress_text, "A FRESH PAGE")
                    fallback.setTextViewText(R.id.planner_widget_empty, "Tap + to add a plan")
                    manager.updateAppWidget(appWidgetId, fallback)
                } catch (_: Exception) {
                    // Swallow; the widget host will retry on next update.
                }
            }
        }

        private fun timeLabel(minutes: Int): String {
            val hour = minutes / 60
            val suffix = if (hour >= 12) "p" else "a"
            val hour12 = if (hour % 12 == 0) 12 else hour % 12
            return "$hour12:${(minutes % 60).toString().padStart(2, '0')}$suffix"
        }

        private fun openAppIntent(context: Context, appWidgetId: Int): PendingIntent {
            val openIntent = Intent(context, MainActivity::class.java).apply {
                putExtra(MainActivity.EXTRA_OPEN_DAY_PLANNER_FROM_WIDGET, true)
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP,
                )
            }
            return PendingIntent.getActivity(
                context,
                8900 + appWidgetId,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun refreshIntent(context: Context, appWidgetId: Int): PendingIntent {
            val intent = Intent(context, DayPlannerWidgetProvider::class.java).apply {
                action = ACTION_REFRESH
            }
            return PendingIntent.getBroadcast(
                context,
                9600 + appWidgetId,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun toggleIntent(
            context: Context,
            requestCode: Int,
            date: String,
            taskId: String,
        ): PendingIntent {
            val intent = Intent(context, DayPlannerWidgetProvider::class.java).apply {
                action = ACTION_TOGGLE
                putExtra(EXTRA_DATE, date)
                putExtra(EXTRA_TASK_ID, taskId)
            }
            return PendingIntent.getBroadcast(
                context,
                9100 + requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun activityIntent(
            context: Context,
            requestCode: Int,
            date: String,
            taskId: String?,
            deleteOnly: Boolean,
        ): PendingIntent {
            val intent = Intent(context, DayPlannerTaskActivity::class.java).apply {
                putExtra(EXTRA_DATE, date)
                putExtra(EXTRA_TASK_ID, taskId)
                putExtra(EXTRA_DELETE_ONLY, deleteOnly)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }
            return PendingIntent.getActivity(
                context,
                9300 + requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }
}
