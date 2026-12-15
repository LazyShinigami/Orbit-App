package com.orbitvault.app.widgets

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import com.orbitvault.app.PedometerDataStore
import com.orbitvault.app.R
import org.json.JSONArray
import org.json.JSONObject
import java.text.NumberFormat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.max
import kotlin.math.min

/**
 * Renders every Orbit widget from the shared snapshot store.
 *
 * Each service has its own composition: notes use an editorial paper card,
 * planner widgets use a ring and a timed list, period widgets use a rose cycle
 * ring, habits combine a ring with a consistency strip, Geo widgets lead with
 * photography, and the pedometer uses large fitness rings and charts. All
 * layouts read the real launcher dimensions so compact, medium, wide and tall
 * instances show different amounts of content.
 */
object OrbitWidgetRenderer {
    private const val TAG = "OrbitWidgets"

    private data class RowSpec(
        val lead: String = "",
        val title: String,
        val meta: String = "",
        val action: String = "",
        val accent: Boolean = false,
        val leadAction: PendingIntent? = null,
        val actionIntent: PendingIntent? = null,
        val rowIntent: PendingIntent? = null,
        val monogram: Boolean = false,
    )

    private data class Frame(
        val context: Context,
        val manager: AppWidgetManager,
        val widgetId: Int,
        val kind: OrbitWidgetKind,
        val views: RemoteViews,
        val palette: OrbitWidgetPalette,
        val widthDp: Int,
        val heightDp: Int,
        val config: JSONObject,
        val snapshot: JSONObject,
        val today: String,
    ) {
        val dark: Boolean get() = palette === OrbitWidgetPalette.dark
        val compact: Boolean get() = widthDp < 150 || heightDp < 120
        val expanded: Boolean get() = widthDp >= 250 && heightDp >= 180
        val wide: Boolean get() = widthDp >= 250
        val rowCapacity: Int
            get() = when {
                heightDp >= 380 -> 4
                heightDp >= 320 -> 3
                heightDp >= 260 -> 2
                heightDp >= 120 -> 1
                else -> 0
            }
    }

    // --- Public update entry points ------------------------------------------

    fun updateAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        OrbitWidgetKind.entries.forEach { kind ->
            val ids = manager.getAppWidgetIds(
                ComponentName(context, OrbitWidgetIntents.providerClass(kind)),
            )
            ids.forEach { id -> updateWidget(context, manager, id, kind) }
        }
    }

    fun updateService(context: Context, service: OrbitWidgetService) {
        val manager = AppWidgetManager.getInstance(context)
        OrbitWidgetKind.entries.filter { it.service == service }.forEach { kind ->
            val ids = manager.getAppWidgetIds(
                ComponentName(context, OrbitWidgetIntents.providerClass(kind)),
            )
            ids.forEach { id -> updateWidget(context, manager, id, kind) }
        }
    }

    fun hasConfig(context: Context, widgetId: Int): Boolean =
        OrbitWidgetStore.config(context, widgetId).optString("kind").isNotBlank()

    fun updateWidget(
        context: Context,
        manager: AppWidgetManager,
        widgetId: Int,
        kind: OrbitWidgetKind,
    ) {
        try {
            val options = manager.getAppWidgetOptions(widgetId)
            val minWidth = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, kind.minWidth)
            val maxWidth = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, minWidth)
            val minHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, kind.minHeight)
            val maxHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, minHeight)
            val widthDp = max(minWidth, maxWidth / 2)
            val heightDp = max(minHeight, maxHeight / 2)
            val config = OrbitWidgetStore.config(context, widgetId)
            val palette = OrbitWidgetPalette.resolve(
                context,
                OrbitWidgetPalette.modeFromId(config.optString("theme", "system")),
            )
            val views = RemoteViews(context.packageName, kind.initialLayout)
            val frame = Frame(
                context = context,
                manager = manager,
                widgetId = widgetId,
                kind = kind,
                views = views,
                palette = palette,
                widthDp = widthDp,
                heightDp = heightDp,
                config = config,
                snapshot = OrbitWidgetStore.snapshot(context, kind.service),
                today = OrbitWidgetStore.dateKey(),
            )
            applyChrome(frame)
            when (kind) {
                OrbitWidgetKind.P4 -> renderVault(frame)
                OrbitWidgetKind.PD1, OrbitWidgetKind.PD4 -> renderPedometerLive(frame)
                OrbitWidgetKind.PD2 -> renderPedometerDaily(frame)
                OrbitWidgetKind.PD5 -> renderPedometerWeek(frame)
                OrbitWidgetKind.N1, OrbitWidgetKind.N3 -> renderNoteCard(frame)
                OrbitWidgetKind.N2 -> renderNotesList(frame)
                OrbitWidgetKind.D1 -> renderPlannerToday(frame)
                OrbitWidgetKind.D2 -> renderPlannerFocus(frame)
                OrbitWidgetKind.D5 -> renderPlannerWeek(frame)
                OrbitWidgetKind.PT1, OrbitWidgetKind.PT2 -> renderPeriodRing(frame)
                OrbitWidgetKind.PT3 -> renderPeriodLog(frame)
                OrbitWidgetKind.H1 -> renderHabitsToday(frame)
                OrbitWidgetKind.H2, OrbitWidgetKind.H5 -> renderHabitMetric(frame)
                OrbitWidgetKind.H4 -> renderHabitWeek(frame)
                OrbitWidgetKind.G2 -> renderGeoMemory(frame)
                OrbitWidgetKind.G3 -> renderGeoStats(frame)
                OrbitWidgetKind.PC1, OrbitWidgetKind.PC3 -> renderPhoto(frame)
            }
            manager.updateAppWidget(widgetId, views)
        } catch (error: Exception) {
            android.util.Log.w(TAG, "Render failed for ${kind.key}: ${error.message}", error)
            renderFallback(context, manager, widgetId, kind, error)
        }
    }

    private fun renderFallback(
        context: Context,
        manager: AppWidgetManager,
        widgetId: Int,
        kind: OrbitWidgetKind,
        error: Exception,
    ) {
        runCatching {
            val views = RemoteViews(context.packageName, R.layout.orbit_widget_fallback)
            views.setTextViewText(R.id.ow_service, kind.service.displayName.uppercase(Locale.getDefault()))
            views.setTextViewText(R.id.ow_title, "Orbit is ready")
            views.setTextViewText(R.id.ow_subtitle, "Tap to open ${kind.service.displayName}.")
            views.setOnClickPendingIntent(
                R.id.ow_root,
                OrbitWidgetIntents.openRoute(
                    context,
                    widgetId * 7 + 600,
                    defaultRoute(kind),
                ),
            )
            manager.updateAppWidget(widgetId, views)
        }.onFailure { fallbackError ->
            android.util.Log.w(TAG, "Fallback failed: ${fallbackError.message}")
        }
    }

    // --- Shared chrome -------------------------------------------------------

    private fun applyChrome(frame: Frame) {
        val views = frame.views
        views.setInt(R.id.ow_root, "setBackgroundResource", serviceBackground(frame))
        views.setInt(R.id.ow_accent, "setBackgroundColor", frame.kind.service.accent)
        views.setImageViewResource(R.id.ow_icon, serviceIcon(frame.kind.service))
        views.setTextViewText(
            R.id.ow_service,
            frame.kind.service.displayName.uppercase(Locale.getDefault()),
        )
        views.setTextColor(R.id.ow_service, frame.kind.service.accent)
        views.setTextColor(R.id.ow_status, frame.palette.mutedText)
        views.setOnClickPendingIntent(
            R.id.ow_root,
            OrbitWidgetIntents.openRoute(
                frame.context,
                frame.widgetId * 7 + 1,
                defaultRoute(frame.kind),
            ),
        )
    }

    private fun serviceBackground(frame: Frame): Int = when (frame.kind.service) {
        OrbitWidgetService.POLAROID -> R.drawable.orbit_widget_bg_cream
        OrbitWidgetService.PASSWORD -> if (frame.dark) R.drawable.orbit_widget_bg_vault_dark else R.drawable.orbit_widget_bg_vault_light
        OrbitWidgetService.NOTES -> if (frame.dark) R.drawable.orbit_widget_bg_notes_dark else R.drawable.orbit_widget_bg_notes_light
        OrbitWidgetService.PLANNER -> if (frame.dark) R.drawable.orbit_widget_bg_planner_dark else R.drawable.orbit_widget_bg_planner_light
        OrbitWidgetService.PERIOD -> if (frame.dark) R.drawable.orbit_widget_bg_period_dark else R.drawable.orbit_widget_bg_period_light
        OrbitWidgetService.HABITS -> if (frame.dark) R.drawable.orbit_widget_bg_habits_dark else R.drawable.orbit_widget_bg_habits_light
        OrbitWidgetService.GEO -> if (frame.dark) R.drawable.orbit_widget_bg_geo_dark else R.drawable.orbit_widget_bg_geo_light
        OrbitWidgetService.PEDOMETER -> if (frame.dark) R.drawable.orbit_widget_bg_pedometer_dark else R.drawable.orbit_widget_bg_pedometer_light
    }

    private fun serviceIcon(service: OrbitWidgetService): Int = when (service) {
        OrbitWidgetService.PASSWORD -> R.drawable.orbit_widget_ic_vault
        OrbitWidgetService.PEDOMETER -> R.drawable.orbit_widget_ic_pedometer
        OrbitWidgetService.NOTES -> R.drawable.orbit_widget_ic_notes
        OrbitWidgetService.PLANNER -> R.drawable.orbit_widget_ic_planner
        OrbitWidgetService.PERIOD -> R.drawable.orbit_widget_ic_period
        OrbitWidgetService.HABITS -> R.drawable.orbit_widget_ic_habits
        OrbitWidgetService.GEO -> R.drawable.orbit_widget_ic_geo
        OrbitWidgetService.POLAROID -> R.drawable.orbit_widget_ic_polaroid
    }

    private fun setTitle(frame: Frame, title: String, subtitle: String = "") {
        val views = frame.views
        views.setTextViewText(R.id.ow_title, title)
        views.setTextColor(R.id.ow_title, frame.palette.primaryText)
        if (frame.heightDp < 100) {
            views.setTextViewTextSize(R.id.ow_title, TypedValue.COMPLEX_UNIT_SP, 15f)
        }
        if (subtitle.isBlank() || frame.heightDp < 105) {
            views.setViewVisibility(R.id.ow_subtitle, View.GONE)
        } else {
            views.setViewVisibility(R.id.ow_subtitle, View.VISIBLE)
            views.setTextViewText(R.id.ow_subtitle, subtitle)
            views.setTextColor(R.id.ow_subtitle, frame.palette.secondaryText)
        }
    }

    private fun setStatus(frame: Frame, status: String) {
        frame.views.setTextViewText(R.id.ow_status, status.uppercase(Locale.getDefault()))
    }

    private fun setFooter(frame: Frame, text: String, route: String, argument: String? = null) {
        val views = frame.views
        if (text.isBlank() || frame.heightDp < 140) {
            views.setViewVisibility(R.id.ow_footer, View.GONE)
            return
        }
        views.setViewVisibility(R.id.ow_footer, View.VISIBLE)
        views.setTextViewText(R.id.ow_footer, text)
        views.setTextColor(R.id.ow_footer, frame.kind.service.accent)
        views.setOnClickPendingIntent(
            R.id.ow_footer,
            OrbitWidgetIntents.openRoute(
                frame.context,
                frame.widgetId * 7 + 2,
                route,
                argument,
            ),
        )
    }

    private fun setDetail(
        frame: Frame,
        index: Int,
        value: String,
        label: String,
    ) {
        val views = frame.views
        val valueIds = intArrayOf(R.id.ow_detail_1_value, R.id.ow_detail_2_value, R.id.ow_detail_3_value)
        val labelIds = intArrayOf(R.id.ow_detail_1_label, R.id.ow_detail_2_label, R.id.ow_detail_3_label)
        if (index !in valueIds.indices) return
        views.setTextViewText(valueIds[index], value)
        views.setTextColor(valueIds[index], frame.palette.primaryText)
        views.setTextViewText(labelIds[index], label)
        views.setTextColor(labelIds[index], frame.palette.mutedText)
    }

    private fun hideBelow(frame: Frame, viewId: Int, height: Int) {
        if (frame.heightDp < height) frame.views.setViewVisibility(viewId, View.GONE)
    }

    private fun ring(
        frame: Frame,
        progress: Float,
        title: String,
        caption: String,
        segments: Int = 48,
    ) {
        val accent = frame.kind.service.accent
        val track = if (frame.dark) 0x33FFFFFF else 0x22000000
        val fill = if (frame.dark) 0x1FFFFFFF else 0xD9FFFFFF.toInt()
        frame.views.setImageViewBitmap(
            R.id.ow_ring,
            OrbitWidgetArt.ring(
                frame.context,
                progress = progress,
                accent = accent,
                track = track,
                fill = fill,
                titleColor = frame.palette.primaryText,
                captionColor = frame.palette.mutedText,
                title = title,
                caption = caption,
                segments = segments,
            ),
        )
        frame.views.setViewVisibility(R.id.ow_ring, View.VISIBLE)
    }

    private fun bindRows(frame: Frame, rows: List<RowSpec>) {
        val views = frame.views
        val capacity = frame.rowCapacity
        val rowIds = intArrayOf(R.id.ow_row_1, R.id.ow_row_2, R.id.ow_row_3, R.id.ow_row_4)
        val leadIds = intArrayOf(R.id.ow_lead_1, R.id.ow_lead_2, R.id.ow_lead_3, R.id.ow_lead_4)
        val titleIds = intArrayOf(R.id.ow_row_title_1, R.id.ow_row_title_2, R.id.ow_row_title_3, R.id.ow_row_title_4)
        val metaIds = intArrayOf(R.id.ow_row_meta_1, R.id.ow_row_meta_2, R.id.ow_row_meta_3, R.id.ow_row_meta_4)
        val actionIds = intArrayOf(R.id.ow_action_1, R.id.ow_action_2, R.id.ow_action_3, R.id.ow_action_4)
        val rowBg = if (frame.dark) R.drawable.orbit_widget_row_dark else R.drawable.orbit_widget_row_light
        val chipBg = if (frame.dark) R.drawable.orbit_widget_chip_dark else R.drawable.orbit_widget_chip_light
        val monoBg = if (frame.dark) R.drawable.orbit_widget_monogram_dark else R.drawable.orbit_widget_monogram_light
        if (capacity == 0) {
            rowIds.forEach { views.setViewVisibility(it, View.GONE) }
            views.setViewVisibility(R.id.ow_empty, View.GONE)
            return
        }
        val visibleCount = min(capacity, rows.size)
        for (index in rowIds.indices) {
            if (index >= visibleCount) {
                views.setViewVisibility(rowIds[index], View.GONE)
                continue
            }
            val row = rows[index]
            views.setViewVisibility(rowIds[index], View.VISIBLE)
            views.setInt(rowIds[index], "setBackgroundResource", rowBg)
            if (row.lead.isBlank()) {
                views.setViewVisibility(leadIds[index], View.GONE)
            } else {
                views.setViewVisibility(leadIds[index], View.VISIBLE)
                views.setTextViewText(leadIds[index], row.lead)
                views.setTextColor(
                    leadIds[index],
                    if (row.accent) frame.kind.service.accent else frame.palette.mutedText,
                )
                if (row.monogram) {
                    views.setInt(leadIds[index], "setBackgroundResource", monoBg)
                    views.setTextViewTextSize(leadIds[index], TypedValue.COMPLEX_UNIT_SP, 12f)
                } else {
                    views.setTextViewTextSize(leadIds[index], TypedValue.COMPLEX_UNIT_SP, 9f)
                }
                row.leadAction?.let { views.setOnClickPendingIntent(leadIds[index], it) }
            }
            views.setTextViewText(titleIds[index], row.title)
            views.setTextColor(
                titleIds[index],
                if (row.accent) frame.palette.primaryText else frame.palette.secondaryText,
            )
            if (row.meta.isBlank()) {
                views.setViewVisibility(metaIds[index], View.GONE)
            } else {
                views.setViewVisibility(metaIds[index], View.VISIBLE)
                views.setTextViewText(metaIds[index], row.meta)
                views.setTextColor(metaIds[index], frame.palette.mutedText)
            }
            if (row.action.isBlank()) {
                views.setViewVisibility(actionIds[index], View.GONE)
            } else {
                views.setViewVisibility(actionIds[index], View.VISIBLE)
                views.setTextViewText(actionIds[index], row.action)
                views.setTextColor(actionIds[index], frame.kind.service.accent)
                views.setInt(actionIds[index], "setBackgroundResource", chipBg)
                row.actionIntent?.let { views.setOnClickPendingIntent(actionIds[index], it) }
            }
            views.setOnClickPendingIntent(
                rowIds[index],
                row.rowIntent ?: row.actionIntent ?: OrbitWidgetIntents.openRoute(
                    frame.context,
                    frame.widgetId * 100 + index + 10,
                    defaultRoute(frame.kind),
                ),
            )
        }
        val empty = rows.isEmpty()
        if (empty) {
            views.setViewVisibility(R.id.ow_empty, View.VISIBLE)
            views.setTextViewText(R.id.ow_empty, emptyMessage(frame.kind))
            views.setTextColor(R.id.ow_empty, frame.palette.mutedText)
        } else {
            views.setViewVisibility(R.id.ow_empty, View.GONE)
        }
    }

    // --- Password vault ------------------------------------------------------

    private fun renderVault(frame: Frame) {
        val entries = frame.snapshot.optJSONArray("entries") ?: JSONArray()
        setStatus(frame, if (entries.length() == 0) "LOCKED" else "${entries.length()} ACCOUNTS")
        setTitle(frame, "Vault quick copy", "Passwords stay hidden. Copy requires your device lock.")
        val rows = (0 until min(entries.length(), frame.rowCapacity)).map { index ->
            val entry = entries.optJSONObject(index) ?: JSONObject()
            val id = entry.optString("id")
            val title = entry.optString("title", "Account")
            RowSpec(
                lead = title.trim().take(1).uppercase(Locale.getDefault()).ifBlank { "•" },
                title = title,
                meta = entry.optString("username").ifBlank { "Tap to authenticate and copy" },
                action = "COPY",
                accent = true,
                monogram = true,
                leadAction = OrbitWidgetIntents.authThenCopy(
                    frame.context,
                    frame.widgetId * 100 + index + 20,
                    id,
                ),
                actionIntent = OrbitWidgetIntents.authThenCopy(
                    frame.context,
                    frame.widgetId * 100 + index + 30,
                    id,
                ),
                rowIntent = OrbitWidgetIntents.authThenCopy(
                    frame.context,
                    frame.widgetId * 100 + index + 40,
                    id,
                ),
            )
        }
        bindRows(frame, rows)
        hideBelow(frame, R.id.ow_subtitle, 160)
        setFooter(frame, "+ Add an account", OrbitWidgetIntents.ROUTE_VAULT_ADD)
    }

    // --- Notes ---------------------------------------------------------------

    private fun renderNoteCard(frame: Frame) {
        val notes = frame.snapshot.optJSONArray("notes") ?: JSONArray()
        val selectedId = frame.config.optString("selection")
        val note = (0 until notes.length())
            .mapNotNull { notes.optJSONObject(it) }
            .firstOrNull { it.optString("id") == selectedId }
            ?: (0 until notes.length()).mapNotNull { notes.optJSONObject(it) }.firstOrNull()
        val capture = frame.kind == OrbitWidgetKind.N3
        setStatus(frame, when {
            note == null -> "EMPTY"
            capture -> "CAPTURE"
            else -> "EDITORIAL"
        })
        val views = frame.views
        views.setTextViewText(
            R.id.ow_title,
            note?.optString("title")?.takeIf { it.isNotBlank() }
                ?: if (capture) "A page for a new thought" else "Your note is waiting",
        )
        views.setTextColor(R.id.ow_title, frame.palette.primaryText)
        views.setTextViewText(
            R.id.ow_note_body,
            note?.optString("preview")?.takeIf { it.isNotBlank() }
                ?: "Tap to write a thought, a list, or an idea worth keeping.",
        )
        views.setTextColor(R.id.ow_note_body, frame.palette.secondaryText)
        if (frame.heightDp < 130) {
            views.setTextViewTextSize(R.id.ow_note_body, TypedValue.COMPLEX_UNIT_SP, 11f)
        }
        val updated = note?.optLong("updatedAt", 0L) ?: 0L
        views.setTextViewText(
            R.id.ow_note_meta,
            if (updated > 0) "EDITED ${shortDate(updated)}" else "ORBIT NOTES",
        )
        views.setTextColor(R.id.ow_note_meta, frame.palette.mutedText)
        val openExisting = note != null && frame.kind == OrbitWidgetKind.N1
        val route = if (openExisting) OrbitWidgetIntents.ROUTE_NOTE else OrbitWidgetIntents.ROUTE_NEW_NOTE
        val argument = if (openExisting) note?.optString("id") else null
        views.setTextViewText(R.id.ow_note_action, if (openExisting) "OPEN NOTE" else "NEW NOTE")
        views.setTextColor(R.id.ow_note_action, frame.kind.service.accent)
        views.setInt(
            R.id.ow_note_action,
            "setBackgroundResource",
            if (frame.dark) R.drawable.orbit_widget_chip_dark else R.drawable.orbit_widget_chip_light,
        )
        views.setOnClickPendingIntent(
            R.id.ow_note_action,
            OrbitWidgetIntents.openRoute(frame.context, frame.widgetId * 7 + 6, route, argument),
        )
        hideBelow(frame, R.id.ow_note_meta, 150)
        hideBelow(frame, R.id.ow_note_action, 135)
        views.setOnClickPendingIntent(
            R.id.ow_root,
            OrbitWidgetIntents.openRoute(frame.context, frame.widgetId * 7 + 7, route, argument),
        )
    }

    private fun renderNotesList(frame: Frame) {
        val notes = frame.snapshot.optJSONArray("notes") ?: JSONArray()
        setStatus(frame, if (notes.length() == 0) "EMPTY" else "${notes.length()} NOTES")
        setTitle(frame, "Recent notes", "An editorial shelf of what you have been thinking.")
        val rows = (0 until min(notes.length(), frame.rowCapacity)).map { index ->
            val note = notes.optJSONObject(index) ?: JSONObject()
            val id = note.optString("id")
            RowSpec(
                lead = "¶",
                title = note.optString("title", "Untitled note"),
                meta = note.optString("preview").take(80),
                action = "OPEN",
                accent = true,
                actionIntent = OrbitWidgetIntents.openRoute(
                    frame.context,
                    frame.widgetId * 100 + index + 50,
                    OrbitWidgetIntents.ROUTE_NOTE,
                    id,
                ),
            )
        }
        bindRows(frame, rows)
        hideBelow(frame, R.id.ow_subtitle, 160)
        setFooter(frame, "+ New note", OrbitWidgetIntents.ROUTE_NEW_NOTE)
    }

    // --- Day planner ---------------------------------------------------------

    private fun renderPlannerToday(frame: Frame) {
        val day = plannerDay(frame)
        val tasks = sortedPlannerTasks(day)
        val done = (0 until tasks.length()).count { tasks.optJSONObject(it)?.optBoolean("done") == true }
        setStatus(frame, "TODAY")
        setTitle(
            frame,
            day.optString("intention").ifBlank { "Today's plan" },
            if (tasks.length() == 0) "A fresh page. Add the first block." else "$done of ${tasks.length()} complete",
        )
        ring(frame, percent(done, tasks.length()).toFloat() / 100f, "${percent(done, tasks.length())}%", "DONE")
        hideBelow(frame, R.id.ow_ring, 190)
        val rows = (0 until min(tasks.length(), frame.rowCapacity)).map { index ->
            val task = tasks.optJSONObject(index) ?: JSONObject()
            val taskId = task.optString("id")
            val isDone = task.optBoolean("done")
            val minute = task.optInt("startMinutes", -1)
            RowSpec(
                lead = if (minute >= 0) timeLabel(minute) else "—",
                title = task.optString("title", "Task"),
                meta = buildString {
                    val rank = task.optInt("priorityRank", 0)
                    if (rank in 1..3) append("${"★".repeat(rank)}  ")
                    append(task.optString("category", "personal"))
                },
                action = if (isDone) "UNDO" else "DONE",
                accent = !isDone,
                leadAction = OrbitWidgetIntents.row(
                    frame.context,
                    frame.kind,
                    frame.widgetId * 100 + index + 60,
                    "toggle",
                    OrbitWidgetService.PLANNER,
                    taskId,
                    frame.today,
                ),
                actionIntent = OrbitWidgetIntents.row(
                    frame.context,
                    frame.kind,
                    frame.widgetId * 100 + index + 61,
                    "toggle",
                    OrbitWidgetService.PLANNER,
                    taskId,
                    frame.today,
                ),
                rowIntent = OrbitWidgetIntents.openRoute(
                    frame.context,
                    frame.widgetId * 100 + index + 70,
                    OrbitWidgetIntents.ROUTE_PLANNER,
                ),
            )
        }
        bindRows(frame, rows)
        hideBelow(frame, R.id.ow_subtitle, 160)
        setFooter(frame, "+ Open the planner", OrbitWidgetIntents.ROUTE_PLANNER)
        hideBelow(frame, R.id.ow_footer, 160)
    }

    private fun renderPlannerFocus(frame: Frame) {
        val day = plannerDay(frame)
        val tasks = sortedPlannerTasks(day)
        val done = (0 until tasks.length()).count { tasks.optJSONObject(it)?.optBoolean("done") == true }
        val open = (0 until tasks.length()).count { tasks.optJSONObject(it)?.optBoolean("done") != true }
        val top = (0 until tasks.length())
            .mapNotNull { tasks.optJSONObject(it) }
            .firstOrNull { !it.optBoolean("done") }
        setStatus(frame, "FOCUS")
        ring(frame, percent(done, tasks.length()).toFloat() / 100f, "${percent(done, tasks.length())}%", "TODAY")
        hideBelow(frame, R.id.ow_ring, 220)
        val views = frame.views
        views.setTextViewText(R.id.ow_metric_label, "TODAY'S INTENTION")
        views.setTextColor(R.id.ow_metric_label, frame.palette.mutedText)
        setTitle(
            frame,
            day.optString("intention").ifBlank { "Make room for what matters." },
            top?.optString("title")?.takeIf { it.isNotBlank() }
                ?: "Every block is clear. Enjoy the space.",
        )
        setDetail(frame, 0, "$done/${tasks.length()}", "TASKS DONE")
        setDetail(frame, 1, "$open", "STILL OPEN")
        setDetail(frame, 2, top?.optString("title")?.take(20) ?: "—", "NEXT UP")
        views.setViewVisibility(R.id.ow_detail_3_value, View.VISIBLE)
        val action = frame.views
        action.setViewVisibility(R.id.ow_action, View.VISIBLE)
        action.setTextViewText(R.id.ow_action, "OPEN PLANNER")
        action.setTextColor(R.id.ow_action, frame.kind.service.accent)
        action.setInt(
            R.id.ow_action,
            "setBackgroundResource",
            if (frame.dark) R.drawable.orbit_widget_chip_dark else R.drawable.orbit_widget_chip_light,
        )
        action.setOnClickPendingIntent(
            R.id.ow_action,
            OrbitWidgetIntents.openRoute(frame.context, frame.widgetId * 7 + 3, OrbitWidgetIntents.ROUTE_PLANNER),
        )
        hideBelow(frame, R.id.ow_details, 270)
        hideBelow(frame, R.id.ow_metric_label, 150)
    }

    private fun renderPlannerWeek(frame: Frame) {
        val entries = weekEntries(frame)
        val total = entries.sumOf { it.first.coerceAtLeast(0) }
        setStatus(frame, "7 DAYS")
        setTitle(frame, "Week ahead", "$total tasks across the next seven days.")
        val views = frame.views
        views.setTextViewText(R.id.ow_metric_label, "PLANNED WORK · NEXT 7 DAYS")
        views.setTextColor(R.id.ow_metric_label, frame.palette.mutedText)
        views.setImageViewBitmap(
            R.id.ow_chart,
            OrbitWidgetArt.bars(
                frame.context,
                values = entries.map { it.first },
                labels = entries.map { it.second },
                accent = frame.kind.service.accent,
                track = if (frame.dark) 0x26FFFFFF else 0x1F000000,
                textColor = frame.palette.primaryText,
                mutedColor = frame.palette.mutedText,
                mode = OrbitWidgetArt.ChartMode.DOTS,
            ),
        )
        setFooter(frame, "Open the planner", OrbitWidgetIntents.ROUTE_PLANNER)
        hideBelow(frame, R.id.ow_title, 150)
        hideBelow(frame, R.id.ow_subtitle, 150)
        hideBelow(frame, R.id.ow_metric_label, 160)
    }

    // --- Period tracker ------------------------------------------------------

    private fun renderPeriodRing(frame: Frame) {
        val phase = frame.snapshot.optString("phase", "No data")
        val cycleDay = frame.snapshot.optInt("cycleDay", 0)
        val daysUntil = frame.snapshot.optInt("daysUntil", -1)
        val nextDate = frame.snapshot.optString("nextPeriodDate", "")
        val average = frame.snapshot.optInt("averageCycle", 28).coerceAtLeast(1)
        setStatus(frame, "PRIVATE")
        val views = frame.views
        if (frame.kind == OrbitWidgetKind.PT2) {
            ring(
                frame,
                if (daysUntil >= 0) (average - daysUntil).coerceAtLeast(0).toFloat() / average else 0f,
                if (daysUntil >= 0) "${daysUntil}d" else "—",
                "UNTIL",
            )
            views.setTextViewText(R.id.ow_metric_label, "NEXT PERIOD")
            setTitle(
                frame,
                if (nextDate.isNotBlank()) "Expected $nextDate" else "Add a cycle to predict",
                "Private by design. Only you can see this.",
            )
            setDetail(frame, 0, "${frame.snapshot.optInt("averageCycle", 28)} d", "AVG CYCLE")
            setDetail(frame, 1, "${frame.snapshot.optInt("periodLength", 5)} d", "PERIOD LENGTH")
            setDetail(frame, 2, if (cycleDay > 0) "Day $cycleDay" else "—", "CYCLE DAY")
        } else {
            ring(
                frame,
                cycleDay.toFloat() / average,
                if (cycleDay > 0) "$cycleDay" else "—",
                "CYCLE DAY",
                segments = 28,
            )
            views.setTextViewText(R.id.ow_metric_label, "CYCLE STATUS")
            setTitle(
                frame,
                phase.ifBlank { "Cycle status" },
                if (daysUntil >= 0) "Next period in $daysUntil days." else "Log a cycle to see predictions.",
            )
            setDetail(frame, 0, nextDate.ifBlank { "—" }, "NEXT PERIOD")
            setDetail(frame, 1, "${frame.snapshot.optInt("averageCycle", 28)} d", "AVG CYCLE")
            setDetail(frame, 2, "${frame.snapshot.optInt("periodLength", 5)} d", "PERIOD")
        }
        views.setTextColor(R.id.ow_metric_label, frame.palette.mutedText)
        views.setViewVisibility(R.id.ow_action, View.VISIBLE)
        views.setTextViewText(R.id.ow_action, "OPEN TRACKER")
        views.setTextColor(R.id.ow_action, frame.kind.service.accent)
        views.setInt(
            R.id.ow_action,
            "setBackgroundResource",
            if (frame.dark) R.drawable.orbit_widget_chip_dark else R.drawable.orbit_widget_chip_light,
        )
        views.setOnClickPendingIntent(
            R.id.ow_action,
            OrbitWidgetIntents.openRoute(frame.context, frame.widgetId * 7 + 8, OrbitWidgetIntents.ROUTE_PERIOD),
        )
        hideBelow(frame, R.id.ow_ring, 220)
        hideBelow(frame, R.id.ow_details, 270)
        hideBelow(frame, R.id.ow_metric_label, 150)
    }

    private fun renderPeriodLog(frame: Frame) {
        val logged = frame.snapshot.optBoolean("loggedToday", false) ||
            frame.snapshot.optString("lastActionDate") == frame.today
        ring(frame, if (logged) 1f else 0f, if (logged) "✓" else "LOG", "TODAY", segments = 28)
        hideBelow(frame, R.id.ow_ring, 190)
        setStatus(frame, if (logged) "LOGGED TODAY" else "QUICK LOG")
        setTitle(frame, "Private check-in", "Your entries stay private and sync when Orbit opens.")
        val date = frame.today
        val rows = listOf(
            RowSpec(
                lead = "●",
                title = "Period started today",
                meta = "Logs the first day of a new cycle",
                action = "LOG",
                accent = true,
                monogram = true,
                actionIntent = OrbitWidgetIntents.row(
                    frame.context, frame.kind, frame.widgetId * 100 + 81,
                    "startPeriod", OrbitWidgetService.PERIOD, "", date,
                ),
            ),
            RowSpec(
                lead = "◐",
                title = "Flow · medium",
                meta = "One tap logs today's flow",
                action = "LOG",
                monogram = true,
                actionIntent = OrbitWidgetIntents.row(
                    frame.context, frame.kind, frame.widgetId * 100 + 82,
                    "flow", OrbitWidgetService.PERIOD, "medium", date,
                ),
            ),
            RowSpec(
                lead = "☺",
                title = "Feeling good",
                meta = "Logs mood: happy",
                action = "LOG",
                monogram = true,
                actionIntent = OrbitWidgetIntents.row(
                    frame.context, frame.kind, frame.widgetId * 100 + 83,
                    "mood", OrbitWidgetService.PERIOD, "happy", date,
                ),
            ),
        )
        bindRows(frame, rows)
        hideBelow(frame, R.id.ow_subtitle, 160)
        setFooter(frame, "Open the full tracker", OrbitWidgetIntents.ROUTE_PERIOD)
        hideBelow(frame, R.id.ow_footer, 160)
    }

    // --- Habits --------------------------------------------------------------

    private fun renderHabitsToday(frame: Frame) {
        val habits = frame.snapshot.optJSONArray("habits") ?: JSONArray()
        val done = frame.snapshot.optInt("done", 0)
        val total = frame.snapshot.optInt("total", habits.length())
        setStatus(frame, if (total == 0) "FRESH DAY" else "${percent(done, total)}%")
        setTitle(
            frame,
            "Today's habits",
            if (total == 0) "Add a habit to begin." else "$done of $total complete · keep the thread.",
        )
        ring(frame, if (total == 0) 0f else done.toFloat() / total, "${percent(done, total)}%", "DONE")
        hideBelow(frame, R.id.ow_ring, 190)
        val rows = (0 until min(habits.length(), frame.rowCapacity)).map { index ->
            val habit = habits.optJSONObject(index) ?: JSONObject()
            val id = habit.optString("id")
            val state = habit.optString("state", "none")
            val streak = habit.optInt("streak", 0)
            RowSpec(
                lead = when (state) {
                    "done" -> "✓"
                    "partial" -> "◐"
                    "skipped" -> "–"
                    else -> "○"
                },
                title = habit.optString("name", "Habit"),
                meta = if (streak > 0) "$streak day streak" else "Tap to check in",
                action = if (state == "skipped") "UNDO" else "SKIP",
                accent = state != "done" && state != "skipped",
                monogram = true,
                leadAction = OrbitWidgetIntents.row(
                    frame.context, frame.kind, frame.widgetId * 100 + index + 100,
                    "toggle", OrbitWidgetService.HABITS, id, frame.today,
                ),
                actionIntent = OrbitWidgetIntents.row(
                    frame.context, frame.kind, frame.widgetId * 100 + index + 110,
                    "skip", OrbitWidgetService.HABITS, id, frame.today,
                ),
                rowIntent = OrbitWidgetIntents.openRoute(
                    frame.context, frame.widgetId * 100 + index + 120,
                    OrbitWidgetIntents.ROUTE_PULSE,
                ),
            )
        }
        bindRows(frame, rows)
        hideBelow(frame, R.id.ow_subtitle, 160)
        setFooter(frame, "Open Orbit Pulse", OrbitWidgetIntents.ROUTE_PULSE)
        hideBelow(frame, R.id.ow_footer, 160)
    }

    private fun renderHabitMetric(frame: Frame) {
        val done = frame.snapshot.optInt("done", 0)
        val total = frame.snapshot.optInt("total", 0)
        val partial = frame.snapshot.optInt("partial", 0)
        val streak = frame.snapshot.optInt("streak", 0)
        val habits = frame.snapshot.optJSONArray("habits") ?: JSONArray()
        val first = habits.optJSONObject(0)
        val focus = frame.kind == OrbitWidgetKind.H5
        val focusStreak = first?.optInt("streak", 0) ?: 0
        setStatus(frame, if (!focus && total > 0 && done >= total) "COMPLETE" else "HABITS")
        if (focus) {
            ring(frame, (focusStreak.toFloat() / 7f).coerceIn(0f, 1f), "${focusStreak}d", "STREAK")
            setTitle(
                frame,
                first?.optString("name")?.takeIf { it.isNotBlank() } ?: "Choose a focus habit",
                frame.snapshot.optString("goal").ifBlank { "Give it a little momentum." },
            )
            setDetail(frame, 0, "$focusStreak d", "FOCUS STREAK")
            setDetail(frame, 1, "$done", "DONE TODAY")
            setDetail(frame, 2, "$total", "HABITS")
        } else {
            ring(frame, if (total == 0) 0f else done.toFloat() / total, "${percent(done, total)}%", "TODAY")
            setTitle(
                frame,
                if (total == 0) "A fresh day" else "$done of $total complete",
                if (streak > 0) "Best active streak · $streak days" else "Start a streak today.",
            )
            setDetail(frame, 0, "$partial", "PARTIAL")
            setDetail(frame, 1, "$streak d", "STREAK")
            setDetail(frame, 2, "$total", "HABITS")
        }
        frame.views.setTextViewText(R.id.ow_metric_label, "CONSISTENCY · LAST 7 DAYS")
        frame.views.setTextColor(R.id.ow_metric_label, frame.palette.mutedText)
        val entries = weekEntries(frame).map { it.first }
        val labels = weekEntries(frame).map { it.second }
        frame.views.setImageViewBitmap(
            R.id.ow_chart,
            OrbitWidgetArt.heatmap(
                frame.context,
                values = entries,
                labels = labels,
                accent = frame.kind.service.accent,
                track = if (frame.dark) 0x22FFFFFF else 0x1A000000,
                textColor = frame.palette.primaryText,
                mutedColor = frame.palette.mutedText,
            ),
        )
        frame.views.setViewVisibility(R.id.ow_chart, View.VISIBLE)
        frame.views.setViewVisibility(R.id.ow_action, View.VISIBLE)
        frame.views.setTextViewText(R.id.ow_action, "OPEN ORBIT PULSE")
        frame.views.setTextColor(R.id.ow_action, frame.kind.service.accent)
        frame.views.setInt(
            R.id.ow_action,
            "setBackgroundResource",
            if (frame.dark) R.drawable.orbit_widget_chip_dark else R.drawable.orbit_widget_chip_light,
        )
        frame.views.setOnClickPendingIntent(
            R.id.ow_action,
            OrbitWidgetIntents.openRoute(frame.context, frame.widgetId * 7 + 3, OrbitWidgetIntents.ROUTE_PULSE),
        )
        hideBelow(frame, R.id.ow_ring, 220)
        hideBelow(frame, R.id.ow_details, 270)
        hideBelow(frame, R.id.ow_metric_label, 150)
        hideBelow(frame, R.id.ow_chart, 310)
    }

    private fun renderHabitWeek(frame: Frame) {
        val entries = weekEntries(frame)
        val total = entries.sumOf { it.first.coerceAtLeast(0) }
        setStatus(frame, "7 DAYS")
        setTitle(frame, "Habit momentum", "$total check-ins this week.")
        frame.views.setTextViewText(R.id.ow_metric_label, "CONSISTENCY HEATMAP · LAST 7 DAYS")
        frame.views.setTextColor(R.id.ow_metric_label, frame.palette.mutedText)
        frame.views.setImageViewBitmap(
            R.id.ow_chart,
            OrbitWidgetArt.heatmap(
                frame.context,
                values = entries.map { it.first },
                labels = entries.map { it.second },
                accent = frame.kind.service.accent,
                track = if (frame.dark) 0x22FFFFFF else 0x1A000000,
                textColor = frame.palette.primaryText,
                mutedColor = frame.palette.mutedText,
            ),
        )
        setFooter(frame, "Open Orbit Pulse", OrbitWidgetIntents.ROUTE_PULSE)
        hideBelow(frame, R.id.ow_title, 150)
        hideBelow(frame, R.id.ow_subtitle, 150)
        hideBelow(frame, R.id.ow_metric_label, 160)
    }

    // --- Geo-scrapbook -------------------------------------------------------

    private fun renderGeoMemory(frame: Frame) {
        val memories = frame.snapshot.optJSONArray("memories") ?: JSONArray()
        val selectedId = frame.config.optString("selection")
        val memory = (0 until memories.length())
            .mapNotNull { memories.optJSONObject(it) }
            .firstOrNull { it.optString("id") == selectedId }
            ?: (0 until memories.length()).mapNotNull { memories.optJSONObject(it) }.firstOrNull()
        setStatus(frame, if (memory == null) "EMPTY" else "MEMORY")
        setTitle(
            frame,
            memory?.optString("title")?.takeIf { it.isNotBlank() } ?: "Recent memories",
            listOf(
                memory?.optString("place").orEmpty(),
                memory?.optString("date").orEmpty(),
            ).filter { it.isNotBlank() }.joinToString(" · ").ifBlank { "Tap to open your scrapbook." },
        )
        val bitmap = memory?.optString("imagePath")?.let { loadBitmap(it) }
        if (bitmap != null) {
            frame.views.setImageViewBitmap(R.id.ow_hero, bitmap)
        } else {
            frame.views.setImageViewResource(R.id.ow_hero, R.drawable.orbit_widget_photo_placeholder)
        }
        val argument = memory?.optString("id")
        frame.views.setOnClickPendingIntent(
            R.id.ow_root,
            OrbitWidgetIntents.openRoute(frame.context, frame.widgetId * 7 + 10, OrbitWidgetIntents.ROUTE_GEO, argument),
        )
        setFooter(frame, "Open Geo-Scrapbook", OrbitWidgetIntents.ROUTE_GEO)
        hideBelow(frame, R.id.ow_subtitle, 150)
        hideBelow(frame, R.id.ow_footer, 160)
    }

    private fun renderGeoStats(frame: Frame) {
        val stats = frame.snapshot.optJSONObject("stats") ?: JSONObject()
        val memories = frame.snapshot.optJSONArray("memories") ?: JSONArray()
        val photos = (0 until min(4, memories.length())).mapNotNull { index ->
            memories.optJSONObject(index)?.optString("imagePath")?.takeIf { it.isNotBlank() }?.let { loadBitmap(it) }
        }
        setStatus(frame, "SCRAPBOOK")
        frame.views.setTextViewText(R.id.ow_metric, formatNumber(stats.optInt("memories", 0)))
        frame.views.setTextColor(R.id.ow_metric, frame.kind.service.accent)
        frame.views.setTextViewText(R.id.ow_metric_label, "MEMORIES")
        frame.views.setTextColor(R.id.ow_metric_label, frame.palette.mutedText)
        setTitle(
            frame,
            "${formatNumber(stats.optInt("places", 0))} places · ${formatNumber(stats.optInt("countries", 0))} countries",
            "${formatNumber(stats.optInt("collections", 0))} collections kept.",
        )
        frame.views.setImageViewBitmap(
            R.id.ow_hero,
            OrbitWidgetArt.collage(
                frame.context,
                bitmaps = photos,
                accent = frame.kind.service.accent,
                track = if (frame.dark) 0x22FFFFFF else 0x1A000000,
            ),
        )
        setDetail(frame, 0, formatNumber(stats.optInt("places", 0)), "PLACES")
        setDetail(frame, 1, formatNumber(stats.optInt("countries", 0)), "COUNTRIES")
        setDetail(frame, 2, formatNumber(stats.optInt("collections", 0)), "COLLECTIONS")
        val views = frame.views
        views.setViewVisibility(R.id.ow_action, View.VISIBLE)
        views.setTextViewText(R.id.ow_action, "OPEN GEO-SCRAPBOOK")
        views.setTextColor(R.id.ow_action, frame.kind.service.accent)
        views.setInt(
            R.id.ow_action,
            "setBackgroundResource",
            if (frame.dark) R.drawable.orbit_widget_chip_dark else R.drawable.orbit_widget_chip_light,
        )
        views.setOnClickPendingIntent(
            R.id.ow_action,
            OrbitWidgetIntents.openRoute(frame.context, frame.widgetId * 7 + 3, OrbitWidgetIntents.ROUTE_GEO),
        )
        hideBelow(frame, R.id.ow_details, 190)
        hideBelow(frame, R.id.ow_action, 170)
    }

    // --- Pedometer -----------------------------------------------------------

    private fun renderPedometerDaily(frame: Frame) {
        val data = PedometerDataStore.snapshot(frame.context)
        val percentValue = if (data.goal > 0) data.steps * 100 / data.goal else 0
        setStatus(frame, if (data.tracking) "LIVE" else "TODAY")
        ring(
            frame,
            if (data.goal > 0) (data.steps.toFloat() / data.goal).coerceIn(0f, 1f) else 0f,
            compactNumber(data.steps),
            "STEPS",
        )
        setTitle(
            frame,
            if (data.stepsAvailable) "$percentValue% of ${formatNumber(data.goal)}" else "Pedometer not set up",
            if (data.tracking) "A walk is tracking now." else "Your daily movement at a glance.",
        )
        frame.views.setTextViewText(R.id.ow_metric_label, "STEPS TODAY")
        frame.views.setTextColor(R.id.ow_metric_label, frame.palette.mutedText)
        setDetail(
            frame,
            0,
            if (data.distanceAvailable) distance(data.distanceMeters) else "--",
            "DISTANCE",
        )
        setDetail(
            frame,
            1,
            if (data.screenTimeAvailable) duration(data.screenTimeMillis) else "--",
            "SCREEN TIME",
        )
        setDetail(frame, 2, "$percentValue%", "GOAL")
        val history = OrbitWidgetStore.historySnapshot(frame.context).optJSONArray("history") ?: JSONArray()
        val entries = (0 until min(7, history.length())).map { index ->
            val day = history.optJSONObject(index) ?: JSONObject()
            day.optInt("steps", 0) to weekdayLabel(day.optString("date"))
        }
        if (entries.isNotEmpty() && frame.heightDp >= 310) {
            frame.views.setImageViewBitmap(
                R.id.ow_chart,
                OrbitWidgetArt.bars(
                    frame.context,
                    entries.map { it.first },
                    entries.map { it.second },
                    frame.kind.service.accent,
                    if (frame.dark) 0x26FFFFFF else 0x1F000000,
                    frame.palette.primaryText,
                    frame.palette.mutedText,
                ),
            )
            frame.views.setViewVisibility(R.id.ow_chart, View.VISIBLE)
        } else {
            frame.views.setViewVisibility(R.id.ow_chart, View.GONE)
        }
        val views = frame.views
        views.setViewVisibility(R.id.ow_action, View.VISIBLE)
        views.setTextViewText(R.id.ow_action, "OPEN PEDOMETER")
        views.setTextColor(R.id.ow_action, frame.kind.service.accent)
        views.setInt(
            R.id.ow_action,
            "setBackgroundResource",
            if (frame.dark) R.drawable.orbit_widget_chip_dark else R.drawable.orbit_widget_chip_light,
        )
        views.setOnClickPendingIntent(
            R.id.ow_action,
            OrbitWidgetIntents.openRoute(frame.context, frame.widgetId * 7 + 3, OrbitWidgetIntents.ROUTE_PEDOMETER),
        )
        hideBelow(frame, R.id.ow_ring, 220)
        hideBelow(frame, R.id.ow_details, 270)
        hideBelow(frame, R.id.ow_metric_label, 150)
    }

    private fun renderPedometerLive(frame: Frame) {
        val data = PedometerDataStore.snapshot(frame.context)
        val active = OrbitWidgetStore.sessionActive(frame.context) || data.tracking
        val live = frame.kind == OrbitWidgetKind.PD4
        val elapsed = OrbitWidgetStore.elapsedMillis(frame.context)
        val sessionSteps = (data.steps - OrbitWidgetStore.sessionBaselineSteps(frame.context)).coerceAtLeast(0)
        val sessionDistance = (data.distanceMeters - OrbitWidgetStore.sessionBaselineDistance(frame.context)).coerceAtLeast(0.0)
        setStatus(frame, if (active) "● LIVE" else "READY")
        if (live) {
            ring(
                frame,
                if (active) (elapsed.toFloat() / 3_600_000f).coerceIn(0f, 1f) else 0f,
                timer(elapsed),
                if (active) "SESSION" else "WALK",
            )
        } else {
            ring(
                frame,
                if (data.goal > 0) (data.steps.toFloat() / data.goal).coerceIn(0f, 1f) else 0f,
                compactNumber(if (active) sessionSteps else data.steps),
                "STEPS",
            )
        }
        frame.views.setTextViewText(R.id.ow_metric_label, if (live) "WALKING SESSION" else "LIVE STEPS")
        frame.views.setTextColor(R.id.ow_metric_label, frame.palette.mutedText)
        setTitle(
            frame,
            if (live) "Walking session" else "Live steps",
            when {
                active -> if (live) "Your walk is being tracked." else "Tracking now · keep moving."
                live -> "Start a walk from this widget."
                else -> "Today's step count."
            },
        )
        setDetail(frame, 0, formatNumber(if (active) sessionSteps else data.steps), "STEPS")
        setDetail(frame, 1, distance(if (active) sessionDistance else data.distanceMeters), "DISTANCE")
        setDetail(frame, 2, "${percent(data.steps, data.goal)}%", "GOAL")
        val views = frame.views
        views.setViewVisibility(R.id.ow_action, View.VISIBLE)
        views.setTextViewText(R.id.ow_action, if (active) "STOP WALK" else "START WALK")
        views.setTextColor(R.id.ow_action, frame.kind.service.accent)
        views.setInt(
            R.id.ow_action,
            "setBackgroundResource",
            if (frame.dark) R.drawable.orbit_widget_chip_dark else R.drawable.orbit_widget_chip_light,
        )
        views.setOnClickPendingIntent(
            R.id.ow_action,
            OrbitWidgetIntents.liveToggle(frame.context, frame.kind, frame.widgetId * 7 + 4),
        )
        if (frame.heightDp >= 220) {
            views.setViewVisibility(R.id.ow_action_2, View.VISIBLE)
            views.setTextViewText(R.id.ow_action_2, "OPEN PEDOMETER")
            views.setTextColor(R.id.ow_action_2, frame.palette.secondaryText)
            views.setOnClickPendingIntent(
                R.id.ow_action_2,
                OrbitWidgetIntents.openRoute(frame.context, frame.widgetId * 7 + 5, OrbitWidgetIntents.ROUTE_PEDOMETER),
            )
        } else {
            views.setViewVisibility(R.id.ow_action_2, View.GONE)
        }
        hideBelow(frame, R.id.ow_ring, 220)
        hideBelow(frame, R.id.ow_details, 270)
        hideBelow(frame, R.id.ow_metric_label, 150)
    }

    private fun renderPedometerWeek(frame: Frame) {
        val entries = weekEntries(frame)
        val total = entries.sumOf { it.first.coerceAtLeast(0) }
        setStatus(frame, "7 DAYS")
        setTitle(frame, "This week", "${formatNumber(total)} steps · ${percentageOfGoal(frame, total)}")
        frame.views.setTextViewText(R.id.ow_metric_label, "STEPS · LAST 7 DAYS")
        frame.views.setTextColor(R.id.ow_metric_label, frame.palette.mutedText)
        frame.views.setImageViewBitmap(
            R.id.ow_chart,
            OrbitWidgetArt.bars(
                frame.context,
                entries.map { it.first },
                entries.map { it.second },
                frame.kind.service.accent,
                if (frame.dark) 0x26FFFFFF else 0x1F000000,
                frame.palette.primaryText,
                frame.palette.mutedText,
            ),
        )
        setFooter(frame, "Open pedometer", OrbitWidgetIntents.ROUTE_PEDOMETER)
        hideBelow(frame, R.id.ow_title, 150)
        hideBelow(frame, R.id.ow_subtitle, 150)
        hideBelow(frame, R.id.ow_metric_label, 160)
    }

    // --- Polaroid ------------------------------------------------------------

    private fun renderPhoto(frame: Frame) {
        val list = when (frame.kind) {
            OrbitWidgetKind.PC3 -> frame.snapshot.optJSONArray("favourites") ?: JSONArray()
            else -> frame.snapshot.optJSONArray("recent") ?: JSONArray()
        }
        val selectedId = frame.config.optString("selection")
        val item = (0 until list.length())
            .mapNotNull { list.optJSONObject(it) }
            .firstOrNull { it.optString("id") == selectedId }
            ?: (0 until list.length()).mapNotNull { list.optJSONObject(it) }.firstOrNull()
        val bitmap = item?.optString("imagePath")?.let { loadBitmap(it) }
        if (bitmap != null) {
            frame.views.setImageViewBitmap(R.id.ow_photo, bitmap)
        } else {
            frame.views.setImageViewResource(R.id.ow_photo, R.drawable.orbit_widget_photo_placeholder)
        }
        frame.views.setViewVisibility(R.id.ow_accent, View.GONE)
        frame.views.setViewVisibility(R.id.ow_icon, View.GONE)
        frame.views.setViewVisibility(R.id.ow_service, View.GONE)
        frame.views.setViewVisibility(R.id.ow_status, View.GONE)
        frame.views.setOnClickPendingIntent(
            R.id.ow_root,
            OrbitWidgetIntents.openRoute(frame.context, frame.widgetId * 7 + 10, OrbitWidgetIntents.ROUTE_POLAROID),
        )
    }

    // --- Helpers -------------------------------------------------------------

    private fun plannerDay(frame: Frame): JSONObject =
        frame.snapshot.optJSONObject("days")?.optJSONObject(frame.today) ?: JSONObject()

    private fun sortedPlannerTasks(day: JSONObject): JSONArray {
        val raw = day.optJSONArray("tasks") ?: JSONArray()
        val tasks = (0 until raw.length()).mapNotNull { raw.optJSONObject(it) }.sortedWith(
            compareBy(
                { it.optInt("startMinutes", Int.MAX_VALUE) },
                { it.optInt("priorityRank", 9) },
            ),
        )
        return JSONArray().apply { tasks.forEach { put(it) } }
    }

    private fun weekEntries(frame: Frame): List<Pair<Int, String>> {
        if (frame.kind == OrbitWidgetKind.PD5) {
            val history = OrbitWidgetStore.historySnapshot(frame.context).optJSONArray("history") ?: JSONArray()
            return (0 until min(7, history.length())).map { index ->
                val day = history.optJSONObject(index) ?: JSONObject()
                day.optInt("steps", 0) to weekdayLabel(day.optString("date"))
            }
        }
        val raw = frame.snapshot.optJSONArray("week") ?: JSONArray()
        return (0 until min(7, raw.length())).map { index ->
            val day = raw.optJSONObject(index) ?: JSONObject()
            val value = when (frame.kind) {
                OrbitWidgetKind.D5 -> day.optInt("done", 0) + day.optInt("open", day.optInt("total", 0))
                else -> day.optInt("done", 0)
            }
            value to weekdayLabel(day.optString("date"))
        }
    }

    private fun percentageOfGoal(frame: Frame, steps: Int): String {
        val goal = PedometerDataStore.snapshot(frame.context).goal.coerceAtLeast(1)
        val percent = steps * 100 / (goal * 7)
        return "$percent% of weekly goal"
    }

    private fun defaultRoute(kind: OrbitWidgetKind): String = when (kind.service) {
        OrbitWidgetService.PASSWORD -> OrbitWidgetIntents.ROUTE_VAULT
        OrbitWidgetService.PEDOMETER -> OrbitWidgetIntents.ROUTE_PEDOMETER
        OrbitWidgetService.NOTES -> OrbitWidgetIntents.ROUTE_NOTES
        OrbitWidgetService.PLANNER -> OrbitWidgetIntents.ROUTE_PLANNER
        OrbitWidgetService.PERIOD -> OrbitWidgetIntents.ROUTE_PERIOD
        OrbitWidgetService.HABITS -> OrbitWidgetIntents.ROUTE_PULSE
        OrbitWidgetService.GEO -> OrbitWidgetIntents.ROUTE_GEO
        OrbitWidgetService.POLAROID -> OrbitWidgetIntents.ROUTE_POLAROID
    }

    private fun emptyMessage(kind: OrbitWidgetKind): String = when (kind.service) {
        OrbitWidgetService.PASSWORD -> "No accounts yet · tap to add one"
        OrbitWidgetService.PEDOMETER -> "Open Pedometer to set up tracking"
        OrbitWidgetService.NOTES -> "No notes yet · tap to write one"
        OrbitWidgetService.PLANNER -> "A fresh page · tap to plan"
        OrbitWidgetService.PERIOD -> "No cycle data yet"
        OrbitWidgetService.HABITS -> "No habits yet · tap to begin"
        OrbitWidgetService.GEO -> "No memories yet · tap to explore"
        OrbitWidgetService.POLAROID -> "No Polaroids yet · tap to capture"
    }

    private fun loadBitmap(path: String): Bitmap? = runCatching {
        if (path.isBlank()) return null
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, options)
        if (options.outWidth <= 0 || options.outHeight <= 0) return null
        var sample = 1
        while (options.outWidth / sample > 720 || options.outHeight / sample > 720) {
            sample *= 2
        }
        BitmapFactory.decodeFile(
            path,
            BitmapFactory.Options().apply {
                inSampleSize = sample
                inPreferredConfig = Bitmap.Config.RGB_565
            },
        )
    }.getOrNull()

    private fun formatNumber(value: Int): String =
        NumberFormat.getIntegerInstance(Locale.getDefault()).format(value)

    private fun compactNumber(value: Int): String = when {
        value >= 10000 -> String.format(Locale.getDefault(), "%.0fk", value / 1000f)
        value >= 1000 -> String.format(Locale.getDefault(), "%.1fk", value / 1000f)
        else -> "$value"
    }

    private fun distance(meters: Double): String = when {
        meters >= 1000 -> String.format(Locale.getDefault(), "%.1f km", meters / 1000)
        meters > 0 -> "${meters.toInt()} m"
        else -> "0 m"
    }

    private fun duration(ms: Long): String {
        val minutes = (ms / 60000).coerceAtLeast(0)
        return "${minutes / 60}h ${minutes % 60}m"
    }

    private fun timer(ms: Long): String {
        val totalSeconds = (ms / 1000).coerceAtLeast(0)
        val hours = totalSeconds / 3600
        val minutes = (totalSeconds % 3600) / 60
        val seconds = totalSeconds % 60
        return if (hours > 0) {
            String.format(Locale.getDefault(), "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            String.format(Locale.getDefault(), "%02d:%02d", minutes, seconds)
        }
    }

    private fun timeLabel(minutes: Int): String {
        val hour = minutes / 60
        val suffix = if (hour >= 12) "p" else "a"
        val hour12 = if (hour % 12 == 0) 12 else hour % 12
        return "$hour12:${(minutes % 60).toString().padStart(2, '0')}$suffix"
    }

    private fun shortDate(ms: Long): String = runCatching {
        SimpleDateFormat("d MMM", Locale.getDefault()).format(Date(ms)).uppercase(Locale.getDefault())
    }.getOrElse { "TODAY" }

    private fun percent(done: Int, total: Int): Int =
        if (total <= 0) 0 else (done * 100 / total).coerceIn(0, 100)

    private fun weekdayLabel(date: String): String = runCatching {
        val parsed = SimpleDateFormat("yyyy-MM-dd", Locale.US).parse(date) ?: return "·"
        SimpleDateFormat("EE", Locale.getDefault()).format(parsed).take(2)
    }.getOrElse { "·" }
}
