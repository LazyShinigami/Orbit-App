package com.orbitvault.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.widget.RemoteViews
import java.text.NumberFormat
import java.util.Locale

class PedometerWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = updateAll(context, true)

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) = updateAll(context)

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_TOGGLE) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            prefs.edit().putBoolean(KEY_EXPANDED, !prefs.getBoolean(KEY_EXPANDED, false)).apply()
            updateAll(context)
        }
    }

    companion object {
        private const val ACTION_TOGGLE = "com.orbitvault.app.PEDOMETER_WIDGET_TOGGLE"
        private const val PREFS = "pedometer_widget"
        private const val KEY_EXPANDED = "expanded"

        fun updateAll(context: Context, refreshScreenTime: Boolean = false) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, PedometerWidgetProvider::class.java))
            if (ids.isEmpty()) return
            if (refreshScreenTime) {
                try {
                    PedometerUsageStats.refresh(context)
                } catch (e: Exception) {
                    // Usage-stats read must never prevent the widget from rendering.
                    // Screen time falls back to "--"; steps/distance still load from storage.
                    PedometerDataStore.setScreenTime(context, null)
                }
            }
            val data = PedometerDataStore.snapshot(context)
            val expanded = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getBoolean(KEY_EXPANDED, false)
            val toggle = PendingIntent.getBroadcast(
                context, 2402, Intent(context, PedometerWidgetProvider::class.java).setAction(ACTION_TOGGLE),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val open = PendingIntent.getActivity(
                context, 2403,
                Intent(context, MainActivity::class.java).putExtra(MainActivity.EXTRA_OPEN_PEDOMETER_FROM_WIDGET, true)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val views = RemoteViews(context.packageName, R.layout.pedometer_widget)
            val percent = if (data.stepsAvailable && data.goal > 0) data.steps * 100 / data.goal else 0
            views.setTextViewText(R.id.widget_percent, if (data.stepsAvailable) "$percent%" else "--%")
            views.setTextViewText(R.id.widget_goal, "of ${NumberFormat.getIntegerInstance(Locale.US).format(data.goal)} steps done. More.")
            views.setViewVisibility(R.id.widget_metrics, if (expanded) android.view.View.VISIBLE else android.view.View.GONE)
            views.setTextViewText(R.id.widget_steps_value, if (data.stepsAvailable) NumberFormat.getIntegerInstance(Locale.getDefault()).format(data.steps) else "--")
            views.setTextViewText(R.id.widget_distance_value, if (data.distanceAvailable) distance(data.distanceMeters) else "--")
            views.setTextViewText(R.id.widget_screen_value, if (data.screenTimeAvailable) duration(data.screenTimeMillis) else "--")
            // Android home-screen widgets do not receive swipe gestures. Tapping the card
            // expands/collapses stats; the corner glyph opens the full pedometer screen.
            views.setOnClickPendingIntent(R.id.widget_open, toggle)
            views.setOnClickPendingIntent(R.id.widget_app_link, open)
            ids.forEach { manager.updateAppWidget(it, views) }
        }

        private fun distance(meters: Double) = if (meters >= 1000) String.format(Locale.getDefault(), "%.1f km", meters / 1000) else "${meters.toInt()} m"
        private fun duration(ms: Long): String {
            val minutes = ms / 60000
            return "${minutes / 60}h ${minutes % 60}m"
        }
    }
}
