package com.orbitvault.app.widgets

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.view.Gravity
import android.view.ViewGroup
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject

/**
 * Generic per-instance configuration. It reads the widget's provider to know
 * its kind, then lets the user pick a theme and (where meaningful) which note,
 * memory or Polaroid this instance should show.
 */
class OrbitWidgetConfigActivity : Activity() {
    private var widgetId = AppWidgetManager.INVALID_APPWIDGET_ID
    private var kind: OrbitWidgetKind? = null
    private lateinit var config: JSONObject

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED)
        widgetId = intent?.extras?.getInt(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        if (widgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }
        val manager = AppWidgetManager.getInstance(this)
        val info = manager.getAppWidgetInfo(widgetId)
        kind = OrbitWidgetKind.forProvider(this, info?.provider)
        if (kind == null) {
            finish()
            return
        }
        config = OrbitWidgetStore.config(this, widgetId)
        if (config.optString("kind").isBlank()) {
            config.put("kind", kind!!.key)
            config.put("theme", "system")
        }
        render()
    }

    private fun render() {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(22), dp(22), dp(22), dp(22))
            setBackgroundColor(0xFF171A21.toInt())
        }
        root.addView(label("Set up ${kind!!.label}", 20f, Color.WHITE, true))
        root.addView(
            label(
                "This widget follows Orbit's dark or light theme. You can override it here.",
                12f,
                0xFFB9B5C4.toInt(),
                false,
            ),
        )

        val themes = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, dp(14), 0, dp(10))
        }
        themes.addView(themeButton("System", "system"))
        themes.addView(themeButton("Dark", "dark"))
        themes.addView(themeButton("Light", "light"))
        root.addView(themes)

        val items = selectableItems()
        if (items.isNotEmpty()) {
            root.addView(label("Show", 12f, 0xFFB9B5C4.toInt(), true))
            val list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
            items.take(14).forEach { item ->
                list.addView(itemButton(item.first, item.second))
            }
            root.addView(ScrollView(this).apply { addView(list) })
        }

        root.addView(
            Button(this).apply {
                text = "Done"
                setOnClickListener { confirm() }
            },
        )
        setContentView(ScrollView(this).apply { addView(root) })
    }

    private fun selectableItems(): List<Pair<String, String>> {
        val snapshot = OrbitWidgetStore.snapshot(this, kind!!.service)
        val array: JSONArray = when (kind) {
            OrbitWidgetKind.N1, OrbitWidgetKind.N3 -> snapshot.optJSONArray("notes") ?: JSONArray()
            OrbitWidgetKind.PC1 -> snapshot.optJSONArray("recent") ?: JSONArray()
            OrbitWidgetKind.PC3 -> snapshot.optJSONArray("favourites") ?: JSONArray()
            OrbitWidgetKind.G2 -> snapshot.optJSONArray("memories") ?: JSONArray()
            OrbitWidgetKind.P4 -> snapshot.optJSONArray("entries") ?: JSONArray()
            else -> return emptyList()
        }
        return (0 until array.length()).mapNotNull { index ->
            val item = array.optJSONObject(index) ?: return@mapNotNull null
            val id = item.optString("id")
            if (id.isBlank()) return@mapNotNull null
            val title = item.optString("title").ifBlank {
                item.optString("caption").ifBlank { item.optString("name", "Item") }
            }
            id to title
        }
    }

    private fun themeButton(textValue: String, value: String) = Button(this).apply {
        text = textValue
        setOnClickListener {
            config.put("theme", value)
            OrbitWidgetStore.saveConfig(this@OrbitWidgetConfigActivity, widgetId, config)
        }
    }

    private fun itemButton(title: String, id: String) = Button(this).apply {
        text = title
        gravity = Gravity.START or Gravity.CENTER_VERTICAL
        setOnClickListener {
            config.put("selection", id)
            OrbitWidgetStore.saveConfig(this@OrbitWidgetConfigActivity, widgetId, config)
        }
    }

    private fun label(textValue: String, size: Float, color: Int, bold: Boolean) =
        TextView(this).apply {
            text = textValue
            textSize = size
            setTextColor(color)
            if (bold) setTypeface(typeface, android.graphics.Typeface.BOLD)
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { bottomMargin = dp(4) }
        }

    private fun confirm() {
        config.put("kind", kind!!.key)
        OrbitWidgetStore.saveConfig(this, widgetId, config)
        val result = Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
        setResult(RESULT_OK, result)
        finish()
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()
}
