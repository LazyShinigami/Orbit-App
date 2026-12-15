package com.orbitvault.app.widgets

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.util.Log
import org.json.JSONObject

/**
 * Shared AppWidgetProvider behaviour for all 22 widgets. Each concrete subclass
 * only supplies its [kind]; update, resize, action dispatch and cleanup logic is
 * identical.
 */
abstract class OrbitWidgetProvider : AppWidgetProvider() {
    abstract val kind: OrbitWidgetKind

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        ids.forEach { id ->
            if (!OrbitWidgetRenderer.hasConfig(context, id)) {
                OrbitWidgetStore.saveConfig(context, id, defaultConfig())
            }
            OrbitWidgetRenderer.updateWidget(context, manager, id, kind)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        // The renderer reads the live options each time, so a resize keeps the
        // widget state and only changes which responsive layout is rendered.
        OrbitWidgetRenderer.updateWidget(context, manager, appWidgetId, kind)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        appWidgetIds.forEach { OrbitWidgetStore.removeConfig(context, it) }
    }

    override fun onEnabled(context: Context) {
        OrbitWidgetRenderer.updateAll(context)
    }

    override fun onDisabled(context: Context) {
        OrbitWidgetRenderer.updateAll(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        when (action) {
            OrbitWidgetIntents.ACTION_REFRESH -> {
                OrbitWidgetRenderer.updateAll(context)
            }
            Intent.ACTION_DATE_CHANGED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_BOOT_COMPLETED,
            OrbitWidgetIntents.ACTION_BOOT -> {
                OrbitWidgetRenderer.updateAll(context)
                if (OrbitWidgetStore.sessionActive(context)) {
                    OrbitLiveWidgetService.ensureRunning(context)
                }
            }
            OrbitWidgetIntents.ACTION_ROW -> {
                val service = OrbitWidgetService.entries.firstOrNull {
                    it.key == intent.getStringExtra(OrbitWidgetIntents.EXTRA_SERVICE)
                }
                val rowAction = intent.getStringExtra(OrbitWidgetIntents.EXTRA_ACTION) ?: ""
                val id = intent.getStringExtra(OrbitWidgetIntents.EXTRA_ID) ?: ""
                val date = intent.getStringExtra(OrbitWidgetIntents.EXTRA_DATE)
                    ?: OrbitWidgetStore.dateKey()
                if (service != null) {
                    runCatching {
                        OrbitWidgetStore.handleRowAction(context, service, rowAction, id, date)
                    }.onFailure { error ->
                        Log.w("OrbitWidgets", "Row action failed: ${error.message}")
                    }
                }
            }
            OrbitWidgetIntents.ACTION_LIVE_TOGGLE -> {
                if (OrbitWidgetStore.sessionActive(context)) {
                    OrbitLiveWidgetService.stop(context)
                } else {
                    OrbitLiveWidgetService.start(context)
                }
            }
            else -> super.onReceive(context, intent)
        }
    }

    private fun defaultConfig() = JSONObject()
        .put("kind", kind.key)
        .put("theme", "system")
}
