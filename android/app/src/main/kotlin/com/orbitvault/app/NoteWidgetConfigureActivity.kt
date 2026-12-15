package com.orbitvault.app

import android.app.Activity
import android.app.AlertDialog
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import org.json.JSONArray

class NoteWidgetConfigureActivity : Activity() {
    private var widgetId = AppWidgetManager.INVALID_APPWIDGET_ID

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED)
        widgetId = intent?.getIntExtra(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        if (widgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }

        val catalog = runCatching {
            JSONArray(getSharedPreferences(NoteWidgetProvider.PREFS, MODE_PRIVATE)
                .getString(NoteWidgetProvider.CATALOG, "[]"))
        }.getOrElse { JSONArray() }
        val notes = (0 until catalog.length()).mapNotNull { catalog.optJSONObject(it) }
        if (notes.isEmpty()) {
            AlertDialog.Builder(this)
                .setTitle("Choose a note")
                .setMessage("Create and save a note in Orbit first, then add this widget.")
                .setPositiveButton("OK") { _, _ -> finish() }
                .setOnCancelListener { finish() }
                .show()
            return
        }

        AlertDialog.Builder(this)
            .setTitle("Choose a note to display")
            .setItems(notes.map { it.optString("title", "Untitled") }.toTypedArray()) { _, index ->
                NoteWidgetProvider.setSelectedNote(
                    this,
                    widgetId,
                    notes[index].optString("id"),
                )
                setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId))
                finish()
            }
            .setOnCancelListener { finish() }
            .show()
    }
}
