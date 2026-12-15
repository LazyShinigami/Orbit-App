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

class NoteWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) = updateAll(context)

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) = updateAll(context)

    companion object {
        const val PREFS = "orbit_note_widget_data"
        const val CATALOG = "catalog"
        private const val WIDGET_PREFIX = "widget_note_"

        fun updateCatalog(context: Context, notes: List<Map<String, String>>) {
            val catalog = JSONArray()
            notes.forEach { note ->
                catalog.put(JSONObject().apply {
                    put("id", note["id"] ?: "")
                    put("title", note["title"] ?: "Untitled")
                    put("preview", note["preview"] ?: "")
                })
            }
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit()
                .putString(CATALOG, catalog.toString())
                .apply()
            updateAll(context)
        }

        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, NoteWidgetProvider::class.java))
            if (ids.isEmpty()) return
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val catalog = runCatching { JSONArray(prefs.getString(CATALOG, "[]")) }
                .getOrElse { JSONArray() }
            ids.forEach { id ->
                try {
                    val noteId = prefs.getString(WIDGET_PREFIX + id, null)
                    val note = (0 until catalog.length())
                        .map { catalog.optJSONObject(it) }
                        .firstOrNull { it?.optString("id") == noteId }
                    val views = RemoteViews(context.packageName, R.layout.note_widget)
                    views.setTextViewText(
                        R.id.note_widget_title,
                        note?.optString("title")?.takeIf { it.isNotBlank() } ?: "Choose a note",
                    )
                    views.setTextViewText(
                        R.id.note_widget_preview,
                        note?.optString("preview")?.takeIf { it.isNotBlank() }
                            ?: "Tap to write or select a note",
                    )
                    val openIntent = Intent(context, MainActivity::class.java).apply {
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
                        note?.optString("id")?.takeIf { it.isNotBlank() }?.let {
                            putExtra(MainActivity.EXTRA_OPEN_NOTE_ID_FROM_WIDGET, it)
                        }
                    }
                    val pending = PendingIntent.getActivity(
                        context,
                        7000 + id,
                        openIntent,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                    )
                    views.setOnClickPendingIntent(R.id.note_widget, pending)
                    views.setOnClickPendingIntent(R.id.note_widget_edit, pending)
                    manager.updateAppWidget(id, views)
                } catch (e: Exception) {
                    // A note widget render must never prevent other widgets from loading.
                }
            }
        }

        fun setSelectedNote(context: Context, widgetId: Int, noteId: String) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit()
                .putString(WIDGET_PREFIX + widgetId, noteId)
                .apply()
            updateAll(context)
        }
    }
}
