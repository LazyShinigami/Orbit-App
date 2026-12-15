package com.orbitvault.app.widgets

import android.content.ComponentName
import android.content.Context
import android.content.res.Configuration
import androidx.annotation.LayoutRes
import com.orbitvault.app.R

/** The Orbit service that owns a widget's data. */
enum class OrbitWidgetService(val key: String, val displayName: String, val accent: Int) {
    PASSWORD("password", "Password Vault", 0xFFAA96FF.toInt()),
    PEDOMETER("pedometer", "Pedometer", 0xFF4FC3F7.toInt()),
    NOTES("notes", "Notes", 0xFFF2B24C.toInt()),
    PLANNER("planner", "Day Planner", 0xFF6C9BFF.toInt()),
    PERIOD("period", "Period Tracker", 0xFFD98A9E.toInt()),
    HABITS("habits", "Orbit Pulse", 0xFF8FCB9B.toInt()),
    GEO("geo", "Geo-Scrapbook", 0xFF5FC7C1.toInt()),
    POLAROID("polaroid", "Polaroid Camera", 0xFFF2D9A6.toInt()),
}

/** Layout templates shared by the 22 approved widgets. */
enum class OrbitWidgetTemplate {
    LIST,
    METRIC,
    LIVE,
    WEEK,
    NOTE,
    CYCLE,
    PHOTO,
}

/**
 * Registry of every approved widget. Each kind becomes its own AppWidgetProvider
 * component (so it appears separately in the launcher picker) but shares one
 * renderer, store and interaction layer.
 *
 * Minimal sizes are expressed in dp as required by AppWidgetProviderInfo.
 */
enum class OrbitWidgetKind(
    val key: String,
    val service: OrbitWidgetService,
    val label: String,
    @LayoutRes val initialLayout: Int,
    @LayoutRes val previewLayout: Int,
    val minWidth: Int,
    val minHeight: Int,
    val minResizeWidth: Int,
    val minResizeHeight: Int,
    val template: OrbitWidgetTemplate,
    val updatePeriodMillis: Int = 0,
    val description: String = "",
) {
    P4(
        key = "p4",
        service = OrbitWidgetService.PASSWORD,
        label = "Vault · Quick copy",
        initialLayout = R.layout.orbit_widget_vault,
        previewLayout = R.layout.orbit_widget_vault,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.LIST,
        description = "Authenticated quick copy from your vault.",
    ),

    PD1(
        key = "pd1",
        service = OrbitWidgetService.PEDOMETER,
        label = "Pedometer · Live steps",
        initialLayout = R.layout.orbit_widget_pedometer_live,
        previewLayout = R.layout.orbit_widget_pedometer_live,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.LIVE,
        description = "Live step count while a walk is tracking.",
    ),
    PD2(
        key = "pd2",
        service = OrbitWidgetService.PEDOMETER,
        label = "Pedometer · Daily progress",
        initialLayout = R.layout.orbit_widget_ring_metric,
        previewLayout = R.layout.orbit_widget_ring_metric,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.METRIC,
        description = "Today's steps, distance and screen time.",
    ),
    PD5(
        key = "pd5",
        service = OrbitWidgetService.PEDOMETER,
        label = "Pedometer · Weekly steps",
        initialLayout = R.layout.orbit_widget_week_chart,
        previewLayout = R.layout.orbit_widget_week_chart,
        minWidth = 180,
        minHeight = 110,
        minResizeWidth = 180,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.WEEK,
        description = "A seven-day step overview.",
    ),
    PD4(
        key = "pd4",
        service = OrbitWidgetService.PEDOMETER,
        label = "Pedometer · Walk session",
        initialLayout = R.layout.orbit_widget_pedometer_live,
        previewLayout = R.layout.orbit_widget_pedometer_live,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.LIVE,
        description = "Live walking-session timer and stats.",
    ),

    N1(
        key = "n1",
        service = OrbitWidgetService.NOTES,
        label = "Notes · Pinned note",
        initialLayout = R.layout.orbit_widget_note,
        previewLayout = R.layout.orbit_widget_note,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.NOTE,
        description = "One pinned note at a glance.",
    ),
    N2(
        key = "n2",
        service = OrbitWidgetService.NOTES,
        label = "Notes · Recent notes",
        initialLayout = R.layout.orbit_widget_notes_list,
        previewLayout = R.layout.orbit_widget_notes_list,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.LIST,
        description = "Jump back into your recent notes.",
    ),
    N3(
        key = "n3",
        service = OrbitWidgetService.NOTES,
        label = "Notes · Quick capture",
        initialLayout = R.layout.orbit_widget_note,
        previewLayout = R.layout.orbit_widget_note,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.NOTE,
        description = "Capture a thought in one tap.",
    ),

    D1(
        key = "d1",
        service = OrbitWidgetService.PLANNER,
        label = "Day Planner · Today",
        initialLayout = R.layout.orbit_widget_service_list,
        previewLayout = R.layout.orbit_widget_service_list,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.LIST,
        description = "Tick off today's plan without opening Orbit.",
    ),
    D2(
        key = "d2",
        service = OrbitWidgetService.PLANNER,
        label = "Day Planner · Focus",
        initialLayout = R.layout.orbit_widget_planner_focus,
        previewLayout = R.layout.orbit_widget_planner_focus,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.METRIC,
        description = "Today's intention and top priority.",
    ),
    D5(
        key = "d5",
        service = OrbitWidgetService.PLANNER,
        label = "Day Planner · Week",
        initialLayout = R.layout.orbit_widget_week_chart,
        previewLayout = R.layout.orbit_widget_week_chart,
        minWidth = 180,
        minHeight = 110,
        minResizeWidth = 180,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.WEEK,
        description = "A seven-day view of planned work.",
    ),

    PT1(
        key = "pt1",
        service = OrbitWidgetService.PERIOD,
        label = "Period · Cycle status",
        initialLayout = R.layout.orbit_widget_period,
        previewLayout = R.layout.orbit_widget_period,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.CYCLE,
        description = "Private cycle phase and day.",
    ),
    PT2(
        key = "pt2",
        service = OrbitWidgetService.PERIOD,
        label = "Period · Prediction",
        initialLayout = R.layout.orbit_widget_period,
        previewLayout = R.layout.orbit_widget_period,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.METRIC,
        description = "Next-period prediction, kept private.",
    ),
    PT3(
        key = "pt3",
        service = OrbitWidgetService.PERIOD,
        label = "Period · Quick log",
        initialLayout = R.layout.orbit_widget_service_list,
        previewLayout = R.layout.orbit_widget_service_list,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.LIST,
        description = "Log a private check-in in one tap.",
    ),

    H1(
        key = "h1",
        service = OrbitWidgetService.HABITS,
        label = "Habits · Today",
        initialLayout = R.layout.orbit_widget_service_list,
        previewLayout = R.layout.orbit_widget_service_list,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.LIST,
        description = "Check in on today's habits.",
    ),
    H2(
        key = "h2",
        service = OrbitWidgetService.HABITS,
        label = "Habits · Progress",
        initialLayout = R.layout.orbit_widget_ring_metric,
        previewLayout = R.layout.orbit_widget_ring_metric,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.METRIC,
        description = "Today's completion and active streak.",
    ),
    H4(
        key = "h4",
        service = OrbitWidgetService.HABITS,
        label = "Habits · Week",
        initialLayout = R.layout.orbit_widget_week_chart,
        previewLayout = R.layout.orbit_widget_week_chart,
        minWidth = 180,
        minHeight = 110,
        minResizeWidth = 180,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.WEEK,
        description = "Seven days of habit momentum.",
    ),
    H5(
        key = "h5",
        service = OrbitWidgetService.HABITS,
        label = "Habits · Focus",
        initialLayout = R.layout.orbit_widget_ring_metric,
        previewLayout = R.layout.orbit_widget_ring_metric,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.METRIC,
        description = "Keep one goal in sight.",
    ),

    G2(
        key = "g2",
        service = OrbitWidgetService.GEO,
        label = "Geo · Recent memories",
        initialLayout = R.layout.orbit_widget_geo,
        previewLayout = R.layout.orbit_widget_geo,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.LIST,
        description = "Recent places from your scrapbook.",
    ),
    G3(
        key = "g3",
        service = OrbitWidgetService.GEO,
        label = "Geo · Travel stats",
        initialLayout = R.layout.orbit_widget_geo_stats,
        previewLayout = R.layout.orbit_widget_geo_stats,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.METRIC,
        description = "Memories, places and collections at a glance.",
    ),

    PC1(
        key = "pc1",
        service = OrbitWidgetService.POLAROID,
        label = "Polaroid · Recent shot",
        initialLayout = R.layout.orbit_widget_photo,
        previewLayout = R.layout.orbit_widget_photo,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.PHOTO,
        description = "Your latest Polaroid on the home screen.",
    ),
    PC3(
        key = "pc3",
        service = OrbitWidgetService.POLAROID,
        label = "Polaroid · Favourite",
        initialLayout = R.layout.orbit_widget_photo,
        previewLayout = R.layout.orbit_widget_photo,
        minWidth = 110,
        minHeight = 110,
        minResizeWidth = 110,
        minResizeHeight = 110,
        template = OrbitWidgetTemplate.PHOTO,
        description = "A favourite moment, kept warm.",
    );

    val infoResource: Int
        get() = infoResources.getValue(this)

    companion object {
        private val infoResources: Map<OrbitWidgetKind, Int> = mapOf(
            P4 to R.xml.orbit_widget_p4_info,
            PD1 to R.xml.orbit_widget_pd1_info,
            PD2 to R.xml.orbit_widget_pd2_info,
            PD5 to R.xml.orbit_widget_pd5_info,
            PD4 to R.xml.orbit_widget_pd4_info,
            N1 to R.xml.orbit_widget_n1_info,
            N2 to R.xml.orbit_widget_n2_info,
            N3 to R.xml.orbit_widget_n3_info,
            D1 to R.xml.orbit_widget_d1_info,
            D2 to R.xml.orbit_widget_d2_info,
            D5 to R.xml.orbit_widget_d5_info,
            PT1 to R.xml.orbit_widget_pt1_info,
            PT2 to R.xml.orbit_widget_pt2_info,
            PT3 to R.xml.orbit_widget_pt3_info,
            H1 to R.xml.orbit_widget_h1_info,
            H2 to R.xml.orbit_widget_h2_info,
            H4 to R.xml.orbit_widget_h4_info,
            H5 to R.xml.orbit_widget_h5_info,
            G2 to R.xml.orbit_widget_g2_info,
            G3 to R.xml.orbit_widget_g3_info,
            PC1 to R.xml.orbit_widget_pc1_info,
            PC3 to R.xml.orbit_widget_pc3_info,
        )

        private val byKey = entries.associateBy { it.key }
        private val byProvider = mutableMapOf<String, OrbitWidgetKind>()

        fun fromKey(key: String?): OrbitWidgetKind? = byKey[key?.lowercase()]

        fun withTemplate(template: OrbitWidgetTemplate): List<OrbitWidgetKind> =
            entries.filter { it.template == template }

        /** Resolves the kind for a provider component so the config activity works. */
        fun forProvider(context: Context, component: ComponentName?): OrbitWidgetKind? {
            if (component == null) return null
            val name = component.className
            byProvider[name]?.let { return it }
            val match = providerComponents.entries.firstOrNull { (className, _) ->
                name == className || name.endsWith(className.substringAfterLast('.'))
            }?.value
            if (match != null) byProvider[name] = match
            return match
        }

        val providerComponents: Map<String, OrbitWidgetKind> = mapOf(
            P4WidgetProvider::class.java.name to P4,
            Pd1WidgetProvider::class.java.name to PD1,
            Pd2WidgetProvider::class.java.name to PD2,
            Pd5WidgetProvider::class.java.name to PD5,
            Pd4WidgetProvider::class.java.name to PD4,
            N1WidgetProvider::class.java.name to N1,
            N2WidgetProvider::class.java.name to N2,
            N3WidgetProvider::class.java.name to N3,
            D1WidgetProvider::class.java.name to D1,
            D2WidgetProvider::class.java.name to D2,
            D5WidgetProvider::class.java.name to D5,
            Pt1WidgetProvider::class.java.name to PT1,
            Pt2WidgetProvider::class.java.name to PT2,
            Pt3WidgetProvider::class.java.name to PT3,
            H1WidgetProvider::class.java.name to H1,
            H2WidgetProvider::class.java.name to H2,
            H4WidgetProvider::class.java.name to H4,
            H5WidgetProvider::class.java.name to H5,
            G2WidgetProvider::class.java.name to G2,
            G3WidgetProvider::class.java.name to G3,
            Pc1WidgetProvider::class.java.name to PC1,
            Pc3WidgetProvider::class.java.name to PC3,
        )
    }
}

/** Colour themes shared by every widget. */
enum class OrbitWidgetThemeMode { SYSTEM, DARK, LIGHT }

data class OrbitWidgetPalette(
    val background: Int,
    val chip: Int,
    val action: Int,
    val primaryText: Int,
    val secondaryText: Int,
    val mutedText: Int,
    val border: Int,
) {
    companion object {
        val dark = OrbitWidgetPalette(
            background = 0xFF171A21.toInt(),
            chip = 0xFF242833.toInt(),
            action = 0xFF2A2F3B.toInt(),
            primaryText = 0xFFF1EEE7.toInt(),
            secondaryText = 0xFFD0CCDC.toInt(),
            mutedText = 0xFF8B8798.toInt(),
            border = 0xFF2C303B.toInt(),
        )
        val light = OrbitWidgetPalette(
            background = 0xFFF7F4EC.toInt(),
            chip = 0xFFFFFFFF.toInt(),
            action = 0xFFFFFFFF.toInt(),
            primaryText = 0xFF23252B.toInt(),
            secondaryText = 0xFF4A4C55.toInt(),
            mutedText = 0xFF8A8578.toInt(),
            border = 0xFFDED8CA.toInt(),
        )

        fun resolve(context: Context, mode: OrbitWidgetThemeMode): OrbitWidgetPalette {
            val night = when (mode) {
                OrbitWidgetThemeMode.DARK -> true
                OrbitWidgetThemeMode.LIGHT -> false
                OrbitWidgetThemeMode.SYSTEM ->
                    (context.resources.configuration.uiMode and
                        Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
            }
            return if (night) dark else light
        }

        fun modeFromId(value: String?): OrbitWidgetThemeMode = when (value) {
            "dark" -> OrbitWidgetThemeMode.DARK
            "light" -> OrbitWidgetThemeMode.LIGHT
            else -> OrbitWidgetThemeMode.SYSTEM
        }
    }
}
