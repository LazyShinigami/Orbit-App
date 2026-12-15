package com.orbitvault.app.widgets

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import com.orbitvault.app.MainActivity

/** PendingIntent factory shared by every Orbit widget renderer. */
object OrbitWidgetIntents {
    const val ACTION_REFRESH = "com.orbitvault.app.widgets.REFRESH"
    const val ACTION_ROW = "com.orbitvault.app.widgets.ROW"
    const val ACTION_LIVE_TOGGLE = "com.orbitvault.app.widgets.LIVE_TOGGLE"
    const val ACTION_BOOT = "com.orbitvault.app.widgets.BOOT"

    const val EXTRA_KIND = "com.orbitvault.app.widgets.extra.KIND"
    const val EXTRA_WIDGET_ID = "com.orbitvault.app.widgets.extra.WIDGET_ID"
    const val EXTRA_SERVICE = "com.orbitvault.app.widgets.extra.SERVICE"
    const val EXTRA_ACTION = "com.orbitvault.app.widgets.extra.ACTION"
    const val EXTRA_ID = "com.orbitvault.app.widgets.extra.ID"
    const val EXTRA_DATE = "com.orbitvault.app.widgets.extra.DATE"

    // Public routes consumed by Flutter. They are intentionally narrow feature
    // entry points rather than "open the app" shortcuts.
    const val ROUTE_VAULT = "vault"
    const val ROUTE_VAULT_ADD = "vaultAdd"
    const val ROUTE_VAULT_COPY = "vaultCopy"
    const val ROUTE_NOTES = "notes"
    const val ROUTE_NOTE = "note"
    const val ROUTE_NEW_NOTE = "newNote"
    const val ROUTE_PLANNER = "planner"
    const val ROUTE_PERIOD = "period"
    const val ROUTE_PERIOD_LOG = "periodLog"
    const val ROUTE_PULSE = "pulse"
    const val ROUTE_PEDOMETER = "pedometer"
    const val ROUTE_GEO = "geo"
    const val ROUTE_POLAROID = "polaroid"
    const val ROUTE_POLAROID_CAPTURE = "polaroidCapture"

    fun mainActivityIntent(
        context: Context,
        route: String,
        argument: String? = null,
    ): Intent = Intent(context, MainActivity::class.java).apply {
        putExtra(MainActivity.EXTRA_WIDGET_ROUTE, route)
        if (!argument.isNullOrBlank()) putExtra(MainActivity.EXTRA_WIDGET_ROUTE_ARG, argument)
        addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP,
        )
    }

    fun openRoute(
        context: Context,
        requestCode: Int,
        route: String,
        argument: String? = null,
    ): PendingIntent = PendingIntent.getActivity(
        context,
        requestCode,
        mainActivityIntent(context, route, argument),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    fun authThenCopy(context: Context, requestCode: Int, entryId: String): PendingIntent {
        val intent = Intent(context, OrbitVaultAuthActivity::class.java).apply {
            putExtra(EXTRA_ID, entryId)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun refresh(context: Context, kind: OrbitWidgetKind, requestCode: Int): PendingIntent =
        broadcast(context, kind, ACTION_REFRESH, requestCode, null)

    fun row(
        context: Context,
        kind: OrbitWidgetKind,
        requestCode: Int,
        action: String,
        service: OrbitWidgetService,
        id: String,
        date: String,
    ): PendingIntent {
        val extras = Intent()
            .putExtra(EXTRA_SERVICE, service.key)
            .putExtra(EXTRA_ACTION, action)
            .putExtra(EXTRA_ID, id)
            .putExtra(EXTRA_DATE, date)
        return broadcast(context, kind, ACTION_ROW, requestCode, extras)
    }

    fun liveToggle(context: Context, kind: OrbitWidgetKind, requestCode: Int): PendingIntent =
        broadcast(context, kind, ACTION_LIVE_TOGGLE, requestCode, null)

    private fun broadcast(
        context: Context,
        kind: OrbitWidgetKind,
        action: String,
        requestCode: Int,
        extras: Intent?,
    ): PendingIntent {
        val intent = Intent(context, providerClass(kind)).apply {
            this.action = action
            putExtra(EXTRA_KIND, kind.key)
            extras?.let { source ->
                source.extras?.keySet()?.forEach { key ->
                    @Suppress("DEPRECATION")
                    putExtra(key, source.extras?.get(key)?.toString())
                }
            }
            // Unique data keeps PendingIntents distinct per widget/action.
            data = Uri.parse("orbit-widget://$action/${kind.key}/$requestCode")
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun providerClass(kind: OrbitWidgetKind): Class<*> = kindProviderMap.getValue(kind)

    private val kindProviderMap: Map<OrbitWidgetKind, Class<*>> = mapOf(
        OrbitWidgetKind.P4 to P4WidgetProvider::class.java,
        OrbitWidgetKind.PD1 to Pd1WidgetProvider::class.java,
        OrbitWidgetKind.PD2 to Pd2WidgetProvider::class.java,
        OrbitWidgetKind.PD5 to Pd5WidgetProvider::class.java,
        OrbitWidgetKind.PD4 to Pd4WidgetProvider::class.java,
        OrbitWidgetKind.N1 to N1WidgetProvider::class.java,
        OrbitWidgetKind.N2 to N2WidgetProvider::class.java,
        OrbitWidgetKind.N3 to N3WidgetProvider::class.java,
        OrbitWidgetKind.D1 to D1WidgetProvider::class.java,
        OrbitWidgetKind.D2 to D2WidgetProvider::class.java,
        OrbitWidgetKind.D5 to D5WidgetProvider::class.java,
        OrbitWidgetKind.PT1 to Pt1WidgetProvider::class.java,
        OrbitWidgetKind.PT2 to Pt2WidgetProvider::class.java,
        OrbitWidgetKind.PT3 to Pt3WidgetProvider::class.java,
        OrbitWidgetKind.H1 to H1WidgetProvider::class.java,
        OrbitWidgetKind.H2 to H2WidgetProvider::class.java,
        OrbitWidgetKind.H4 to H4WidgetProvider::class.java,
        OrbitWidgetKind.H5 to H5WidgetProvider::class.java,
        OrbitWidgetKind.G2 to G2WidgetProvider::class.java,
        OrbitWidgetKind.G3 to G3WidgetProvider::class.java,
        OrbitWidgetKind.PC1 to Pc1WidgetProvider::class.java,
        OrbitWidgetKind.PC3 to Pc3WidgetProvider::class.java,
    )
}
