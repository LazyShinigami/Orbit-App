package com.orbitvault.app.timer

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationCompat
import com.orbitvault.app.R
import org.json.JSONObject

/** Notification channels, ongoing controls and completion alerts for timers. */
object OrbitTimerNotifications {
    const val CHANNEL_ONGOING = "orbit_timer_running_v1"
    const val CHANNEL_ALERTS_PREFIX = "orbit_timer_alerts_v2_"
    const val GROUP_KEY = "com.orbitvault.app.timer.GROUP"
    private const val CHANNEL_SILENT_ALERTS = "orbit_timer_alerts_silent_v1"
    private const val PREFS = "orbit_timer_settings_v1"
    private const val KEY_ALARM_SOUND = "alarm_sound"
    private const val KEY_ALARM_LABEL = "alarm_sound_label"
    private const val SOUND_DEFAULT = "default"
    private const val SOUND_SILENT = "silent"
    private const val SUMMARY_ID = 8999
    private const val COMPLETION_BASE = 20000

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** The selected system alarm sound. A null result means the user chose silence. */
    fun selectedAlarmUri(context: Context): Uri? {
        val stored = prefs(context).getString(KEY_ALARM_SOUND, SOUND_DEFAULT)
        return when (stored) {
            null, SOUND_DEFAULT -> Settings.System.DEFAULT_ALARM_ALERT_URI
            SOUND_SILENT -> null
            else -> runCatching { Uri.parse(stored) }.getOrNull()
        }
    }

    fun selectedAlarmLabel(context: Context): String {
        val storedLabel = prefs(context).getString(KEY_ALARM_LABEL, null)
        if (!storedLabel.isNullOrBlank()) return storedLabel
        val uri = selectedAlarmUri(context) ?: return "Silent"
        return runCatching {
            RingtoneManager.getRingtone(context, uri)?.getTitle(context)
        }.getOrNull()?.takeIf { it.isNotBlank() } ?: "System alarm"
    }

    fun alarmSound(context: Context): Map<String, Any?> {
        val uri = selectedAlarmUri(context)
        return mapOf(
            "uri" to (uri?.toString() ?: SOUND_SILENT),
            "label" to selectedAlarmLabel(context),
            "silent" to (uri == null),
        )
    }

    /** Persists the picker result, then rebuilds the alert channel for the new sound. */
    fun saveAlarmSound(context: Context, uri: Uri?): Map<String, Any?> {
        val value = when {
            uri == null -> SOUND_SILENT
            uri == Settings.System.DEFAULT_ALARM_ALERT_URI -> SOUND_DEFAULT
            else -> uri.toString()
        }
        val label = if (uri == null) {
            "Silent"
        } else {
            runCatching {
                RingtoneManager.getRingtone(context, uri)?.getTitle(context)
            }.getOrNull()?.takeIf { it.isNotBlank() } ?: "Selected sound"
        }
        prefs(context).edit()
            .putString(KEY_ALARM_SOUND, value)
            .putString(KEY_ALARM_LABEL, label)
            .apply()
        ensureChannels(context)
        return mapOf(
            "uri" to (if (uri == null) SOUND_SILENT else uri.toString()),
            "label" to label,
            "silent" to (uri == null),
        )
    }

    private fun alertChannelId(context: Context): String {
        val stored = prefs(context).getString(KEY_ALARM_SOUND, SOUND_DEFAULT) ?: SOUND_DEFAULT
        return CHANNEL_ALERTS_PREFIX + Integer.toHexString(stored.hashCode())
    }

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
        val alertId = alertChannelId(context)
        if (manager.getNotificationChannel(alertId) == null) {
            val channel = NotificationChannel(
                alertId,
                "Timer alarms",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Alarm sound and vibration when a timer finishes"
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 280, 140, 280)
                val sound = selectedAlarmUri(context)
                if (sound != null) {
                    setSound(
                        sound,
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build(),
                    )
                }
            }
            manager.createNotificationChannel(channel)
        }
        if (manager.getNotificationChannel(CHANNEL_SILENT_ALERTS) == null) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_SILENT_ALERTS,
                    "Timer alerts without sound",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    description = "Vibration-only timer completion alerts"
                    enableVibration(true)
                    setSound(null, null)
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
        val remaining = OrbitTimerStore.remainingSeconds(context, session)
        val total = session.optInt("configuredSeconds", 1).coerceAtLeast(1)
        val progress =
            (((total - remaining).toDouble() / total) * 100).toInt().coerceIn(0, 100)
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
            .setContentTitle("Tempo")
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
        val channelId = if (sound) alertChannelId(context) else CHANNEL_SILENT_ALERTS
        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.drawable.orbit_timer_notification)
            .setContentTitle("${session.optString("name", "Timer")} finished")
            .setContentText(
                if (session.optString("queueId").isNotBlank()) {
                    "Stage complete · ${session.optString("queueName")}"
                } else {
                    "Your timer is ready."
                },
            )
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            // Never join the ongoing-timers group. Cancelling a group summary
            // also cancels its children, and the summary is removed as soon as
            // the last timer completes — which silenced this alert instantly.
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
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            // Pre-O builds have no notification channels, so attach the chosen
            // system alarm tone to the notification itself.
            if (sound) {
                builder.setSound(selectedAlarmUri(context))
            } else {
                builder.setSound(null)
            }
            builder.setDefaults(0)
        }
        runCatching {
            manager(context).notify(completionId(session.optInt("notifyId", 0)), builder.build())
        }
    }

    fun cancelCompletion(context: Context, notifyId: Int) {
        if (notifyId <= 0) return
        runCatching { manager(context).cancel(completionId(notifyId)) }
    }
}
