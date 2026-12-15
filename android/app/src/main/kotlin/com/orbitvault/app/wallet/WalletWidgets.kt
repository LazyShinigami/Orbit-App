package com.orbitvault.app.wallet

import android.app.Activity
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.os.Bundle
import android.util.TypedValue
import android.view.View
import android.view.ViewGroup
import android.widget.ArrayAdapter
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.RemoteViews
import android.widget.TextView
import com.orbitvault.app.R
import com.orbitvault.app.widgets.OrbitWidgetIntents
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import kotlin.math.abs

/**
 * Native W1-W5 wallet widgets. They only render the disposable snapshot that
 * Flutter writes (`flutter.wallet_widget_v1`) and open focused wallet routes;
 * all accounting stays in the Dart service.
 */
object WalletWidgets {
    const val TYPE_W1 = "w1"
    const val TYPE_W2 = "w2"
    const val TYPE_W3 = "w3"
    const val TYPE_W4 = "w4"
    const val TYPE_W5 = "w5"

    private const val FLUTTER_PREFS = "FlutterSharedPreferences"
    private const val SNAPSHOT_KEY = "flutter.wallet_widget_v1"

    fun typeForProvider(className: String?): String? = when {
        className == null -> null
        className.endsWith("W1WidgetProvider") -> TYPE_W1
        className.endsWith("W2WidgetProvider") -> TYPE_W2
        className.endsWith("W3WidgetProvider") -> TYPE_W3
        className.endsWith("W4WidgetProvider") -> TYPE_W4
        className.endsWith("W5WidgetProvider") -> TYPE_W5
        else -> null
    }

    fun updateAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val providers = listOf(
            W1WidgetProvider::class.java to TYPE_W1,
            W2WidgetProvider::class.java to TYPE_W2,
            W3WidgetProvider::class.java to TYPE_W3,
            W4WidgetProvider::class.java to TYPE_W4,
            W5WidgetProvider::class.java to TYPE_W5,
        )
        for ((clazz, type) in providers) {
            val ids = runCatching {
                manager.getAppWidgetIds(android.content.ComponentName(context, clazz))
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

    private fun snapshot(context: Context): JSONObject = runCatching {
        val raw = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
            .getString(SNAPSHOT_KEY, "{}") ?: "{}"
        JSONObject(raw)
    }.getOrDefault(JSONObject())

    private fun render(
        context: Context,
        manager: AppWidgetManager,
        widgetId: Int,
        type: String,
    ) {
        val data = snapshot(context)
        val config = config(context, widgetId)
        val night = (context.resources.configuration.uiMode and
            Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        val dark = when (config.optString("theme", "system")) {
            "light" -> false
            "dark" -> true
            else -> night
        }
        val accent = when (type) {
            TYPE_W2 -> 0xFFFFD978.toInt()
            TYPE_W3 -> 0xFF9EE3A2.toInt()
            TYPE_W4 -> 0xFFFFB86B.toInt()
            TYPE_W5 -> 0xFF9FA8FF.toInt()
            else -> 0xFFC7B8FF.toInt()
        }
        val views = RemoteViews(context.packageName, R.layout.wallet_widget)
        val options = runCatching { manager.getAppWidgetOptions(widgetId) }.getOrNull()
        val width = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 180) ?: 180
        val height = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 180) ?: 180
        val tall = height >= 260
        val wide = width >= 250
        val showProgress = height >= 158
        val showStats = height >= 190
        val showDivider = height >= 200
        val showActions = height >= 145

        styleRoot(views, dark, accent)
        views.setOnClickPendingIntent(R.id.ww_open, open(context, type, widgetId, data))
        views.setTextColor(R.id.ww_title, primary(dark))
        views.setTextColor(R.id.ww_status, muted(dark))
        views.setTextColor(R.id.ww_open, accent)
        views.setInt(R.id.ww_open, "setBackgroundResource", chip(dark))
        views.setTextColor(R.id.ww_hero_label, muted(dark))
        views.setTextColor(R.id.ww_hero, primary(dark))
        views.setTextColor(R.id.ww_hero_meta, muted(dark))

        val model = when (type) {
            TYPE_W2 -> quickExpense(context, data, config, dark, accent)
            TYPE_W3 -> shared(context, data, config, dark, accent)
            TYPE_W4 -> budget(context, data, config, dark, accent)
            TYPE_W5 -> tabs(context, data, config, dark, accent)
            else -> snapshotModel(context, data, dark, accent)
        }

        views.setTextViewText(R.id.ww_title, model.title)
        views.setTextViewText(R.id.ww_status, model.status)
        views.setTextViewText(R.id.ww_hero_label, model.heroLabel)
        views.setTextViewText(R.id.ww_hero, model.hero)
        views.setTextViewTextSize(
            R.id.ww_hero,
            TypedValue.COMPLEX_UNIT_SP,
            heroSize(model.hero, wide),
        )
        views.setTextViewText(R.id.ww_hero_meta, model.heroMeta)
        views.setTextColor(R.id.ww_hero, model.heroColor ?: accent)

        val showBar = showProgress && model.progress >= 0
        views.setViewVisibility(R.id.ww_progress, if (showBar) View.VISIBLE else View.GONE)
        if (showBar) {
            views.setProgressBar(R.id.ww_progress, 100, model.progress.coerceIn(0, 100), false)
        }

        views.setViewVisibility(R.id.ww_stats, if (showStats) View.VISIBLE else View.GONE)
        for (index in 0 until 4) {
            val stat = model.stats.getOrNull(index)
            if (stat == null) {
                views.setViewVisibility(statBox(index), View.GONE)
                continue
            }
            views.setViewVisibility(statBox(index), View.VISIBLE)
            views.setTextViewText(statValue(index), stat.value)
            views.setTextColor(statValue(index), stat.color ?: primary(dark))
            views.setTextViewText(statLabel(index), stat.label)
            views.setTextColor(statLabel(index), muted(dark))
        }
        if (!wide && model.stats.size == 4) {
            // Very narrow widgets keep the two most important figures.
            views.setViewVisibility(R.id.ww_stat_box_2, View.GONE)
            views.setViewVisibility(R.id.ww_stat_box_3, View.GONE)
            views.setViewVisibility(R.id.ww_stat_box_4, View.VISIBLE)
        }

        views.setViewVisibility(R.id.ww_divider, if (showDivider) View.VISIBLE else View.GONE)
        val rowCount = when {
            tall -> 3
            height >= 235 -> 2
            height >= 205 -> 1
            else -> 0
        }
        val rows = if (model.rows.isEmpty()) listOf(emptyRow(model.emptyText ?: "No records yet")) else model.rows
        fillRows(context, views, widgetId, type, rows, rowCount, dark, accent)

        views.setViewVisibility(R.id.ww_actions, if (showActions) View.VISIBLE else View.GONE)
        fillActions(context, views, widgetId, type, model.actions, dark, accent)
        if (!wide) {
            // Narrow widgets still show all actions; RemoteViews cannot wrap, so
            // trim labels are already short and weight keeps them usable.
        }

        manager.updateAppWidget(widgetId, views)
    }

    private fun styleRoot(views: RemoteViews, dark: Boolean, accent: Int) {
        views.setInt(
            R.id.ww_root,
            "setBackgroundResource",
            if (dark) R.drawable.orbit_widget_bg_dark else R.drawable.orbit_widget_bg_light,
        )
        views.setInt(R.id.ww_accent, "setBackgroundColor", accent)
        views.setInt(R.id.ww_divider, "setBackgroundColor", if (dark) 0x22FFFFFF else 0x22000000)
    }

    // --- models --------------------------------------------------------------

    private data class Stat(val value: String, val label: String, val color: Int? = null)
    private data class Row(
        val title: String,
        val sub: String,
        val value: String,
        val color: Int,
        val route: String,
        val argument: String? = null,
    )
    private data class Action(val label: String, val route: String, val argument: String? = null)
    private data class Model(
        val title: String,
        val status: String,
        val heroLabel: String,
        val hero: String,
        val heroMeta: String,
        val heroColor: Int? = null,
        val progress: Int = -1,
        val stats: List<Stat> = emptyList(),
        val rows: List<Row> = emptyList(),
        val actions: List<Action> = emptyList(),
        val emptyText: String? = null,
    )

    private fun snapshotModel(context: Context, data: JSONObject, dark: Boolean, accent: Int): Model {
        val spent = data.optInt("spent", 0)
        val budget = data.optInt("budget", 0)
        val remaining = data.optInt("remaining", 0)
        val progress = data.optInt("progress", 0) / 100
        val categories = array(data, "categories")
        val rows = categories.take(3).map { category ->
            Row(
                title = category.optString("name", "Category"),
                sub = if (progress > 0) "" else "",
                value = money(category.optInt("spent", 0)),
                color = category.optInt("color", accent),
                route = "wallet",
            )
        }
        return Model(
            title = "ORBIT WALLET",
            status = data.optString("monthLabel", "This month").uppercase(Locale.US),
            heroLabel = "SPENT THIS MONTH",
            hero = money(spent),
            heroMeta = if (budget > 0) "of ${money(budget)} · ${progress}%" else "No monthly budget yet",
            heroColor = 0xFFFFB4A8.toInt(),
            progress = if (budget > 0) progress else -1,
            stats = listOf(
                Stat(money(remaining), "REMAINING", if (remaining < 0) 0xFFFF9E8C.toInt() else 0xFF9EE3A2.toInt()),
                Stat(money(data.optInt("safeToSpend", 0)), "SAFE / DAY"),
                Stat(money(data.optInt("owedToMe", 0)), "OWED TO ME", 0xFF9EE3A2.toInt()),
                Stat(money(data.optInt("iOwe", 0)), "I OWE", 0xFFFF9E8C.toInt()),
            ),
            rows = rows,
            actions = listOf(Action("EXPENSE", "walletExpense"), Action("SHARED", "walletShared"), Action("TABS", "wallet")),
            emptyText = "No spending recorded this month",
        )
    }

    private fun quickExpense(
        context: Context,
        data: JSONObject,
        config: JSONObject,
        dark: Boolean,
        accent: Int,
    ): Model {
        val filter = config.optString("filter", "")
        val categories = array(data, "quickCategories")
        val ordered = if (filter.isEmpty()) categories else categories.sortedByDescending {
            it.optString("id") == filter
        }
        val latest = array(data, "recent")
        val rows = ordered.take(3).map { category ->
            Row(
                title = category.optString("name", "Category"),
                sub = "tap to add",
                value = "",
                color = category.optInt("color", accent),
                route = "walletExpense",
                argument = category.optString("id"),
            )
        }
        val latestText = latest.firstOrNull()?.let {
            "${it.optString("merchant", "Transaction")} · ${money(it.optInt("amount", 0))}"
        } ?: "No transactions yet"
        return Model(
            title = "QUICK EXPENSE",
            status = "QUICK ENTRY",
            heroLabel = "RECORD A PURCHASE",
            hero = "＋",
            heroMeta = latestText,
            heroColor = accent,
            stats = listOf(
                Stat(money(data.optInt("spent", 0)), "SPENT"),
                Stat(money(data.optInt("income", 0)), "INCOME", 0xFF9EE3A2.toInt()),
                Stat(money(data.optInt("savings", 0)), "SAVED"),
                Stat(money(data.optInt("remaining", 0)), "BUDGET LEFT"),
            ),
            rows = rows,
            actions = listOf(Action("EXPENSE", "walletExpense"), Action("SHARED", "walletShared"), Action("TABS", "wallet")),
            emptyText = "Create an expense category first",
        )
    }

    private fun shared(
        context: Context,
        data: JSONObject,
        config: JSONObject,
        dark: Boolean,
        accent: Int,
    ): Model {
        val filter = config.optString("filter", "")
        val friends = array(data, "friends")
        val groups = array(data, "groups")
        val ordered = if (filter.isEmpty()) friends else friends.sortedByDescending {
            it.optString("id") == filter
        }
        val rows = ArrayList<Row>()
        for (friend in ordered.take(if (filter.isEmpty()) 2 else 3)) {
            val net = friend.optInt("net", 0)
            rows.add(
                Row(
                    title = friend.optString("name", "Friend"),
                    sub = if (net >= 0) "owes you" else "you owe",
                    value = money(net),
                    color = if (net >= 0) 0xFF9EE3A2.toInt() else 0xFFFF9E8C.toInt(),
                    route = "walletShared",
                ),
            )
        }
        if (rows.size < 3 && filter.isEmpty()) {
            for (group in groups.take(3 - rows.size)) {
                val net = group.optInt("net", 0)
                rows.add(
                    Row(
                        title = group.optString("name", "Group"),
                        sub = group.optString("purpose", "shared"),
                        value = money(net),
                        color = 0xFFC7B8FF.toInt(),
                        route = "walletShared",
                    ),
                )
            }
        }
        val owed = data.optInt("owedToMe", 0)
        val iOwe = data.optInt("iOwe", 0)
        return Model(
            title = "SHARED LEDGER",
            status = "${friends.size + groups.size} OPEN",
            heroLabel = "OWED TO YOU",
            hero = money(owed),
            heroMeta = if (iOwe > 0) "You owe ${money(iOwe)} · net ${money(owed - iOwe)}" else "Nothing owed by you",
            heroColor = 0xFF9EE3A2.toInt(),
            stats = listOf(
                Stat(money(owed), "OWED TO ME", 0xFF9EE3A2.toInt()),
                Stat(money(iOwe), "I OWE", 0xFFFF9E8C.toInt()),
                Stat(money(owed - iOwe), "NET"),
                Stat("${friends.size}", "FRIENDS"),
            ),
            rows = rows,
            actions = listOf(
                Action("ADD SHARED", "walletSharedAdd"),
                Action("SETTLE", "walletShared"),
                Action("WALLET", "wallet"),
            ),
            emptyText = "Add a friend to start sharing",
        )
    }

    private fun budget(
        context: Context,
        data: JSONObject,
        config: JSONObject,
        dark: Boolean,
        accent: Int,
    ): Model {
        val filter = config.optString("filter", "")
        val budgets = array(data, "budgets")
        val ordered = if (filter.isEmpty()) budgets else budgets.sortedByDescending {
            it.optString("id") == filter
        }
        val rows = ordered.take(3).map { item ->
            val amount = item.optInt("amount", 0)
            val spent = item.optInt("spent", 0)
            val pct = if (amount <= 0) 0 else (spent * 100 / amount)
            Row(
                title = item.optString("name", "Budget"),
                sub = "$pct% used",
                value = money(amount - spent),
                color = item.optInt("color", if (pct > item.optInt("threshold", 80)) 0xFFFF9E8C.toInt() else 0xFF9EE3A2.toInt()),
                route = "walletBudget",
            )
        }
        val spent = data.optInt("spent", 0)
        val limit = data.optInt("budget", 0)
        val remaining = data.optInt("remaining", 0)
        val progress = data.optInt("progress", 0) / 100
        return Model(
            title = "BUDGET MONITOR",
            status = data.optString("monthLabel", "This month").uppercase(Locale.US),
            heroLabel = "LEFT TO SPEND",
            hero = money(remaining),
            heroMeta = if (limit > 0) "${money(spent)} of ${money(limit)} · $progress%" else "Set a monthly budget",
            heroColor = if (remaining < 0) 0xFFFF9E8C.toInt() else 0xFF9EE3A2.toInt(),
            progress = if (limit > 0) progress else -1,
            stats = listOf(
                Stat(money(spent), "SPENT"),
                Stat(money(limit), "BUDGET"),
                Stat(money(data.optInt("safeToSpend", 0)), "SAFE / DAY"),
                Stat("${data.optInt("daysLeft", 0)}", "DAYS LEFT"),
            ),
            rows = rows,
            actions = listOf(Action("BUDGETS", "walletBudget"), Action("EXPENSE", "walletExpense"), Action("TABS", "wallet")),
            emptyText = "Set a monthly or category budget",
        )
    }

    private fun tabs(
        context: Context,
        data: JSONObject,
        config: JSONObject,
        dark: Boolean,
        accent: Int,
    ): Model {
        val filter = config.optString("filter", "")
        val tabs = array(data, "tabs")
        val ordered = if (filter.isEmpty()) tabs else tabs.sortedByDescending {
            it.optString("id") == filter
        }
        val rows = ordered.take(3).map { tab ->
            val balance = tab.optInt("balance", 0)
            Row(
                title = tab.optString("name", "Tab"),
                sub = tab.optString("counterparty", ""),
                value = money(balance),
                color = if (balance >= 0) 0xFF9EE3A2.toInt() else 0xFFFF9E8C.toInt(),
                route = "walletTab",
                argument = tab.optString("id"),
            )
        }
        val total = tabs.sumOf { abs(it.optInt("balance", 0)) }
        return Model(
            title = "OPEN TABS",
            status = "${tabs.size} OPEN",
            heroLabel = "OUTSTANDING",
            hero = money(total),
            heroMeta = if (tabs.isEmpty()) "No running tabs" else "${tabs.size} open · tap a tab to settle",
            heroColor = accent,
            stats = listOf(
                Stat("${tabs.size}", "TABS"),
                Stat(money(data.optInt("owedToMe", 0)), "OWED TO ME", 0xFF9EE3A2.toInt()),
                Stat(money(data.optInt("iOwe", 0)), "I OWE", 0xFFFF9E8C.toInt()),
                Stat("${array(data, "friends").size}", "FRIENDS"),
            ),
            rows = rows,
            actions = listOf(Action("TABS", "walletShared"), Action("SHARED", "walletShared"), Action("EXPENSE", "walletExpense")),
            emptyText = "No running tabs",
        )
    }

    // --- binding -------------------------------------------------------------

    private fun fillRows(
        context: Context,
        views: RemoteViews,
        widgetId: Int,
        type: String,
        rows: List<Row>,
        count: Int,
        dark: Boolean,
        accent: Int,
    ) {
        val rowIds = intArrayOf(R.id.ww_row_1, R.id.ww_row_2, R.id.ww_row_3)
        val dotIds = intArrayOf(R.id.ww_row_dot_1, R.id.ww_row_dot_2, R.id.ww_row_dot_3)
        val titleIds = intArrayOf(R.id.ww_row_title_1, R.id.ww_row_title_2, R.id.ww_row_title_3)
        val subIds = intArrayOf(R.id.ww_row_sub_1, R.id.ww_row_sub_2, R.id.ww_row_sub_3)
        val valueIds = intArrayOf(R.id.ww_row_value_1, R.id.ww_row_value_2, R.id.ww_row_value_3)
        for (index in 0 until 3) {
            val row = rows.getOrNull(index)
            if (index >= count || row == null) {
                views.setViewVisibility(rowIds[index], View.GONE)
                continue
            }
            views.setViewVisibility(rowIds[index], View.VISIBLE)
            views.setTextViewText(titleIds[index], row.title)
            views.setTextColor(titleIds[index], primary(dark))
            views.setTextViewText(subIds[index], row.sub)
            views.setTextColor(subIds[index], muted(dark))
            views.setTextViewText(valueIds[index], row.value)
            views.setTextColor(valueIds[index], row.color)
            views.setTextViewText(dotIds[index], "●")
            views.setTextColor(dotIds[index], row.color)
            views.setOnClickPendingIntent(
                rowIds[index],
                openRoute(context, widgetId, type, index, row.route, row.argument),
            )
        }
    }

    private fun fillActions(
        context: Context,
        views: RemoteViews,
        widgetId: Int,
        type: String,
        actions: List<Action>,
        dark: Boolean,
        accent: Int,
    ) {
        val ids = intArrayOf(R.id.ww_action_1, R.id.ww_action_2, R.id.ww_action_3)
        for (index in 0 until 3) {
            val action = actions.getOrNull(index)
            if (action == null) {
                views.setViewVisibility(ids[index], View.GONE)
                continue
            }
            views.setViewVisibility(ids[index], View.VISIBLE)
            views.setTextViewText(ids[index], action.label)
            views.setTextColor(ids[index], if (index == 0) accent else primary(dark))
            views.setInt(ids[index], "setBackgroundResource", chip(dark))
            views.setOnClickPendingIntent(
                ids[index],
                openRoute(context, widgetId, type, 10 + index, action.route, action.argument),
            )
        }
    }

    private fun open(context: Context, type: String, widgetId: Int, data: JSONObject): PendingIntent {
        val route = when (type) {
            TYPE_W2 -> "walletExpense"
            TYPE_W3 -> "walletShared"
            TYPE_W4 -> "walletBudget"
            TYPE_W5 -> "walletShared"
            else -> "wallet"
        }
        return openRoute(context, widgetId, type, 0, route, null)
    }

    private fun openRoute(
        context: Context,
        widgetId: Int,
        type: String,
        offset: Int,
        route: String,
        argument: String?,
    ): PendingIntent {
        val typeCode = when (type) {
            TYPE_W2 -> 2000
            TYPE_W3 -> 3000
            TYPE_W4 -> 4000
            TYPE_W5 -> 5000
            else -> 1000
        }
        return OrbitWidgetIntents.openRoute(
            context,
            typeCode + widgetId * 20 + offset,
            route,
            argument,
        )
    }

    private fun array(objectValue: JSONObject, key: String): List<JSONObject> {
        val source: JSONArray = objectValue.optJSONArray(key) ?: return emptyList()
        val out = ArrayList<JSONObject>(source.length())
        for (index in 0 until source.length()) {
            source.optJSONObject(index)?.let { out.add(it) }
        }
        return out
    }

    private fun emptyRow(text: String) = Row(text, "", "", 0xFFA3A0BA.toInt(), "wallet")

    private fun statValue(index: Int) = intArrayOf(
        R.id.ww_stat_value_1,
        R.id.ww_stat_value_2,
        R.id.ww_stat_value_3,
        R.id.ww_stat_value_4,
    )[index]

    private fun statLabel(index: Int) = intArrayOf(
        R.id.ww_stat_label_1,
        R.id.ww_stat_label_2,
        R.id.ww_stat_label_3,
        R.id.ww_stat_label_4,
    )[index]

    private fun statBox(index: Int) = intArrayOf(
        R.id.ww_stat_box_1,
        R.id.ww_stat_box_2,
        R.id.ww_stat_box_3,
        R.id.ww_stat_box_4,
    )[index]

    // --- formatting ----------------------------------------------------------

    fun money(minor: Int): String {
        val body = String.format(Locale.US, "%,.2f", abs(minor.toLong()) / 100.0)
        return if (minor < 0) "-€$body" else "€$body"
    }

    private fun heroSize(text: String, wide: Boolean): Float = when {
        text.length > 13 -> 19f
        text.length > 10 -> 23f
        text.length > 8 -> 26f
        wide -> 33f
        else -> 29f
    }

    private fun primary(dark: Boolean) = if (dark) 0xFFF4F0FF.toInt() else 0xFF2A2438.toInt()
    private fun muted(dark: Boolean) = if (dark) 0xFFA3A0BA.toInt() else 0xFF6F687E.toInt()
    private fun chip(dark: Boolean) =
        if (dark) R.drawable.orbit_widget_chip_dark else R.drawable.orbit_widget_chip_light

    // --- per-widget configuration -------------------------------------------

    private fun preferences(context: Context) =
        context.getSharedPreferences("orbit_wallet_widgets", Context.MODE_PRIVATE)

    fun config(context: Context, widgetId: Int): JSONObject = runCatching {
        JSONObject(preferences(context).getString("config_$widgetId", "{}") ?: "{}")
    }.getOrDefault(JSONObject())

    fun saveConfig(context: Context, widgetId: Int, config: JSONObject) {
        preferences(context).edit().putString("config_$widgetId", config.toString()).apply()
        updateWidget(context, widgetId)
    }

    fun removeConfig(context: Context, widgetId: Int) {
        preferences(context).edit().remove("config_$widgetId").apply()
    }

    fun snapshotForConfig(context: Context): JSONObject = snapshot(context)
}

// --- providers ---------------------------------------------------------------

abstract class WalletWidgetProviderBase : AppWidgetProvider() {
    abstract val type: String

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (id in appWidgetIds) WalletWidgets.updateWidget(context, id)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        WalletWidgets.updateWidget(context, appWidgetId)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        for (id in appWidgetIds) WalletWidgets.removeConfig(context, id)
    }
}

class W1WidgetProvider : WalletWidgetProviderBase() {
    override val type = WalletWidgets.TYPE_W1
}

class W2WidgetProvider : WalletWidgetProviderBase() {
    override val type = WalletWidgets.TYPE_W2
}

class W3WidgetProvider : WalletWidgetProviderBase() {
    override val type = WalletWidgets.TYPE_W3
}

class W4WidgetProvider : WalletWidgetProviderBase() {
    override val type = WalletWidgets.TYPE_W4
}

class W5WidgetProvider : WalletWidgetProviderBase() {
    override val type = WalletWidgets.TYPE_W5
}

// --- configuration -----------------------------------------------------------

/** Theme and filter picker. Each widget instance stores its own choice. */
class WalletWidgetConfigActivity : Activity() {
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
        val type = WalletWidgets.typeForProvider(
            runCatching { manager.getAppWidgetInfo(widgetId)?.provider?.className }.getOrNull(),
        ) ?: WalletWidgets.TYPE_W1
        val data = WalletWidgets.snapshotForConfig(this)
        val labels = ArrayList<String>()
        val values = ArrayList<JSONObject>()

        labels.add("Theme · follow system")
        values.add(JSONObject().put("theme", "system"))
        labels.add("Theme · Midnight Ledger")
        values.add(JSONObject().put("theme", "dark"))
        labels.add("Theme · Ivory")
        values.add(JSONObject().put("theme", "light"))

        when (type) {
            WalletWidgets.TYPE_W2 -> {
                labels.add("Categories · all")
                values.add(JSONObject().put("theme", "system").put("filter", ""))
                for (index in 0 until (data.optJSONArray("quickCategories")?.length() ?: 0)) {
                    val category = data.optJSONArray("quickCategories")?.optJSONObject(index) ?: continue
                    labels.add("Category · ${category.optString("name", "Category")}")
                    values.add(JSONObject().put("theme", "system").put("filter", category.optString("id")))
                }
            }
            WalletWidgets.TYPE_W3 -> {
                labels.add("People · all balances")
                values.add(JSONObject().put("theme", "system").put("filter", ""))
                for (index in 0 until (data.optJSONArray("friends")?.length() ?: 0)) {
                    val friend = data.optJSONArray("friends")?.optJSONObject(index) ?: continue
                    labels.add("Friend · ${friend.optString("name", "Friend")}")
                    values.add(JSONObject().put("theme", "system").put("filter", friend.optString("id")))
                }
            }
            WalletWidgets.TYPE_W4 -> {
                labels.add("Budgets · all")
                values.add(JSONObject().put("theme", "system").put("filter", ""))
                for (index in 0 until (data.optJSONArray("budgets")?.length() ?: 0)) {
                    val budget = data.optJSONArray("budgets")?.optJSONObject(index) ?: continue
                    labels.add("Budget · ${budget.optString("name", "Budget")}")
                    values.add(JSONObject().put("theme", "system").put("filter", budget.optString("id")))
                }
            }
            WalletWidgets.TYPE_W5 -> {
                labels.add("Tabs · all open")
                values.add(JSONObject().put("theme", "system").put("filter", ""))
                for (index in 0 until (data.optJSONArray("tabs")?.length() ?: 0)) {
                    val tab = data.optJSONArray("tabs")?.optJSONObject(index) ?: continue
                    labels.add("Tab · ${tab.optString("name", "Tab")}")
                    values.add(JSONObject().put("theme", "system").put("filter", tab.optString("id")))
                }
            }
            else -> {
                labels.add("Snapshot · monthly overview")
                values.add(JSONObject().put("theme", "system"))
            }
        }

        val night = (resources.configuration.uiMode and
            Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor(if (night) "#0D0E18" else "#F7F2E8"))
            setPadding(36, 48, 36, 24)
        }
        val title = TextView(this).apply {
            text = "Configure ${titleFor(type)}"
            textSize = 22f
            setTextColor(Color.parseColor(if (night) "#F4F0FF" else "#2A2438"))
            setPadding(0, 0, 0, 12)
        }
        val subtitle = TextView(this).apply {
            text = "Each widget keeps its own theme and filter."
            textSize = 13f
            setTextColor(Color.parseColor("#A3A0BA"))
            setPadding(0, 0, 0, 24)
        }
        val list = ListView(this)
        list.adapter = ArrayAdapter(this, android.R.layout.simple_list_item_1, labels)
        list.setOnItemClickListener { _, _, position, _ ->
            val chosen = values.getOrNull(position) ?: JSONObject()
            val config = JSONObject()
                .put("type", type)
                .put("theme", chosen.optString("theme", "system"))
                .put("filter", chosen.optString("filter", ""))
                .put("configured", true)
            WalletWidgets.saveConfig(this, widgetId, config)
            val result = Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
            setResult(RESULT_OK, result)
            finish()
        }
        root.addView(title, ViewGroup.LayoutParams(-1, -2))
        root.addView(subtitle, ViewGroup.LayoutParams(-1, -2))
        root.addView(list, LinearLayout.LayoutParams(-1, 0, 1f))
        setContentView(root)
    }

    private fun titleFor(type: String) = when (type) {
        WalletWidgets.TYPE_W1 -> "Wallet snapshot"
        WalletWidgets.TYPE_W2 -> "Quick expense"
        WalletWidgets.TYPE_W3 -> "Shared ledger"
        WalletWidgets.TYPE_W4 -> "Budget monitor"
        else -> "Open tabs"
    }
}
