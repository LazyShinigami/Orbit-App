package com.orbitvault.app.timer

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import com.orbitvault.app.R
import org.json.JSONObject

/** Notification channels, ongoing controls and completion alerts for timers. */
object OrbitTimerNotifications {
    const val CHANNEL_ONGOING = "orbit_timer_running_v1"
    const val CHANNEL_ALERTS = "orbit_timer_alerts_v1"
    const val GROUP_KEY = "com.orbitvault.app.timer.GROUP"
    private const val SUMMARY_ID = 8999
    private const val COMPLETION_BASE = 20000

    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_ONGOING) == null) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ONGOING,
                    "Running timers",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "Ongoing timer controls"
                    setShowBadge(false)
                },
            )
        }
        if (manager.getNotificationChannel(CHANNEL_ALERTS) == null) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ALERTS,
                    "Timer alerts",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    description = "Completion sounds and vibrations"
                    enableVibration(true)
                },
            )
        }
    }

    private fun manager(context: Context) =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun actionPending(
        context: Context,
        session: JSONObject,
        action: String,
        requestOffset: Int,
    ): PendingIntent {
        val intent = Intent(context, OrbitTimerActionReceiver::class.java).apply {
            this.action = action
            putExtra(OrbitTimerActionReceiver.EXTRA_SESSION, session.optString("id"))
        }
        val request = session.optInt("notifyId", 0) * 11 + requestOffset
        return PendingIntent.getBroadcast(
            context,
            request,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun openPending(context: Context, session: JSONObject): PendingIntent {
        val intent = Intent(context, Class.forName("com.orbitvault.app.MainActivity")).apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK)
            putExtra(OrbitTimerActionReceiver.EXTRA_ROUTE, "timerSession")
            putExtra(OrbitTimerActionReceiver.EXTRA_ROUTE_ARG, session.optString("id"))
            putExtra(OrbitTimerActionReceiver.EXTRA_SESSION, session.optString("id"))
        }
        return PendingIntent.getActivity(
            context,
            session.optInt("notifyId", 0) * 11 + 9,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun syncOngoing(context: Context, state: JSONObject) {
        ensureChannels(context)
        val sessions = OrbitTimerStore.sessions(state)
        var active = 0
        for (index in 0 until sessions.length()) {
            val session = sessions.optJSONObject(index) ?: continue
            val status = session.optString("state")
            if (status != OrbitTimerEngine.STATE_RUNNING &&
                status != OrbitTimerEngine.STATE_PAUSED
            ) {
                continue
            }
            active += 1
            postOngoing(context, session)
        }
        if (active > 0) {
            postSummary(context, active)
        } else {
            runCatching { manager(context).cancel(SUMMARY_ID) }
        }
    }

    private fun postOngoing(context: Context, session: JSONObject) {
        val running = session.optString("state") == OrbitTimerEngine.STATE_RUNNING
        val remaining = session.optInt("remainingSeconds", 0)
        val progress = (session.optDouble("progress", 0.0) * 100).toInt().coerceIn(0, 100)
        val builder = NotificationCompat.Builder(context, CHANNEL_ONGOING)
            .setSmallIcon(R.drawable.orbit_timer_notification)
            .setContentTitle(session.optString("name", "Timer"))
            .setContentText(
                if (running) "Running · ${OrbitTimerEngine.formatClock(remaining)} left"
                else "Paused · ${OrbitTimerEngine.formatClock(remaining)} left",
            )
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setGroup(GROUP_KEY)
            .setProgress(100, progress, false)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(openPending(context, session))
            .addAction(
                0,
                if (running) "Pause" else "Resume",
                actionPending(
                    context,
                    session,
                    if (running) OrbitTimerActionReceiver.ACTION_PAUSE
                    else OrbitTimerActionReceiver.ACTION_RESUME,
                    1,
                ),
            )
            .addAction(
                0,
                "+1 min",
                actionPending(context, session, OrbitTimerActionReceiver.ACTION_PLUS_1, 2),
            )
            .addAction(
                0,
                "+5 min",
                actionPending(context, session, OrbitTimerActionReceiver.ACTION_PLUS_5, 3),
            )
            .addAction(
                0,
                "Stop",
                actionPending(context, session, OrbitTimerActionReceiver.ACTION_STOP, 4),
            )
        if (running) {
            builder
                .setWhen(session.optLong("endAtWall", System.currentTimeMillis()))
                .setUsesChronometer(true)
                .setChronometerCountDown(true)
        } else {
            builder.setWhen(System.currentTimeMillis()).setUsesChronometer(false)
        }
        runCatching {
            manager(context).notify(session.optInt("notifyId", 0), builder.build())
        }
    }

    private fun postSummary(context: Context, active: Int) {
        val summary = NotificationCompat.Builder(context, CHANNEL_ONGOING)
            .setSmallIcon(R.drawable.orbit_timer_notification)
            .setContentTitle("Orbit Timer")
            .setContentText("$active timers in orbit")
            .setGroup(GROUP_KEY)
            .setGroupSummary(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setStyle(
                NotificationCompat.InboxStyle().setSummaryText("$active active"),
            )
            .build()
        runCatching { manager(context).notify(SUMMARY_ID, summary) }
    }

    fun cancelOngoing(context: Context, notifyId: Int) {
        if (notifyId <= 0) return
        runCatching { manager(context).cancel(notifyId) }
    }

    fun completionId(notifyId: Int): Int =
        COMPLETION_BASE + (notifyId % 8000)

    fun postCompletion(context: Context, session: JSONObject) {
        ensureChannels(context)
        val sound = session.optBoolean("sound", true)
        val vibrate = session.optBoolean("vibrate", true)
        val builder = NotificationCompat.Builder(context, CHANNEL_ALERTS)
            .setSmallIcon(R.drawable.orbit_timer_notification)
            .setContentTitle("${session.optString("name", "Timer")} finished")
            .setContentText(
                if (session.optString("queueId").isNotBlank()) {
                    "Stage complete · ${session.optString("queueName")}"
                } else {
                    "Your timer is ready."
                },
            )
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setGroup(GROUP_KEY)
            .setContentIntent(openPending(context, session))
            .addAction(
                0,
                "Dismiss",
                actionPending(context, session, OrbitTimerActionReceiver.ACTION_DISMISS, 5),
            )
            .addAction(
                0,
                "Restart",
                actionPending(context, session, OrbitTimerActionReceiver.ACTION_RESTART, 6),
            )
        if (!sound) builder.setSilent(true)
        if (vibrate) builder.setVibrate(longArrayOf(0, 280, 140, 280))
        runCatching {
            manager(context).notify(completionId(session.optInt("notifyId", 0)), builder.build())
        }
    }

    fun cancelCompletion(context: Context, notifyId: Int) {
        if (notifyId <= 0) return
        runCatching { manager(context).cancel(completionId(notifyId)) }
    }
}
