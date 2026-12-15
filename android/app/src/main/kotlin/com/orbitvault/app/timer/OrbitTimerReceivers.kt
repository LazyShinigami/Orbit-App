package com.orbitvault.app.timer

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Handles every notification and widget action. All state transitions go
 * through [OrbitTimerEngine], then widgets and notifications are refreshed by
 * the engine commit path.
 */
class OrbitTimerActionReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_PAUSE = "com.orbitvault.app.timer.action.PAUSE"
        const val ACTION_RESUME = "com.orbitvault.app.timer.action.RESUME"
        const val ACTION_STOP = "com.orbitvault.app.timer.action.STOP"
        const val ACTION_RESET = "com.orbitvault.app.timer.action.RESET"
        const val ACTION_RESTART = "com.orbitvault.app.timer.action.RESTART"
        const val ACTION_PLUS_1 = "com.orbitvault.app.timer.action.PLUS_1"
        const val ACTION_MINUS_1 = "com.orbitvault.app.timer.action.MINUS_1"
        const val ACTION_PLUS_5 = "com.orbitvault.app.timer.action.PLUS_5"
        const val ACTION_MINUS_5 = "com.orbitvault.app.timer.action.MINUS_5"
        const val ACTION_DISMISS = "com.orbitvault.app.timer.action.DISMISS"
        const val ACTION_ADVANCE = "com.orbitvault.app.timer.action.ADVANCE"
        const val ACTION_SKIP = "com.orbitvault.app.timer.action.SKIP"
        const val ACTION_RESTART_STAGE = "com.orbitvault.app.timer.action.RESTART_STAGE"
        const val ACTION_START_PRESET = "com.orbitvault.app.timer.action.START_PRESET"
        const val ACTION_START_QUEUE = "com.orbitvault.app.timer.action.START_QUEUE"

        const val EXTRA_SESSION = "com.orbitvault.app.timer.extra.SESSION"
        const val EXTRA_PRESET = "com.orbitvault.app.timer.extra.PRESET"
        const val EXTRA_QUEUE = "com.orbitvault.app.timer.extra.QUEUE"
        const val EXTRA_WIDGET_ID = "com.orbitvault.app.timer.extra.WIDGET_ID"
        const val EXTRA_ROUTE = "com.orbitvault.app.extra.WIDGET_ROUTE"
        const val EXTRA_ROUTE_ARG = "com.orbitvault.app.extra.WIDGET_ROUTE_ARG"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val sessionId = intent.getStringExtra(EXTRA_SESSION) ?: ""
        val widgetId = intent.getIntExtra(EXTRA_WIDGET_ID, 0)
        when (intent.action) {
            ACTION_PAUSE -> OrbitTimerEngine.pause(context, sessionId)
            ACTION_RESUME -> OrbitTimerEngine.resume(context, sessionId)
            ACTION_STOP -> OrbitTimerEngine.stop(context, sessionId)
            ACTION_RESET -> OrbitTimerEngine.reset(context, sessionId)
            ACTION_RESTART -> OrbitTimerEngine.restart(context, sessionId)
            ACTION_DISMISS -> OrbitTimerEngine.dismiss(context, sessionId)
            ACTION_PLUS_1 -> OrbitTimerEngine.adjust(context, sessionId, 60)
            ACTION_MINUS_1 -> OrbitTimerEngine.adjust(context, sessionId, -60)
            ACTION_PLUS_5 -> OrbitTimerEngine.adjust(context, sessionId, 300)
            ACTION_MINUS_5 -> OrbitTimerEngine.adjust(context, sessionId, -300)
            ACTION_ADVANCE -> OrbitTimerEngine.advanceQueue(context, sessionId)
            ACTION_SKIP -> OrbitTimerEngine.skipStage(context, sessionId)
            ACTION_RESTART_STAGE -> OrbitTimerEngine.restartStage(context, sessionId)
            ACTION_START_PRESET -> {
                val presetId = intent.getStringExtra(EXTRA_PRESET) ?: ""
                OrbitTimerEngine.startPreset(context, presetId, widgetId)
            }
            ACTION_START_QUEUE -> {
                val queueId = intent.getStringExtra(EXTRA_QUEUE) ?: ""
                OrbitTimerEngine.startQueue(context, queueId, widgetId)
            }
        }
        OrbitTimerWidgets.updateAll(context)
    }
}

/** Alarm wake-up: reconciles completions and queue progression. */
class OrbitTimerAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED ||
            intent.action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            intent.action == Intent.ACTION_TIME_CHANGED ||
            intent.action == Intent.ACTION_TIMEZONE_CHANGED ||
            intent.action == "android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED"
        ) {
            OrbitTimerEngine.reconcile(context)
            OrbitTimerEngine.scheduleNext(context)
            OrbitTimerWidgets.updateAll(context)
        } else {
            OrbitTimerEngine.reconcile(context)
        }
    }
}

/** Restores timer schedules after reboot, package update or clock changes. */
class OrbitTimerBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        OrbitTimerEngine.reconcile(context)
        OrbitTimerEngine.scheduleNext(context)
        OrbitTimerWidgets.updateAll(context)
    }
}
