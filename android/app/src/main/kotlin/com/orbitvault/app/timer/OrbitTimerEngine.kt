package com.orbitvault.app.timer

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.ceil
import kotlin.math.min

/**
 * The single timer engine used by Flutter, notifications and widgets.
 *
 * All timing is timestamp based. A running session stores an end point in both
 * wall-clock and elapsed-realtime space; remaining time is always derived from
 * those anchors rather than from a decrementing counter, so process death,
 * screen-off and clock changes cannot drift the timer.
 */
object OrbitTimerEngine {
    const val STATE_RUNNING = "RUNNING"
    const val STATE_PAUSED = "PAUSED"
    const val STATE_COMPLETED = "COMPLETED"
    const val STATE_STOPPED = "STOPPED"

    private const val ALARM_REQUEST = 812300
    const val ALARM_ACTION = "com.orbitvault.app.timer.ALARM"

    private val lock = Any()

    // --- snapshot ------------------------------------------------------------

    fun snapshot(context: Context): JSONObject {
        reconcile(context)
        val state = OrbitTimerStore.read(context)
        val sessions = OrbitTimerStore.sessions(state)
        for (index in 0 until sessions.length()) {
            val session = sessions.optJSONObject(index) ?: continue
            session.put("remainingSeconds", OrbitTimerStore.remainingSeconds(context, session))
            session.put(
                "progress",
                OrbitTimerStore.progressFraction(context, session).toDouble(),
            )
        }
        return state
    }

    fun snapshotJson(context: Context): String = snapshot(context).toString()

    // --- lifecycle -----------------------------------------------------------

    /**
     * Completes any running session whose anchor has passed, exactly once. Safe
     * to call from alarms, boot, widgets and Flutter.
     */
    fun reconcile(context: Context): Boolean = synchronized(lock) {
        val state = OrbitTimerStore.read(context)
        val sessions = OrbitTimerStore.sessions(state)
        val ids = (0 until sessions.length()).mapNotNull { sessions.optJSONObject(it)?.optString("id") }
        var changed = false
        for (id in ids) {
            val session = OrbitTimerStore.find(sessions, id) ?: continue
            if (session.optString("state") != STATE_RUNNING) continue
            if (OrbitTimerStore.remainingSeconds(context, session) <= 0) {
                complete(context, state, session, "COMPLETED", forceAdvance = false)
                changed = true
            }
        }
        if (changed) {
            OrbitTimerStore.write(context, state)
        }
        OrbitTimerNotifications.syncOngoing(context, state)
        scheduleNext(context, state)
        if (changed) OrbitTimerWidgets.updateAll(context)
        changed
    }

    // --- starting sessions ---------------------------------------------------

    fun startPreset(context: Context, presetId: String, widgetId: Int = 0): JSONObject? =
        synchronized(lock) {
            val state = OrbitTimerStore.read(context)
            val preset = OrbitTimerStore.find(OrbitTimerStore.presets(state), presetId)
                ?: return null
            val session = JSONObject()
                .put("id", OrbitTimerStore.uid("session"))
                .put("presetId", preset.optString("id"))
                .put("queueId", "")
                .put("name", preset.optString("name", "Timer"))
                .put("emoji", preset.optString("emoji", "⏱"))
                .put("categoryId", preset.optString("categoryId"))
                .put("accent", preset.optInt("accent", 0xFFC7B8FF.toInt()))
                .put("configuredSeconds", preset.optInt("seconds", 60).coerceAtLeast(1))
                .put("state", STATE_RUNNING)
                .put("remainingSeconds", preset.optInt("seconds", 60).coerceAtLeast(1))
                .put("startedAtWall", OrbitTimerStore.nowWall())
                .put("completedAtWall", 0L)
                .put("notifyId", OrbitTimerStore.nextNotifyId(state))
                .put("instructions", preset.optString("description"))
                .put("sound", preset.optBoolean("sound", true))
                .put("vibrate", preset.optBoolean("vibrate", true))
                .put("widgetId", widgetId)
                .put("autoAdvance", false)
                .put("stageIndex", 0)
                .put("stageCount", 0)
                .put("queueName", "")
                .put("queueWaiting", false)
            anchorRunning(context, session, session.optInt("configuredSeconds", 60))
            OrbitTimerStore.sessions(state).put(session)
            commit(context, state)
            session
        }

    fun startQueue(context: Context, queueId: String, widgetId: Int = 0): JSONObject? =
        synchronized(lock) {
            val state = OrbitTimerStore.read(context)
            val queue = OrbitTimerStore.find(OrbitTimerStore.queues(state), queueId)
                ?: return null
            val stages = queue.optJSONArray("stages") ?: JSONArray()
            if (stages.length() == 0) return null
            val session = createQueueStage(context, state, queue, 0, widgetId)
            commit(context, state)
            session
        }

    private fun createQueueStage(
        context: Context,
        state: JSONObject,
        queue: JSONObject,
        index: Int,
        widgetId: Int = 0,
    ): JSONObject? {
        val stages = queue.optJSONArray("stages") ?: return null
        val stage = stages.optJSONObject(index) ?: return null
        val seconds = stage.optInt("seconds", 60).coerceAtLeast(1)
        val stageCount = stages.length()
        val session = JSONObject()
            .put("id", OrbitTimerStore.uid("session"))
            .put("presetId", "")
            .put("queueId", queue.optString("id"))
            .put("name", stage.optString("name", "Stage ${index + 1}"))
            .put("emoji", "⏱")
            .put("categoryId", "")
            .put("accent", queue.optInt("accent", 0xFFFFC58C.toInt()))
            .put("configuredSeconds", seconds)
            .put("state", STATE_RUNNING)
            .put("remainingSeconds", seconds)
            .put("startedAtWall", OrbitTimerStore.nowWall())
            .put("completedAtWall", 0L)
            .put("notifyId", OrbitTimerStore.nextNotifyId(state))
            .put("instructions", stage.optString("instructions"))
            .put("sound", true)
            .put("vibrate", true)
            .put("widgetId", widgetId)
            .put("autoAdvance", queue.optBoolean("autoAdvance", true))
            .put("stageIndex", index)
            .put("stageCount", stageCount)
            .put("queueName", queue.optString("name"))
            .put("queueWaiting", false)
        anchorRunning(context, session, seconds)
        OrbitTimerStore.sessions(state).put(session)
        return session
    }

    private fun anchorRunning(context: Context, session: JSONObject, seconds: Int) {
        val nowWall = OrbitTimerStore.nowWall()
        val nowElapsed = OrbitTimerStore.nowElapsed()
        session.put("state", STATE_RUNNING)
        session.put("remainingSeconds", seconds)
        session.put("endAtWall", nowWall + seconds * 1000L)
        session.put("endAtElapsed", nowElapsed + seconds * 1000L)
        session.put("bootCount", OrbitTimerStore.bootCount(context))
        session.put("pausedRemaining", 0)
    }

    // --- controls ------------------------------------------------------------

    fun pause(context: Context, sessionId: String): Boolean = withSession(context, sessionId) { session, _ ->
        if (session.optString("state") != STATE_RUNNING) return@withSession false
        val remaining = OrbitTimerStore.remainingSeconds(context, session)
        session.put("state", STATE_PAUSED)
        session.put("remainingSeconds", remaining)
        session.put("pausedRemaining", remaining)
        session.put("endAtWall", 0L)
        session.put("endAtElapsed", 0L)
        true
    }

    fun resume(context: Context, sessionId: String): Boolean = withSession(context, sessionId) { session, _ ->
        if (session.optString("state") != STATE_PAUSED) return@withSession false
        val remaining = session.optInt("remainingSeconds", session.optInt("configuredSeconds", 60))
            .coerceAtLeast(1)
        anchorRunning(context, session, remaining)
        true
    }

    fun stop(context: Context, sessionId: String): Boolean = withSession(context, sessionId) { session, state ->
        val current = session.optString("state")
        if (current == STATE_STOPPED) return@withSession false
        val remaining = OrbitTimerStore.remainingSeconds(context, session)
        session.put("state", STATE_STOPPED)
        session.put("remainingSeconds", remaining)
        session.put("endAtWall", 0L)
        session.put("endAtElapsed", 0L)
        session.put("completedAtWall", OrbitTimerStore.nowWall())
        OrbitTimerStore.addHistory(state, session, "STOPPED")
        cancelOngoing(context, session)
        true
    }

    fun reset(context: Context, sessionId: String): Boolean = withSession(context, sessionId) { session, _ ->
        session.put("state", STATE_PAUSED)
        session.put("remainingSeconds", session.optInt("configuredSeconds", 60))
        session.put("pausedRemaining", session.optInt("configuredSeconds", 60))
        session.put("endAtWall", 0L)
        session.put("endAtElapsed", 0L)
        session.put("completedAtWall", 0L)
        session.put("queueWaiting", false)
        cancelCompletion(context, session)
        true
    }

    fun restart(context: Context, sessionId: String): Boolean = withSession(context, sessionId) { session, _ ->
        session.put("completedAtWall", 0L)
        session.put("queueWaiting", false)
        cancelCompletion(context, session)
        anchorRunning(context, session, session.optInt("configuredSeconds", 60))
        true
    }

    fun adjust(context: Context, sessionId: String, deltaSeconds: Int): Boolean =
        withSession(context, sessionId) { session, state ->
            val current = session.optString("state")
            if (current != STATE_RUNNING && current != STATE_PAUSED) return@withSession false
            val remaining = OrbitTimerStore.remainingSeconds(context, session)
            val target = remaining + deltaSeconds
            if (target <= 0) {
                complete(context, state, session, "COMPLETED", forceAdvance = false)
                return@withSession true
            }
            session.put("remainingSeconds", target)
            if (current == STATE_RUNNING) {
                val nowElapsed = OrbitTimerStore.nowElapsed()
                val nowWall = OrbitTimerStore.nowWall()
                session.put("endAtElapsed", nowElapsed + target * 1000L)
                session.put("endAtWall", nowWall + target * 1000L)
                session.put("bootCount", OrbitTimerStore.bootCount(context))
            } else {
                session.put("pausedRemaining", target)
            }
            true
        }

    fun dismiss(context: Context, sessionId: String): Boolean = withSession(context, sessionId) { session, state ->
        val current = session.optString("state")
        if (current == STATE_RUNNING || current == STATE_PAUSED) return@withSession false
        OrbitTimerStore.removeById(OrbitTimerStore.sessions(state), sessionId)
        cancelOngoing(context, session)
        cancelCompletion(context, session)
        true
    }

    fun advanceQueue(context: Context, sessionId: String): JSONObject? = synchronized(lock) {
        val state = OrbitTimerStore.read(context)
        val sessions = OrbitTimerStore.sessions(state)
        val session = OrbitTimerStore.find(sessions, sessionId) ?: return null
        if (!session.optBoolean("queueWaiting", false)) return null
        val queue = OrbitTimerStore.find(
            OrbitTimerStore.queues(state),
            session.optString("queueId"),
        ) ?: return null
        val nextIndex = session.optInt("stageIndex", 0) + 1
        session.put("queueWaiting", false)
        val next = createQueueStage(context, state, queue, nextIndex, session.optInt("widgetId", 0))
        commit(context, state)
        next
    }

    fun skipStage(context: Context, sessionId: String): Boolean = withSession(context, sessionId) { session, state ->
        val current = session.optString("state")
        if (current == STATE_COMPLETED && session.optBoolean("queueWaiting", false)) {
            val queue = OrbitTimerStore.find(
                OrbitTimerStore.queues(state),
                session.optString("queueId"),
            ) ?: return@withSession false
            val nextIndex = session.optInt("stageIndex", 0) + 1
            session.put("queueWaiting", false)
            createQueueStage(context, state, queue, nextIndex, session.optInt("widgetId", 0))
            return@withSession true
        }
        if (current != STATE_RUNNING && current != STATE_PAUSED) return@withSession false
        complete(context, state, session, "SKIPPED", forceAdvance = true)
        true
    }

    fun restartStage(context: Context, sessionId: String): Boolean = withSession(context, sessionId) { session, _ ->
        if (session.optString("queueId").isBlank()) return@withSession false
        session.put("completedAtWall", 0L)
        session.put("queueWaiting", false)
        cancelCompletion(context, session)
        anchorRunning(context, session, session.optInt("configuredSeconds", 60))
        true
    }

    // --- completion ----------------------------------------------------------

    private fun complete(
        context: Context,
        state: JSONObject,
        session: JSONObject,
        status: String,
        forceAdvance: Boolean,
    ) {
        val current = session.optString("state")
        if (current != STATE_RUNNING && current != STATE_PAUSED) return
        session.put("state", STATE_COMPLETED)
        session.put("remainingSeconds", 0)
        session.put("pausedRemaining", 0)
        session.put("endAtWall", 0L)
        session.put("endAtElapsed", 0L)
        session.put("completedAtWall", OrbitTimerStore.nowWall())
        OrbitTimerStore.addHistory(state, session, status)

        val queueId = session.optString("queueId")
        if (queueId.isNotBlank()) {
            val queue = OrbitTimerStore.find(OrbitTimerStore.queues(state), queueId)
            val nextIndex = session.optInt("stageIndex", 0) + 1
            val stageCount = session.optInt("stageCount", 0)
            if (queue != null && nextIndex < stageCount) {
                val auto = session.optBoolean("autoAdvance", true) || forceAdvance
                if (auto) {
                    session.put("queueWaiting", false)
                    createQueueStage(context, state, queue, nextIndex, session.optInt("widgetId", 0))
                } else {
                    session.put("queueWaiting", true)
                }
            } else {
                session.put("queueWaiting", false)
            }
        }

        cancelOngoing(context, session)
        OrbitTimerNotifications.postCompletion(context, session)
    }

    // --- alarm scheduling ----------------------------------------------------

    fun scheduleNext(context: Context, state: JSONObject = OrbitTimerStore.read(context)) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val sessions = OrbitTimerStore.sessions(state)
        var earliestElapsed = Long.MAX_VALUE
        var earliestWall = Long.MAX_VALUE
        for (index in 0 until sessions.length()) {
            val session = sessions.optJSONObject(index) ?: continue
            if (session.optString("state") != STATE_RUNNING) continue
            val boot = OrbitTimerStore.bootCount(context)
            val elapsedEnd = session.optLong("endAtElapsed", 0L)
            val wallEnd = session.optLong("endAtWall", 0L)
            if (session.optInt("bootCount", -1) == boot && elapsedEnd > 0L) {
                earliestElapsed = min(earliestElapsed, elapsedEnd)
            } else if (wallEnd > 0L) {
                earliestWall = min(earliestWall, wallEnd)
            }
        }
        val pending = alarmPendingIntent(context)
        if (earliestElapsed == Long.MAX_VALUE && earliestWall == Long.MAX_VALUE) {
            alarmManager.cancel(pending)
            return
        }
        val triggerElapsed = earliestElapsed != Long.MAX_VALUE
        val trigger = if (triggerElapsed) earliestElapsed else earliestWall
        val type = if (triggerElapsed) AlarmManager.ELAPSED_REALTIME_WAKEUP else AlarmManager.RTC_WAKEUP
        val canExact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            alarmManager.canScheduleExactAlarms()
        runCatching {
            if (canExact) {
                alarmManager.setExactAndAllowWhileIdle(type, trigger, pending)
            } else {
                alarmManager.setAndAllowWhileIdle(type, trigger, pending)
            }
        }
    }

    private fun alarmPendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, OrbitTimerAlarmReceiver::class.java).setAction(ALARM_ACTION)
        return PendingIntent.getBroadcast(
            context,
            ALARM_REQUEST,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    // --- notifications -------------------------------------------------------

    private fun cancelOngoing(context: Context, session: JSONObject) {
        OrbitTimerNotifications.cancelOngoing(context, session.optInt("notifyId", 0))
    }

    private fun cancelCompletion(context: Context, session: JSONObject) {
        OrbitTimerNotifications.cancelCompletion(context, session.optInt("notifyId", 0))
    }

    // --- CRUD ----------------------------------------------------------------

    fun savePreset(context: Context, input: JSONObject): JSONObject = synchronized(lock) {
        val state = OrbitTimerStore.read(context)
        val presets = OrbitTimerStore.presets(state)
        val existing = OrbitTimerStore.find(presets, input.optString("id"))
        val stamp = OrbitTimerStore.nowWall()
        val preset = if (existing != null) JSONObject(existing.toString()) else JSONObject()
        preset.put("id", input.optString("id").ifBlank { OrbitTimerStore.uid("preset") })
        preset.put("name", input.optString("name", "Untitled timer").ifBlank { "Untitled timer" })
        preset.put("seconds", input.optInt("seconds", 300).coerceAtLeast(1))
        preset.put("description", input.optString("description"))
        preset.put("emoji", input.optString("emoji", "⏱").ifBlank { "⏱" })
        preset.put("categoryId", input.optString("categoryId", "c_custom"))
        preset.put("accent", input.optInt("accent", 0xFFC7B8FF.toInt()))
        preset.put("favourite", input.optBoolean("favourite", preset.optBoolean("favourite", false)))
        preset.put("sound", input.optBoolean("sound", preset.optBoolean("sound", true)))
        preset.put("vibrate", input.optBoolean("vibrate", preset.optBoolean("vibrate", true)))
        preset.put("createdAt", preset.optLong("createdAt", stamp))
        preset.put("updatedAt", stamp)
        OrbitTimerStore.replace(presets, preset)
        commit(context, state)
        preset
    }

    fun deletePreset(context: Context, presetId: String) {
        synchronized(lock) {
            val state = OrbitTimerStore.read(context)
            OrbitTimerStore.removeById(OrbitTimerStore.presets(state), presetId)
            commit(context, state)
        }
    }

    fun duplicatePreset(context: Context, presetId: String): JSONObject? = synchronized(lock) {
        val state = OrbitTimerStore.read(context)
        val source = OrbitTimerStore.find(OrbitTimerStore.presets(state), presetId) ?: return null
        val copy = JSONObject(source.toString())
            .put("id", OrbitTimerStore.uid("preset"))
            .put("name", source.optString("name") + " copy")
            .put("favourite", false)
            .put("createdAt", OrbitTimerStore.nowWall())
            .put("updatedAt", OrbitTimerStore.nowWall())
        OrbitTimerStore.presets(state).put(copy)
        commit(context, state)
        copy
    }

    fun saveCategory(context: Context, input: JSONObject): JSONObject = synchronized(lock) {
        val state = OrbitTimerStore.read(context)
        val categories = OrbitTimerStore.categories(state)
        val existing = OrbitTimerStore.find(categories, input.optString("id"))
        val category = if (existing != null) JSONObject(existing.toString()) else JSONObject()
        category.put("id", input.optString("id").ifBlank { OrbitTimerStore.uid("category") })
        category.put("name", input.optString("name", "Custom").ifBlank { "Custom" })
        category.put("accent", input.optInt("accent", 0xFFF2A5D2.toInt()))
        category.put("builtIn", category.optBoolean("builtIn", false))
        OrbitTimerStore.replace(categories, category)
        commit(context, state)
        category
    }

    fun deleteCategory(context: Context, categoryId: String) {
        synchronized(lock) {
            val state = OrbitTimerStore.read(context)
            val categories = OrbitTimerStore.categories(state)
            val category = OrbitTimerStore.find(categories, categoryId) ?: return
            if (category.optBoolean("builtIn", false)) return
            OrbitTimerStore.removeById(categories, categoryId)
            val presets = OrbitTimerStore.presets(state)
            for (index in 0 until presets.length()) {
                val preset = presets.optJSONObject(index) ?: continue
                if (preset.optString("categoryId") == categoryId) {
                    preset.put("categoryId", "c_custom")
                }
            }
            commit(context, state)
        }
    }

    fun saveQueue(context: Context, input: JSONObject): JSONObject = synchronized(lock) {
        val state = OrbitTimerStore.read(context)
        val queues = OrbitTimerStore.queues(state)
        val existing = OrbitTimerStore.find(queues, input.optString("id"))
        val stamp = OrbitTimerStore.nowWall()
        val queue = if (existing != null) JSONObject(existing.toString()) else JSONObject()
        queue.put("id", input.optString("id").ifBlank { OrbitTimerStore.uid("queue") })
        queue.put("name", input.optString("name", "New routine").ifBlank { "New routine" })
        queue.put("autoAdvance", input.optBoolean("autoAdvance", true))
        queue.put("favourite", input.optBoolean("favourite", false))
        queue.put("accent", input.optInt("accent", 0xFFFFC58C.toInt()))
        val stagesInput = input.optJSONArray("stages") ?: JSONArray()
        val stages = JSONArray()
        for (index in 0 until stagesInput.length()) {
            val stage = stagesInput.optJSONObject(index) ?: continue
            stages.put(
                JSONObject()
                    .put("id", stage.optString("id").ifBlank { OrbitTimerStore.uid("stage") })
                    .put("name", stage.optString("name", "Stage ${index + 1}"))
                    .put("seconds", stage.optInt("seconds", 60).coerceAtLeast(1))
                    .put("instructions", stage.optString("instructions")),
            )
        }
        queue.put("stages", stages)
        queue.put("createdAt", queue.optLong("createdAt", stamp))
        queue.put("updatedAt", stamp)
        OrbitTimerStore.replace(queues, queue)
        commit(context, state)
        queue
    }

    fun deleteQueue(context: Context, queueId: String) {
        synchronized(lock) {
            val state = OrbitTimerStore.read(context)
            OrbitTimerStore.removeById(OrbitTimerStore.queues(state), queueId)
            commit(context, state)
        }
    }

    fun duplicateQueue(context: Context, queueId: String): JSONObject? = synchronized(lock) {
        val state = OrbitTimerStore.read(context)
        val source = OrbitTimerStore.find(OrbitTimerStore.queues(state), queueId) ?: return null
        val copy = JSONObject(source.toString())
            .put("id", OrbitTimerStore.uid("queue"))
            .put("name", source.optString("name") + " copy")
            .put("favourite", false)
            .put("createdAt", OrbitTimerStore.nowWall())
            .put("updatedAt", OrbitTimerStore.nowWall())
        val stages = copy.optJSONArray("stages") ?: JSONArray()
        for (index in 0 until stages.length()) {
            stages.optJSONObject(index)?.put("id", OrbitTimerStore.uid("stage"))
        }
        OrbitTimerStore.queues(state).put(copy)
        commit(context, state)
        copy
    }

    fun clearHistory(context: Context) {
        synchronized(lock) {
            val state = OrbitTimerStore.read(context)
            state.put("history", JSONArray())
            commit(context, state)
        }
    }

    // --- widget configuration ------------------------------------------------

    fun setWidgetConfig(context: Context, widgetId: Int, config: JSONObject) {
        synchronized(lock) {
            val state = OrbitTimerStore.read(context)
            OrbitTimerStore.saveWidgetConfig(state, widgetId, config)
            OrbitTimerStore.write(context, state)
            OrbitTimerWidgets.updateWidget(context, widgetId)
        }
    }

    fun deleteWidgetConfig(context: Context, widgetId: Int) {
        synchronized(lock) {
            val state = OrbitTimerStore.read(context)
            OrbitTimerStore.removeWidgetConfig(state, widgetId)
            OrbitTimerStore.write(context, state)
        }
    }

    fun widgetConfig(context: Context, widgetId: Int): JSONObject {
        val state = OrbitTimerStore.read(context)
        return OrbitTimerStore.widgetConfig(state, widgetId)
    }

    // --- helpers -------------------------------------------------------------

    private fun withSession(
        context: Context,
        sessionId: String,
        block: (JSONObject, JSONObject) -> Boolean,
    ): Boolean = synchronized(lock) {
        val state = OrbitTimerStore.read(context)
        val session = OrbitTimerStore.find(OrbitTimerStore.sessions(state), sessionId)
            ?: return false
        if (!block(session, state)) return false
        commit(context, state)
        true
    }

    private fun commit(context: Context, state: JSONObject) {
        OrbitTimerStore.write(context, state)
        OrbitTimerNotifications.syncOngoing(context, state)
        scheduleNext(context, state)
        OrbitTimerWidgets.updateAll(context)
    }

    fun formatClock(seconds: Int): String {
        val safe = seconds.coerceAtLeast(0)
        val h = safe / 3600
        val m = (safe % 3600) / 60
        val s = safe % 60
        return if (h > 0) String.format("%d:%02d:%02d", h, m, s)
        else String.format("%02d:%02d", m, s)
    }
}
