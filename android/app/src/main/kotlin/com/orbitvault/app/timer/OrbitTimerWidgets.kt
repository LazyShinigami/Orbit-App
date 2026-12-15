package com.orbitvault.app.timer

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import android.widget.ArrayAdapter
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.RemoteViews
import android.widget.TextView
import com.orbitvault.app.R
import org.json.JSONArray
import org.json.JSONObject

/** Shared widget type constants and renderer for T1-T4. */
object OrbitTimerWidgets {
    const val TYPE_T1 = "t1"
    const val TYPE_T2 = "t2"
    const val TYPE_T3 = "t3"
    const val TYPE_T4 = "t4"

    fun typeForProvider(className: String?): String? = when {
        className == null -> null
        className.endsWith("T1WidgetProvider") -> TYPE_T1
        className.endsWith("T2WidgetProvider") -> TYPE_T2
        className.endsWith("T3WidgetProvider") -> TYPE_T3
        className.endsWith("T4WidgetProvider") -> TYPE_T4
        else -> null
    }

    fun updateAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val providers = listOf(
            T1WidgetProvider::class.java to TYPE_T1,
            T2WidgetProvider::class.java to TYPE_T2,
            T3WidgetProvider::class.java to TYPE_T3,
            T4WidgetProvider::class.java to TYPE_T4,
        )
        for ((clazz, type) in providers) {
            val ids = runCatching {
                manager.getAppWidgetIds(ComponentName(context, clazz))
            }.getOrElse { IntArray(0) }
            for (id in ids) {
                runCatching { render(context, manager, id, type) }
            }
        }
    }

    fun updateWidget(context: Context, widgetId: Int) {
        val manager = AppWidgetManager.getInstance(context)
        val info = runCatching { manager.getAppWidgetInfo(widgetId) }.getOrNull() ?: return
        val type = typeForProvider(info.provider?.className) ?: return
        runCatching { render(context, manager, widgetId, type) }
    }

    private fun render(
        context: Context,
        manager: AppWidgetManager,
        widgetId: Int,
        type: String,
    ) {
        val state = OrbitTimerStore.read(context)
        val config = OrbitTimerStore.widgetConfig(state, widgetId)
        val night = (context.resources.configuration.uiMode and
            android.content.res.Configuration.UI_MODE_NIGHT_MASK) ==
            android.content.res.Configuration.UI_MODE_NIGHT_YES
        val theme = config.optString("theme", "system")
        val dark = when (theme) {
            "light" -> false
            "dark" -> true
            else -> night
        }
        val accent = 0xFFC7B8FF.toInt()
        val views = when (type) {
            TYPE_T1 -> renderT1(context, state, widgetId, dark, accent)
            TYPE_T2 -> renderT2(context, state, widgetId, dark, accent, config)
            TYPE_T3 -> renderT3(context, state, widgetId, dark, accent, config)
            else -> renderT4(context, state, widgetId, dark, accent, config)
        }
        manager.updateAppWidget(widgetId, views)
    }

    // --- shared styling ------------------------------------------------------

    private fun primary(dark: Boolean) = if (dark) 0xFFF4F0FF.toInt() else 0xFF2A2438.toInt()
    private fun muted(dark: Boolean) = if (dark) 0xFFA3A0BA.toInt() else 0xFF6F687E.toInt()
    private fun background(dark: Boolean) =
        if (dark) R.drawable.orbit_timer_widget_bg_dark else R.drawable.orbit_timer_widget_bg_light
    private fun card(dark: Boolean) =
        if (dark) R.drawable.orbit_timer_card_dark else R.drawable.orbit_timer_card_light
    private fun chip(dark: Boolean) =
        if (dark) R.drawable.orbit_timer_chip_dark else R.drawable.orbit_timer_chip_light

    private fun styleRoot(views: RemoteViews, dark: Boolean, accent: Int, titleId: Int) {
        views.setInt(R.id.root, "setBackgroundResource", background(dark))
        views.setTextColor(titleId, primary(dark))
        views.setTextColor(R.id.header_icon, accent)
        views.setTextColor(R.id.header_status, muted(dark))
    }

    private fun action(
        context: Context,
        widgetId: Int,
        action: String,
        offset: Int,
        sessionId: String = "",
        presetId: String = "",
        queueId: String = "",
    ): android.app.PendingIntent {
        val intent = Intent(context, OrbitTimerActionReceiver::class.java).apply {
            this.action = action
            putExtra(OrbitTimerActionReceiver.EXTRA_WIDGET_ID, widgetId)
            if (sessionId.isNotBlank()) putExtra(OrbitTimerActionReceiver.EXTRA_SESSION, sessionId)
            if (presetId.isNotBlank()) putExtra(OrbitTimerActionReceiver.EXTRA_PRESET, presetId)
            if (queueId.isNotBlank()) putExtra(OrbitTimerActionReceiver.EXTRA_QUEUE, queueId)
        }
        return android.app.PendingIntent.getBroadcast(
            context,
            widgetId * 1000 + offset,
            intent,
            android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun openApp(context: Context, widgetId: Int, route: String): android.app.PendingIntent {
        val intent = Intent(context, Class.forName("com.orbitvault.app.MainActivity")).apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK)
            putExtra(OrbitTimerActionReceiver.EXTRA_ROUTE, route)
        }
        return android.app.PendingIntent.getActivity(
            context,
            widgetId * 1000 + 990,
            intent,
            android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun durationLabel(seconds: Int): String {
        return when {
            seconds >= 3600 -> "${seconds / 3600}h ${(seconds % 3600) / 60}m"
            seconds >= 60 -> "${seconds / 60} min"
            else -> "$seconds sec"
        }
    }

    private fun activeSessions(state: JSONObject): List<JSONObject> {
        val out = ArrayList<JSONObject>()
        val sessions = OrbitTimerStore.sessions(state)
        for (index in 0 until sessions.length()) {
            val session = sessions.optJSONObject(index) ?: continue
            val status = session.optString("state")
            if (status == OrbitTimerEngine.STATE_RUNNING || status == OrbitTimerEngine.STATE_PAUSED) {
                out.add(session)
            }
        }
        out.sortBy { it.optLong("startedAtWall", 0L) }
        return out
    }

    private fun sessionForWidget(state: JSONObject, widgetId: Int, queueId: String = ""): JSONObject? {
        val sessions = OrbitTimerStore.sessions(state)
        var fallback: JSONObject? = null
        for (index in 0 until sessions.length()) {
            val session = sessions.optJSONObject(index) ?: continue
            if (session.optInt("widgetId", 0) != widgetId) continue
            if (queueId.isNotBlank() && session.optString("queueId") != queueId) continue
            val status = session.optString("state")
            if (status == OrbitTimerEngine.STATE_RUNNING || status == OrbitTimerEngine.STATE_PAUSED) {
                return session
            }
            if (status == OrbitTimerEngine.STATE_COMPLETED) fallback = session
        }
        return fallback
    }

    // --- T1 dashboard --------------------------------------------------------

    private fun renderT1(
        context: Context,
        state: JSONObject,
        widgetId: Int,
        dark: Boolean,
        accent: Int,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.orbit_timer_widget_t1)
        styleRoot(views, dark, accent, R.id.header_title)
        val sessions = activeSessions(state)
        views.setTextViewText(R.id.header_title, "Orbit Timer")
        views.setTextViewText(
            R.id.header_status,
            if (sessions.isEmpty()) "READY" else "${sessions.size} ACTIVE",
        )
        views.setOnClickPendingIntent(
            R.id.header_action,
            openApp(context, widgetId, "timer"),
        )
        views.setTextColor(R.id.header_action, accent)

        val blocks = intArrayOf(R.id.block_1, R.id.block_2, R.id.block_3)
        val names = intArrayOf(R.id.name_1, R.id.name_2, R.id.name_3)
        val times = intArrayOf(R.id.time_1, R.id.time_2, R.id.time_3)
        val bars = intArrayOf(R.id.progress_1, R.id.progress_2, R.id.progress_3)
        val pauses = intArrayOf(R.id.pause_1, R.id.pause_2, R.id.pause_3)
        val minus = intArrayOf(R.id.minus_1, R.id.minus_2, R.id.minus_3)
        val plus = intArrayOf(R.id.plus_1, R.id.plus_2, R.id.plus_3)

        views.setViewVisibility(R.id.empty, if (sessions.isEmpty()) View.VISIBLE else View.GONE)
        views.setTextColor(R.id.empty, muted(dark))

        for (index in 0 until 3) {
            val session = sessions.getOrNull(index)
            if (session == null) {
                views.setViewVisibility(blocks[index], View.GONE)
                continue
            }
            views.setViewVisibility(blocks[index], View.VISIBLE)
            views.setInt(blocks[index], "setBackgroundResource", card(dark))
            views.setTextColor(names[index], primary(dark))
            views.setTextColor(times[index], session.optInt("accent", accent))
            views.setTextViewText(names[index], session.optString("name", "Timer"))
            bindTime(views, times[index], context, session)
            views.setProgressBar(
                bars[index],
                100,
                (OrbitTimerStore.progressFraction(context, session) * 100).toInt(),
                false,
            )
            val running = session.optString("state") == OrbitTimerEngine.STATE_RUNNING
            views.setTextViewText(pauses[index], if (running) "❚❚" else "▶")
            views.setTextColor(pauses[index], accent)
            views.setInt(pauses[index], "setBackgroundResource", chip(dark))
            views.setOnClickPendingIntent(
                pauses[index],
                action(
                    context,
                    widgetId,
                    if (running) OrbitTimerActionReceiver.ACTION_PAUSE
                    else OrbitTimerActionReceiver.ACTION_RESUME,
                    10 + index * 10,
                    session.optString("id"),
                ),
            )
            views.setTextViewText(minus[index], "−1")
            views.setTextColor(minus[index], muted(dark))
            views.setInt(minus[index], "setBackgroundResource", chip(dark))
            views.setOnClickPendingIntent(
                minus[index],
                action(
                    context,
                    widgetId,
                    OrbitTimerActionReceiver.ACTION_MINUS_1,
                    11 + index * 10,
                    session.optString("id"),
                ),
            )
            views.setTextViewText(plus[index], "+5")
            views.setTextColor(plus[index], accent)
            views.setInt(plus[index], "setBackgroundResource", chip(dark))
            views.setOnClickPendingIntent(
                plus[index],
                action(
                    context,
                    widgetId,
                    OrbitTimerActionReceiver.ACTION_PLUS_5,
                    12 + index * 10,
                    session.optString("id"),
                ),
            )
        }
        views.setOnClickPendingIntent(R.id.stop_1, action(
            context, widgetId, OrbitTimerActionReceiver.ACTION_STOP, 13,
            sessions.getOrNull(0)?.optString("id") ?: "",
        ))
        views.setOnClickPendingIntent(R.id.stop_2, action(
            context, widgetId, OrbitTimerActionReceiver.ACTION_STOP, 23,
            sessions.getOrNull(1)?.optString("id") ?: "",
        ))
        views.setOnClickPendingIntent(R.id.stop_3, action(
            context, widgetId, OrbitTimerActionReceiver.ACTION_STOP, 33,
            sessions.getOrNull(2)?.optString("id") ?: "",
        ))

        val options = runCatching {
            AppWidgetManager.getInstance(context).getAppWidgetOptions(widgetId)
        }.getOrNull()
        val heightDp = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 180) ?: 180
        if (heightDp < 210) views.setViewVisibility(R.id.block_2, View.GONE)
        if (heightDp < 300) views.setViewVisibility(R.id.block_3, View.GONE)
        return views
    }

    private fun bindTime(views: RemoteViews, id: Int, context: Context, session: JSONObject) {
        val running = session.optString("state") == OrbitTimerEngine.STATE_RUNNING
        if (running) {
            val remaining = OrbitTimerStore.remainingSeconds(context, session).coerceAtLeast(1)
            views.setChronometer(
                id,
                OrbitTimerStore.nowElapsed() + remaining * 1000L,
                null,
                true,
            )
            views.setChronometerCountDown(id, true)
        } else {
            views.setChronometer(
                id,
                session.optInt("remainingSeconds", 0).coerceAtLeast(0) * 1000L,
                null,
                false,
            )
            views.setChronometerCountDown(id, false)
        }
    }

    // --- T2 launcher ---------------------------------------------------------

    private fun renderT2(
        context: Context,
        state: JSONObject,
        widgetId: Int,
        dark: Boolean,
        accent: Int,
        config: JSONObject,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.orbit_timer_widget_t2)
        styleRoot(views, dark, accent, R.id.header_title)
        views.setTextViewText(R.id.header_title, "Quick Timer")
        views.setOnClickPendingIntent(R.id.header_action, openApp(context, widgetId, "timer"))
        views.setTextColor(R.id.header_action, accent)

        val mode = config.optString("categoryId", "favourites")
        val presets = OrbitTimerStore.presets(state)
        val pool = ArrayList<JSONObject>()
        for (index in 0 until presets.length()) {
            val preset = presets.optJSONObject(index) ?: continue
            when (mode) {
                "favourites" -> if (preset.optBoolean("favourite", false)) pool.add(preset)
                "all" -> pool.add(preset)
                else -> if (preset.optString("categoryId") == mode) pool.add(preset)
            }
        }
        if (pool.isEmpty()) {
            for (index in 0 until presets.length()) {
                presets.optJSONObject(index)?.let { pool.add(it) }
            }
        }
        pool.sortByDescending { it.optBoolean("favourite", false) }
        views.setTextViewText(
            R.id.header_status,
            when (mode) {
                "favourites" -> "FAVOURITES"
                "all" -> "ALL PRESETS"
                else -> categoryName(state, mode).uppercase()
            },
        )
        views.setTextColor(R.id.header_status, muted(dark))
        views.setViewVisibility(R.id.empty, if (pool.isEmpty()) View.VISIBLE else View.GONE)
        views.setTextColor(R.id.empty, muted(dark))

        val buttons = intArrayOf(R.id.preset_1, R.id.preset_2, R.id.preset_3, R.id.preset_4)
        val emojis = intArrayOf(R.id.preset_emoji_1, R.id.preset_emoji_2, R.id.preset_emoji_3, R.id.preset_emoji_4)
        val names = intArrayOf(R.id.preset_name_1, R.id.preset_name_2, R.id.preset_name_3, R.id.preset_name_4)
        val durations = intArrayOf(R.id.preset_time_1, R.id.preset_time_2, R.id.preset_time_3, R.id.preset_time_4)
        for (index in 0 until 4) {
            val preset = pool.getOrNull(index)
            if (preset == null) {
                views.setViewVisibility(buttons[index], View.GONE)
                continue
            }
            views.setViewVisibility(buttons[index], View.VISIBLE)
            views.setInt(buttons[index], "setBackgroundResource", card(dark))
            views.setTextViewText(emojis[index], preset.optString("emoji", "⏱"))
            views.setTextViewText(names[index], preset.optString("name", "Timer"))
            views.setTextColor(names[index], primary(dark))
            views.setTextViewText(durations[index], durationLabel(preset.optInt("seconds", 60)))
            views.setTextColor(durations[index], preset.optInt("accent", accent))
            views.setOnClickPendingIntent(
                buttons[index],
                action(
                    context,
                    widgetId,
                    OrbitTimerActionReceiver.ACTION_START_PRESET,
                    40 + index,
                    presetId = preset.optString("id"),
                ),
            )
        }
        val options = runCatching {
            AppWidgetManager.getInstance(context).getAppWidgetOptions(widgetId)
        }.getOrNull()
        val widthDp = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 200) ?: 200
        val heightDp = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 160) ?: 160
        if (widthDp < 280) {
            views.setViewVisibility(R.id.column_right, View.GONE)
        } else {
            views.setViewVisibility(R.id.column_right, View.VISIBLE)
        }
        if (heightDp < 150) views.setViewVisibility(R.id.preset_2, View.GONE)
        if (widthDp < 280) views.setViewVisibility(R.id.preset_4, View.GONE)
        return views
    }

    private fun categoryName(state: JSONObject, id: String): String =
        OrbitTimerStore.find(OrbitTimerStore.categories(state), id)?.optString("name")
            ?: "Timers"

    // --- T3 single timer -----------------------------------------------------

    private fun renderT3(
        context: Context,
        state: JSONObject,
        widgetId: Int,
        dark: Boolean,
        accent: Int,
        config: JSONObject,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.orbit_timer_widget_t3)
        styleRoot(views, dark, accent, R.id.header_title)
        val presetId = config.optString("presetId")
        val preset = OrbitTimerStore.find(OrbitTimerStore.presets(state), presetId)
        val session = sessionForWidget(state, widgetId)
        val accentColor = session?.optInt("accent", accent)
            ?: preset?.optInt("accent", accent)
            ?: accent
        views.setTextColor(R.id.time, accentColor)
        views.setTextColor(R.id.open, muted(dark))

        val title = session?.optString("name")?.takeIf { it.isNotBlank() }
            ?: preset?.optString("name")
            ?: "Choose a preset"
        views.setTextViewText(R.id.header_title, title)
        views.setTextColor(R.id.header_icon, accentColor)

        if (session == null) {
            views.setTextViewText(R.id.header_status, "READY")
            views.setTextViewText(R.id.header_icon, preset?.optString("emoji", "⏱") ?: "⏱")
            views.setChronometer(
                R.id.time,
                (preset?.optInt("seconds", 0) ?: 0).coerceAtLeast(0) * 1000L,
                null,
                false,
            )
            views.setChronometerCountDown(R.id.time, false)
            views.setProgressBar(R.id.progress, 100, 0, false)
            views.setTextViewText(R.id.toggle, "START")
            views.setTextColor(R.id.toggle, accentColor)
            views.setInt(R.id.toggle, "setBackgroundResource", chip(dark))
            views.setOnClickPendingIntent(
                R.id.toggle,
                action(
                    context,
                    widgetId,
                    OrbitTimerActionReceiver.ACTION_START_PRESET,
                    50,
                    presetId = presetId,
                ),
            )
            views.setViewVisibility(R.id.reset, View.GONE)
            views.setViewVisibility(R.id.stop, View.GONE)
        } else {
            views.setTextViewText(R.id.header_icon, session.optString("emoji", "⏱"))
            val status = session.optString("state")
            views.setTextViewText(
                R.id.header_status,
                when (status) {
                    OrbitTimerEngine.STATE_RUNNING ->
                        if (session.optBoolean("queueWaiting", false)) "STAGE DONE" else "RUNNING"
                    OrbitTimerEngine.STATE_PAUSED -> "PAUSED"
                    OrbitTimerEngine.STATE_COMPLETED -> "COMPLETE"
                    else -> "STOPPED"
                },
            )
            bindTime(views, R.id.time, context, session)
            views.setProgressBar(
                R.id.progress,
                100,
                (OrbitTimerStore.progressFraction(context, session) * 100).toInt(),
                false,
            )
            val running = session.optString("state") == OrbitTimerEngine.STATE_RUNNING
            views.setTextViewText(R.id.toggle, if (running) "PAUSE" else "RESUME")
            views.setTextColor(R.id.toggle, accentColor)
            views.setInt(R.id.toggle, "setBackgroundResource", chip(dark))
            views.setOnClickPendingIntent(
                R.id.toggle,
                action(
                    context,
                    widgetId,
                    if (running) OrbitTimerActionReceiver.ACTION_PAUSE
                    else OrbitTimerActionReceiver.ACTION_RESUME,
                    51,
                    session.optString("id"),
                ),
            )
            views.setViewVisibility(R.id.reset, View.VISIBLE)
            views.setViewVisibility(R.id.stop, View.VISIBLE)
            views.setTextColor(R.id.reset, muted(dark))
            views.setTextColor(R.id.stop, 0xFFFFB4A8.toInt())
            views.setInt(R.id.reset, "setBackgroundResource", chip(dark))
            views.setInt(R.id.stop, "setBackgroundResource", chip(dark))
            views.setOnClickPendingIntent(
                R.id.reset,
                action(
                    context,
                    widgetId,
                    OrbitTimerActionReceiver.ACTION_RESET,
                    52,
                    session.optString("id"),
                ),
            )
            views.setOnClickPendingIntent(
                R.id.stop,
                action(
                    context,
                    widgetId,
                    OrbitTimerActionReceiver.ACTION_STOP,
                    53,
                    session.optString("id"),
                ),
            )
        }

        val adjustments = intArrayOf(R.id.minus5, R.id.minus1, R.id.plus1, R.id.plus5)
        for (id in adjustments) {
            views.setTextColor(id, muted(dark))
            views.setInt(id, "setBackgroundResource", chip(dark))
        }
        views.setTextColor(R.id.plus1, accentColor)
        views.setTextColor(R.id.plus5, accentColor)
        views.setOnClickPendingIntent(
            R.id.minus5,
            action(context, widgetId, OrbitTimerActionReceiver.ACTION_MINUS_5, 54, session?.optString("id") ?: ""),
        )
        views.setOnClickPendingIntent(
            R.id.minus1,
            action(context, widgetId, OrbitTimerActionReceiver.ACTION_MINUS_1, 55, session?.optString("id") ?: ""),
        )
        views.setOnClickPendingIntent(
            R.id.plus1,
            action(context, widgetId, OrbitTimerActionReceiver.ACTION_PLUS_1, 56, session?.optString("id") ?: ""),
        )
        views.setOnClickPendingIntent(
            R.id.plus5,
            action(context, widgetId, OrbitTimerActionReceiver.ACTION_PLUS_5, 57, session?.optString("id") ?: ""),
        )
        views.setOnClickPendingIntent(R.id.open, openApp(context, widgetId, "timerSession"))
        return views
    }

    // --- T4 queue ------------------------------------------------------------

    private fun renderT4(
        context: Context,
        state: JSONObject,
        widgetId: Int,
        dark: Boolean,
        accent: Int,
        config: JSONObject,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.orbit_timer_widget_t4)
        styleRoot(views, dark, accent, R.id.header_title)
        val queueId = config.optString("queueId")
        val queue = OrbitTimerStore.find(OrbitTimerStore.queues(state), queueId)
        val session = sessionForWidget(state, widgetId, queueId)
        val accentColor = queue?.optInt("accent", accent) ?: accent
        views.setTextColor(R.id.stage_time, accentColor)
        views.setTextColor(R.id.next, muted(dark))

        if (session == null) {
            views.setTextViewText(R.id.header_title, queue?.optString("name") ?: "Timer Queue")
            views.setTextViewText(R.id.header_status, "READY")
            views.setTextViewText(R.id.header_icon, "⏱")
            val stages = queue?.optJSONArray("stages") ?: JSONArray()
            val first = stages.optJSONObject(0)
            views.setTextViewText(R.id.stage_name, first?.optString("name", "Add a stage") ?: "No queue selected")
            views.setTextColor(R.id.stage_name, primary(dark))
            views.setChronometer(
                R.id.stage_time,
                (first?.optInt("seconds", 0) ?: 0).coerceAtLeast(0) * 1000L,
                null,
                false,
            )
            views.setChronometerCountDown(R.id.stage_time, false)
            views.setProgressBar(R.id.stage_progress, 100, 0, false)
            views.setTextViewText(R.id.next, if (stages.length() > 1) "Then ${stages.optJSONObject(1)?.optString("name")}" else "Single stage")
            views.setTextViewText(R.id.toggle, "START")
            views.setTextColor(R.id.toggle, accentColor)
            views.setInt(R.id.toggle, "setBackgroundResource", chip(dark))
            views.setOnClickPendingIntent(
                R.id.toggle,
                action(
                    context,
                    widgetId,
                    OrbitTimerActionReceiver.ACTION_START_QUEUE,
                    60,
                    queueId = queueId,
                ),
            )
        } else {
            views.setTextViewText(R.id.header_title, session.optString("queueName", queue?.optString("name") ?: "Queue"))
            val status = session.optString("state")
            views.setTextViewText(
                R.id.header_status,
                when (status) {
                    OrbitTimerEngine.STATE_RUNNING -> "STAGE ${session.optInt("stageIndex", 0) + 1}/${session.optInt("stageCount", 1)}"
                    OrbitTimerEngine.STATE_PAUSED -> "PAUSED"
                    else -> "STAGE DONE"
                },
            )
            views.setTextViewText(R.id.header_icon, "⏱")
            views.setTextViewText(R.id.stage_name, session.optString("name", "Stage"))
            views.setTextColor(R.id.stage_name, primary(dark))
            bindTime(views, R.id.stage_time, context, session)
            views.setProgressBar(
                R.id.stage_progress,
                100,
                (OrbitTimerStore.progressFraction(context, session) * 100).toInt(),
                false,
            )
            val stages = queue?.optJSONArray("stages") ?: JSONArray()
            val nextStage = stages.optJSONObject(session.optInt("stageIndex", 0) + 1)
            views.setTextViewText(
                R.id.next,
                when {
                    nextStage != null -> "Next · ${nextStage.optString("name")}"
                    session.optBoolean("queueWaiting", false) -> "Tap next stage to continue"
                    else -> "Final stage"
                },
            )
            val running = status == OrbitTimerEngine.STATE_RUNNING
            views.setTextViewText(R.id.toggle, if (running) "PAUSE" else "RESUME")
            views.setTextColor(R.id.toggle, accentColor)
            views.setInt(R.id.toggle, "setBackgroundResource", chip(dark))
            views.setOnClickPendingIntent(
                R.id.toggle,
                action(
                    context,
                    widgetId,
                    if (running) OrbitTimerActionReceiver.ACTION_PAUSE
                    else OrbitTimerActionReceiver.ACTION_RESUME,
                    61,
                    session.optString("id"),
                ),
            )
        }
        views.setTextColor(R.id.skip, muted(dark))
        views.setTextColor(R.id.restart_stage, muted(dark))
        views.setInt(R.id.skip, "setBackgroundResource", chip(dark))
        views.setInt(R.id.restart_stage, "setBackgroundResource", chip(dark))
        views.setOnClickPendingIntent(
            R.id.skip,
            action(context, widgetId, OrbitTimerActionReceiver.ACTION_SKIP, 62, session?.optString("id") ?: ""),
        )
        views.setOnClickPendingIntent(
            R.id.restart_stage,
            action(context, widgetId, OrbitTimerActionReceiver.ACTION_RESTART_STAGE, 63, session?.optString("id") ?: ""),
        )
        views.setOnClickPendingIntent(
            R.id.minus1,
            action(context, widgetId, OrbitTimerActionReceiver.ACTION_MINUS_1, 65, session?.optString("id") ?: ""),
        )
        views.setOnClickPendingIntent(
            R.id.plus1,
            action(context, widgetId, OrbitTimerActionReceiver.ACTION_PLUS_1, 66, session?.optString("id") ?: ""),
        )
        views.setTextColor(R.id.minus1, muted(dark))
        views.setTextColor(R.id.plus1, accentColor)
        views.setInt(R.id.minus1, "setBackgroundResource", chip(dark))
        views.setInt(R.id.plus1, "setBackgroundResource", chip(dark))
        views.setOnClickPendingIntent(R.id.advance, action(
            context, widgetId, OrbitTimerActionReceiver.ACTION_ADVANCE, 64,
            session?.optString("id") ?: "",
        ))
        views.setTextColor(R.id.advance, accentColor)
        views.setInt(R.id.advance, "setBackgroundResource", chip(dark))
        views.setOnClickPendingIntent(R.id.open, openApp(context, widgetId, "timer"))
        val options = runCatching {
            AppWidgetManager.getInstance(context).getAppWidgetOptions(widgetId)
        }.getOrNull()
        val heightDp = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 170) ?: 170
        if (heightDp < 170) {
            views.setViewVisibility(R.id.next, View.GONE)
            views.setViewVisibility(R.id.stage_progress, View.GONE)
        }
        return views
    }
}

// --- providers ---------------------------------------------------------------

abstract class OrbitTimerWidgetProviderBase : AppWidgetProvider() {
    abstract val type: String

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (id in appWidgetIds) OrbitTimerWidgets.updateWidget(context, id)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        OrbitTimerWidgets.updateWidget(context, appWidgetId)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        for (id in appWidgetIds) OrbitTimerEngine.deleteWidgetConfig(context, id)
    }
}

class T1WidgetProvider : OrbitTimerWidgetProviderBase() {
    override val type = OrbitTimerWidgets.TYPE_T1
}

class T2WidgetProvider : OrbitTimerWidgetProviderBase() {
    override val type = OrbitTimerWidgets.TYPE_T2
}

class T3WidgetProvider : OrbitTimerWidgetProviderBase() {
    override val type = OrbitTimerWidgets.TYPE_T3
}

class T4WidgetProvider : OrbitTimerWidgetProviderBase() {
    override val type = OrbitTimerWidgets.TYPE_T4
}

// --- configuration -----------------------------------------------------------

/** Hosts preset/queue selection for T2, T3 and T4. */
class OrbitTimerWidgetConfigActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED)
        val widgetId = intent?.getIntExtra(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        if (widgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }
        val manager = AppWidgetManager.getInstance(this)
        val type = OrbitTimerWidgets.typeForProvider(
            runCatching { manager.getAppWidgetInfo(widgetId)?.provider?.className }.getOrNull(),
        ) ?: OrbitTimerWidgets.TYPE_T3
        val state = OrbitTimerStore.read(this)
        val labels = ArrayList<String>()
        val values = ArrayList<JSONObject>()

        when (type) {
            OrbitTimerWidgets.TYPE_T2 -> {
                labels.add("Favourites")
                values.add(JSONObject().put("categoryId", "favourites"))
                labels.add("All presets")
                values.add(JSONObject().put("categoryId", "all"))
                val categories = OrbitTimerStore.categories(state)
                for (index in 0 until categories.length()) {
                    val category = categories.optJSONObject(index) ?: continue
                    labels.add(category.optString("name", "Category"))
                    values.add(JSONObject().put("categoryId", category.optString("id")))
                }
            }
            OrbitTimerWidgets.TYPE_T4 -> {
                val queues = OrbitTimerStore.queues(state)
                for (index in 0 until queues.length()) {
                    val queue = queues.optJSONObject(index) ?: continue
                    val stages = queue.optJSONArray("stages")?.length() ?: 0
                    labels.add("${queue.optString("name")} · $stages stages")
                    values.add(JSONObject().put("queueId", queue.optString("id")))
                }
            }
            else -> {
                val presets = OrbitTimerStore.presets(state)
                for (index in 0 until presets.length()) {
                    val preset = presets.optJSONObject(index) ?: continue
                    labels.add(
                        "${preset.optString("emoji", "⏱")}  ${preset.optString("name")} · " +
                            OrbitTimerEngine.formatClock(preset.optInt("seconds", 60)),
                    )
                    values.add(JSONObject().put("presetId", preset.optString("id")))
                }
            }
        }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(if ((resources.configuration.uiMode and
                    android.content.res.Configuration.UI_MODE_NIGHT_MASK) ==
                android.content.res.Configuration.UI_MODE_NIGHT_YES
            ) Color.parseColor("#0D0E18") else Color.parseColor("#F7F2E8"))
            setPadding(36, 48, 36, 24)
        }
        val title = TextView(this).apply {
            text = when (type) {
                OrbitTimerWidgets.TYPE_T2 -> "Choose a preset shelf"
                OrbitTimerWidgets.TYPE_T4 -> "Choose a queue"
                else -> "Choose a timer"
            }
            textSize = 22f
            setTextColor(
                if ((resources.configuration.uiMode and
                        android.content.res.Configuration.UI_MODE_NIGHT_MASK) ==
                    android.content.res.Configuration.UI_MODE_NIGHT_YES
                ) Color.parseColor("#F4F0FF") else Color.parseColor("#2A2438"),
            )
            setPadding(0, 0, 0, 12)
        }
        val subtitle = TextView(this).apply {
            text = "This widget keeps its own choice. You can change it later."
            textSize = 13f
            setTextColor(Color.parseColor("#A3A0BA"))
            setPadding(0, 0, 0, 24)
        }
        val list = ListView(this)
        list.adapter = ArrayAdapter(
            this,
            android.R.layout.simple_list_item_1,
            labels,
        )
        list.setOnItemClickListener { _, _, position, _ ->
            val config = JSONObject()
                .put("type", type)
                .put("theme", "system")
                .put("configured", true)
            val value = values.getOrNull(position) ?: JSONObject()
            when (type) {
                OrbitTimerWidgets.TYPE_T2 -> config.put(
                    "categoryId",
                    value.optString("categoryId", "favourites"),
                )
                OrbitTimerWidgets.TYPE_T4 -> config.put("queueId", value.optString("queueId"))
                else -> config.put("presetId", value.optString("presetId"))
            }
            OrbitTimerEngine.setWidgetConfig(this, widgetId, config)
            OrbitTimerWidgets.updateWidget(this, widgetId)
            val result = Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
            setResult(RESULT_OK, result)
            finish()
        }
        root.addView(title, ViewGroup.LayoutParams(-1, -2))
        root.addView(subtitle, ViewGroup.LayoutParams(-1, -2))
        root.addView(list, LinearLayout.LayoutParams(-1, 0, 1f))
        setContentView(root)
    }
}
