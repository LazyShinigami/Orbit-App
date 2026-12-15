package com.orbitvault.app

import android.content.Context
import org.json.JSONObject
import java.util.Calendar
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.max

data class PedometerSnapshot(
    val steps: Int,
    val distanceMeters: Double,
    val goal: Int,
    val tracking: Boolean,
    val healthConnected: Boolean,
    val lastHealthSyncMillis: Long,
    val stepsAvailable: Boolean,
    val distanceAvailable: Boolean,
    val screenTimeAvailable: Boolean,
    val screenTimeMillis: Long,
)

object PedometerDataStore {
    const val DEFAULT_GOAL = 10000
    const val STRIDE_LENGTH_METERS = 0.75
    private const val PREFS = "orbit_pedometer"
    private const val KEY_DATE = "date"
    private const val KEY_STEPS = "steps"
    private const val KEY_DISTANCE = "distance"
    private const val KEY_HEALTH_STEPS = "health_steps"
    private const val KEY_HEALTH_DISTANCE = "health_distance"
    private const val KEY_LAST_RAW = "last_raw"
    private const val KEY_TRACKING = "tracking"
    private const val KEY_GOAL = "goal"
    private const val KEY_HEALTH_CONNECTED = "health_connected"
    private const val KEY_HEALTH_SYNC = "health_sync"
    private const val KEY_STEPS_AVAILABLE = "steps_available"
    private const val KEY_DISTANCE_AVAILABLE = "distance_available"
    private const val KEY_SCREEN_DATE = "screen_date"
    private const val KEY_SCREEN_TIME = "screen_time"
    private const val KEY_SCREEN_AVAILABLE = "screen_available"
    private const val KEY_SETUP_SHOWN = "setup_shown"
    private const val HISTORY_PREFIX = "history_"

    fun snapshot(context: Context): PedometerSnapshot {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val isToday = prefs.getString(KEY_DATE, null) == today()
        val steps = if (isToday) prefs.getInt(KEY_STEPS, 0) else 0
        val distance = if (isToday) {
            max(
                prefs.getFloat(KEY_DISTANCE, 0f).toDouble(),
                steps * STRIDE_LENGTH_METERS,
            )
        } else {
            0.0
        }
        val stepsAvailable = isToday && prefs.getBoolean(KEY_STEPS_AVAILABLE, false)
        return PedometerSnapshot(
            steps = steps,
            distanceMeters = distance,
            goal = prefs.getInt(KEY_GOAL, DEFAULT_GOAL),
            tracking = prefs.getBoolean(KEY_TRACKING, false),
            healthConnected = isToday && prefs.getBoolean(KEY_HEALTH_CONNECTED, false),
            lastHealthSyncMillis = if (isToday) prefs.getLong(KEY_HEALTH_SYNC, 0L) else 0L,
            stepsAvailable = stepsAvailable,
            distanceAvailable = isToday &&
                (prefs.getBoolean(KEY_DISTANCE_AVAILABLE, false) || stepsAvailable),
            screenTimeAvailable = prefs.getString(KEY_SCREEN_DATE, null) == today() &&
                prefs.getBoolean(KEY_SCREEN_AVAILABLE, false),
            screenTimeMillis = if (prefs.getString(KEY_SCREEN_DATE, null) == today()) {
                prefs.getLong(KEY_SCREEN_TIME, 0L)
            } else {
                0L
            },
        )
    }

    fun snapshotMap(context: Context): Map<String, Any> {
        val data = snapshot(context)
        return mapOf(
            "steps" to data.steps,
            "distanceMeters" to data.distanceMeters,
            "goal" to data.goal,
            "tracking" to data.tracking,
            "healthConnected" to data.healthConnected,
            "lastHealthSyncMillis" to data.lastHealthSyncMillis,
            "stepsAvailable" to data.stepsAvailable,
            "distanceAvailable" to data.distanceAvailable,
            "screenTimeAvailable" to data.screenTimeAvailable,
            "screenTimeMillis" to data.screenTimeMillis,
        )
    }

    fun history(context: Context, requestedDays: Int = 7): List<Map<String, Any>> {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val current = snapshot(context)
        if (requestedDays < 0) {
            val formatter = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            val dates = (prefs.all.keys.asSequence()
                .filter { it.startsWith(HISTORY_PREFIX) }
                .map { it.removePrefix(HISTORY_PREFIX) } + today())
                .distinct()
                .sorted()
            return dates.mapNotNull { date ->
                val parsed = runCatching { formatter.parse(date) }.getOrNull()
                    ?: return@mapNotNull null
                val stored = prefs.getString(HISTORY_PREFIX + date, null)
                    ?.let { runCatching { JSONObject(it) }.getOrNull() }
                val isToday = date == today()
                val steps = stored?.optInt("steps") ?: if (isToday) current.steps else 0
                val distance = stored?.optDouble("distanceMeters")
                    ?: if (isToday) current.distanceMeters else 0.0
                val screenTime = stored?.optLong("screenTimeMillis")
                    ?: if (isToday) current.screenTimeMillis else 0L
                mapOf<String, Any>(
                    "date" to formatter.format(parsed),
                    "steps" to steps,
                    "distanceMeters" to distance,
                    "screenTimeMillis" to screenTime,
                    "stepsAvailable" to (stored?.optBoolean("stepsAvailable")
                        ?: (isToday && current.stepsAvailable)),
                    "distanceAvailable" to (stored?.optBoolean("distanceAvailable")
                        ?: (isToday && current.distanceAvailable)),
                    "screenTimeAvailable" to (stored?.optBoolean("screenTimeAvailable")
                        ?: (isToday && current.screenTimeAvailable)),
                )
            }.toList()
        }
        val days = requestedDays.coerceIn(7, 30)
        val calendar = Calendar.getInstance().apply {
            add(Calendar.DAY_OF_YEAR, 1 - days)
        }
        val formatter = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        return List(days) {
            val date = formatter.format(calendar.time)
            val stored = prefs.getString(HISTORY_PREFIX + date, null)
                ?.let { runCatching { JSONObject(it) }.getOrNull() }
            val isToday = date == today()
            val steps = stored?.optInt("steps") ?: if (isToday) current.steps else 0
            val distance = stored?.optDouble("distanceMeters")
                ?: if (isToday) current.distanceMeters else 0.0
            val screenTime = stored?.optLong("screenTimeMillis")
                ?: if (isToday) current.screenTimeMillis else 0L
            mapOf(
                "date" to date,
                "steps" to steps,
                "distanceMeters" to distance,
                "screenTimeMillis" to screenTime,
                "stepsAvailable" to (stored?.optBoolean("stepsAvailable")
                    ?: (isToday && current.stepsAvailable)),
                "distanceAvailable" to (stored?.optBoolean("distanceAvailable")
                    ?: (isToday && current.distanceAvailable)),
                "screenTimeAvailable" to (stored?.optBoolean("screenTimeAvailable")
                    ?: (isToday && current.screenTimeAvailable)),
            ).also { calendar.add(Calendar.DAY_OF_YEAR, 1) }
        }
    }

    private fun recordToday(context: Context) {
        val data = snapshot(context)
        val history = JSONObject()
            .put("steps", data.steps)
            .put("distanceMeters", data.distanceMeters)
            .put("screenTimeMillis", data.screenTimeMillis)
            .put("stepsAvailable", data.stepsAvailable)
            .put("distanceAvailable", data.distanceAvailable)
            .put("screenTimeAvailable", data.screenTimeAvailable)
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(HISTORY_PREFIX + today(), history.toString())
            .apply()
    }

    fun setTracking(context: Context, tracking: Boolean) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_TRACKING, tracking)
            .apply()
    }

    fun setGoal(context: Context, goal: Int) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putInt(KEY_GOAL, goal.coerceIn(1000, 100000))
            .apply()
    }

    fun setScreenTime(context: Context, screenTimeMillis: Long?) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_SCREEN_DATE, today())
            .putLong(KEY_SCREEN_TIME, screenTimeMillis ?: 0L)
            .putBoolean(KEY_SCREEN_AVAILABLE, screenTimeMillis != null)
            .apply()
        recordToday(context)
    }

    fun hasSetupBeenShown(context: Context): Boolean =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getBoolean(KEY_SETUP_SHOWN, false)

    fun markSetupShown(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_SETUP_SHOWN, true)
            .apply()
    }

    fun mergeHealthSummary(
        context: Context,
        healthSteps: Int?,
        healthDistanceMeters: Double?,
    ): PedometerSnapshot {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val isToday = prefs.getString(KEY_DATE, null) == today()
        val currentSteps = if (isToday) prefs.getInt(KEY_STEPS, 0) else 0
        val currentDistance = if (isToday) prefs.getFloat(KEY_DISTANCE, 0f).toDouble() else 0.0
        val healthStepsToday = max(
            if (isToday) prefs.getInt(KEY_HEALTH_STEPS, 0) else 0,
            healthSteps ?: 0,
        )
        val mergedSteps = max(currentSteps, healthStepsToday)
        val healthDistanceToday = max(
            if (isToday) prefs.getFloat(KEY_HEALTH_DISTANCE, 0f).toDouble() else 0.0,
            healthDistanceMeters ?: 0.0,
        )
        val mergedDistance = max(
            max(currentDistance, healthDistanceToday),
            mergedSteps * STRIDE_LENGTH_METERS,
        )
        val stepsAvailable = (isToday && prefs.getBoolean(KEY_STEPS_AVAILABLE, false)) ||
            healthSteps != null
        val editor = prefs.edit()
            .putString(KEY_DATE, today())
            .putInt(KEY_STEPS, mergedSteps)
            .putFloat(KEY_DISTANCE, mergedDistance.toFloat())
            .putBoolean(KEY_STEPS_AVAILABLE, stepsAvailable)
            .putBoolean(
                KEY_DISTANCE_AVAILABLE,
                (isToday && prefs.getBoolean(KEY_DISTANCE_AVAILABLE, false)) ||
                    healthDistanceMeters != null || stepsAvailable,
            )
            .putInt(KEY_HEALTH_STEPS, healthStepsToday)
            .putFloat(KEY_HEALTH_DISTANCE, healthDistanceToday.toFloat())
            .putBoolean(KEY_HEALTH_CONNECTED, true)
            .putLong(KEY_HEALTH_SYNC, System.currentTimeMillis())
        if (!isToday) editor.putLong(KEY_LAST_RAW, -1L)
        editor.apply()
        recordToday(context)
        return snapshot(context)
    }

    fun resetSensorBaseline(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putLong(KEY_LAST_RAW, -1L)
            .apply()
    }

    fun recordSensorCount(context: Context, rawStepsSinceBoot: Long): PedometerSnapshot {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val today = today()
        val isToday = prefs.getString(KEY_DATE, null) == today
        val currentSteps = if (isToday) prefs.getInt(KEY_STEPS, 0) else 0
        val previousRawSteps = if (isToday) prefs.getLong(KEY_LAST_RAW, -1L) else -1L
        val addedSteps = if (previousRawSteps >= 0L && rawStepsSinceBoot >= previousRawSteps) {
            (rawStepsSinceBoot - previousRawSteps).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
        } else {
            0
        }
        val healthSteps = if (isToday) prefs.getInt(KEY_HEALTH_STEPS, 0) else 0
        val steps = max(currentSteps + addedSteps, healthSteps)
        val healthDistance = if (isToday) {
            prefs.getFloat(KEY_HEALTH_DISTANCE, 0f).toDouble()
        } else {
            0.0
        }
        val distance = max(healthDistance, steps * STRIDE_LENGTH_METERS)
        prefs.edit()
            .putString(KEY_DATE, today)
            .putInt(KEY_STEPS, steps)
            .putFloat(KEY_DISTANCE, distance.toFloat())
            .putBoolean(KEY_STEPS_AVAILABLE, true)
            .putBoolean(KEY_DISTANCE_AVAILABLE, true)
            .putInt(KEY_HEALTH_STEPS, healthSteps)
            .putFloat(KEY_HEALTH_DISTANCE, healthDistance.toFloat())
            .putLong(KEY_LAST_RAW, rawStepsSinceBoot)
            .apply()
        recordToday(context)
        return snapshot(context)
    }

    private fun today(): String =
        SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
}
