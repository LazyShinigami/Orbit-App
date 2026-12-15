package com.orbitvault.app.timer

import android.content.Context
import android.content.Intent
import android.os.SystemClock
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/**
 * Single native persistence layer for Orbit Timer.
 *
 * Every preset, category, queue, live session and history entry lives in one
 * JSON document in private SharedPreferences. The document is replaced
 * atomically on each write so widgets, notifications and Flutter always read a
 * consistent snapshot. Flutter never owns a countdown; it only renders values
 * computed from these timestamps.
 */
object OrbitTimerStore {
    const val ACTION_CHANGED = "com.orbitvault.app.timer.CHANGED"

    private const val PREFS = "orbit_timer_v1"
    private const val KEY_STATE = "state"
    private const val SCHEMA_VERSION = 1
    private const val MAX_HISTORY = 250

    private val lock = Any()

    fun preferences(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun uid(prefix: String): String =
        prefix + "_" + UUID.randomUUID().toString().replace("-", "").take(12)

    fun nowWall(): Long = System.currentTimeMillis()

    fun nowElapsed(): Long = SystemClock.elapsedRealtime()

    fun bootCount(context: Context): Int = runCatching {
        android.provider.Settings.Global.getInt(
            context.contentResolver,
            android.provider.Settings.Global.BOOT_COUNT,
            0,
        )
    }.getOrDefault(0)

    fun read(context: Context): JSONObject = synchronized(lock) {
        val raw = preferences(context).getString(KEY_STATE, null)
        if (raw.isNullOrBlank()) {
            val seeded = seedState()
            preferences(context).edit().putString(KEY_STATE, seeded.toString()).commit()
            seeded
        } else {
            runCatching { JSONObject(raw) }.getOrElse { seedState() }
        }
    }

    fun write(context: Context, state: JSONObject): JSONObject = synchronized(lock) {
        val history = state.optJSONArray("history") ?: JSONArray()
        while (history.length() > MAX_HISTORY) history.remove(history.length() - 1)
        preferences(context)
            .edit()
            .putString(KEY_STATE, state.toString())
            .commit()
        notifyChanged(context)
        state
    }

    fun notifyChanged(context: Context) {
        val intent = Intent(ACTION_CHANGED).setPackage(context.packageName)
        context.sendBroadcast(intent)
    }

    fun readOnlySnapshot(context: Context): JSONObject =
        JSONObject(read(context).toString())

    // --- typed accessors -----------------------------------------------------

    fun categories(state: JSONObject): JSONArray =
        state.optJSONArray("categories") ?: JSONArray().also { state.put("categories", it) }

    fun presets(state: JSONObject): JSONArray =
        state.optJSONArray("presets") ?: JSONArray().also { state.put("presets", it) }

    fun queues(state: JSONObject): JSONArray =
        state.optJSONArray("queues") ?: JSONArray().also { state.put("queues", it) }

    fun sessions(state: JSONObject): JSONArray =
        state.optJSONArray("sessions") ?: JSONArray().also { state.put("sessions", it) }

    fun history(state: JSONObject): JSONArray =
        state.optJSONArray("history") ?: JSONArray().also { state.put("history", it) }

    fun widgets(state: JSONObject): JSONObject =
        state.optJSONObject("widgets") ?: JSONObject().also { state.put("widgets", it) }

    fun find(array: JSONArray, id: String): JSONObject? {
        if (id.isBlank()) return null
        for (index in 0 until array.length()) {
            val item = array.optJSONObject(index) ?: continue
            if (item.optString("id") == id) return item
        }
        return null
    }

    fun indexOf(array: JSONArray, id: String): Int {
        for (index in 0 until array.length()) {
            if (array.optJSONObject(index)?.optString("id") == id) return index
        }
        return -1
    }

    fun removeById(array: JSONArray, id: String): Boolean {
        val index = indexOf(array, id)
        if (index < 0) return false
        array.remove(index)
        return true
    }

    fun replace(array: JSONArray, item: JSONObject) {
        val index = indexOf(array, item.optString("id"))
        if (index >= 0) array.put(index, item) else array.put(item)
    }

    fun nextNotifyId(state: JSONObject): Int {
        val value = state.optInt("nextNotifyId", 9100)
        state.put("nextNotifyId", value + 1)
        return value
    }

    fun widgetConfig(state: JSONObject, widgetId: Int): JSONObject =
        widgets(state).optJSONObject(widgetId.toString()) ?: JSONObject()

    fun saveWidgetConfig(state: JSONObject, widgetId: Int, config: JSONObject) {
        widgets(state).put(widgetId.toString(), config)
    }

    fun removeWidgetConfig(state: JSONObject, widgetId: Int) {
        widgets(state).remove(widgetId.toString())
    }

    // --- remaining time ------------------------------------------------------

    /**
     * Remaining seconds for a session. Running sessions prefer elapsed-realtime
     * because it is immune to wall-clock changes; after a reboot (boot count
     * differs) the persisted wall clock end is used instead.
     */
    fun remainingSeconds(context: Context, session: JSONObject): Int {
        val state = session.optString("state", "PAUSED")
        if (state != OrbitTimerEngine.STATE_RUNNING) {
            return session.optInt("remainingSeconds", session.optInt("configuredSeconds", 0))
                .coerceAtLeast(0)
        }
        val boot = bootCount(context)
        val savedBoot = session.optInt("bootCount", -1)
        val elapsedEnd = session.optLong("endAtElapsed", 0L)
        val wallEnd = session.optLong("endAtWall", 0L)
        val remainingMs = when {
            savedBoot == boot && elapsedEnd > 0L -> elapsedEnd - nowElapsed()
            wallEnd > 0L -> wallEnd - nowWall()
            else -> session.optLong("remainingSeconds", 0L) * 1000L
        }
        return if (remainingMs <= 0L) 0 else ((remainingMs + 999L) / 1000L).toInt()
    }

    fun progressFraction(context: Context, session: JSONObject): Float {
        val configured = session.optInt("configuredSeconds", 0).coerceAtLeast(1)
        val remaining = remainingSeconds(context, session)
        return ((configured - remaining).toFloat() / configured).coerceIn(0f, 1f)
    }

    fun addHistory(state: JSONObject, source: JSONObject, status: String) {
        val entry = JSONObject(source.toString())
        entry.put("status", status)
        entry.put("archivedId", uid("history"))
        entry.put("endedAtWall", nowWall())
        history(state).put(0, entry)
    }

    // --- seeding -------------------------------------------------------------

    private fun seedState(): JSONObject {
        val categories = JSONArray()
        fun category(id: String, name: String, accent: Int) {
            categories.put(
                JSONObject()
                    .put("id", id)
                    .put("name", name)
                    .put("accent", accent)
                    .put("builtIn", true),
            )
        }
        category("c_cooking", "Cooking", 0xFFFFC58C.toInt())
        category("c_drinks", "Coffee & Tea", 0xFF80E4D6.toInt())
        category("c_focus", "Focus", 0xFFC7B8FF.toInt())
        category("c_fitness", "Fitness", 0xFF9EE3A2.toInt())
        category("c_custom", "Custom", 0xFFF2A5D2.toInt())

        val presets = JSONArray()
        fun preset(
            id: String,
            name: String,
            seconds: Int,
            emoji: String,
            categoryId: String,
            accent: Int,
            description: String,
            favourite: Boolean,
        ) {
            val stamp = nowWall()
            presets.put(
                JSONObject()
                    .put("id", id)
                    .put("name", name)
                    .put("seconds", seconds)
                    .put("description", description)
                    .put("emoji", emoji)
                    .put("categoryId", categoryId)
                    .put("accent", accent)
                    .put("favourite", favourite)
                    .put("sound", true)
                    .put("vibrate", true)
                    .put("createdAt", stamp)
                    .put("updatedAt", stamp),
            )
        }
        preset("p_eggs", "Soft Boiled Eggs", 360, "🥚", "c_cooking", 0xFFFFC58C.toInt(), "Six minutes for a jammy yolk.", true)
        preset("p_coffee", "Coffee Brewing", 240, "☕", "c_drinks", 0xFF80E4D6.toInt(), "A four-minute pour-over.", true)
        preset("p_chicken", "Grilled Chicken", 1500, "🍗", "c_cooking", 0xFFFFC58C.toInt(), "Rest for five minutes before serving.", false)
        preset("p_tea", "Tea Brewing", 180, "🍵", "c_drinks", 0xFF80E4D6.toInt(), "Three minutes, lightly steeped.", true)
        preset("p_pomodoro", "Pomodoro", 1500, "🎯", "c_focus", 0xFFC7B8FF.toInt(), "One focused block. Then a real break.", true)

        val stages = JSONArray()
            .put(JSONObject().put("id", uid("stage")).put("name", "Preheat oven").put("seconds", 600).put("instructions", "Heat to 200°C."))
            .put(JSONObject().put("id", uid("stage")).put("name", "Cook chicken").put("seconds", 1500).put("instructions", "Turn halfway through."))
            .put(JSONObject().put("id", uid("stage")).put("name", "Rest chicken").put("seconds", 300).put("instructions", "Cover loosely."))
        val queues = JSONArray().put(
            JSONObject()
                .put("id", "q_roast")
                .put("name", "Sunday Roast")
                .put("autoAdvance", true)
                .put("favourite", true)
                .put("accent", 0xFFFFC58C.toInt())
                .put("stages", stages)
                .put("createdAt", nowWall())
                .put("updatedAt", nowWall()),
        )

        return JSONObject()
            .put("version", SCHEMA_VERSION)
            .put("ownerUid", "")
            .put("nextNotifyId", 9100)
            .put("categories", categories)
            .put("presets", presets)
            .put("queues", queues)
            .put("sessions", JSONArray())
            .put("history", JSONArray())
            .put("widgets", JSONObject())
    }

    /** Clears timer data when a different account signs in. */
    fun prepareForUser(context: Context, uid: String): Boolean = synchronized(lock) {
        if (uid.isBlank()) return false
        val state = read(context)
        val current = state.optString("ownerUid", "")
        if (current == uid) return false
        val fresh = seedState().put("ownerUid", uid)
        // Keep widget visual configuration because it is not account data.
        fresh.put("widgets", widgets(state))
        write(context, fresh)
        true
    }
}
