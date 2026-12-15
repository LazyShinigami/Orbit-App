package com.orbitvault.app.widgets

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import com.orbitvault.app.PedometerDataStore
import com.orbitvault.app.R

/**
 * Foreground execution while a walk is being tracked. It owns the only
 * continuously updating widgets (PD1 live steps and PD4 session timer) and is
 * stopped as soon as the walk ends.
 */
class OrbitLiveWidgetService : Service(), SensorEventListener {
    private val handler = Handler(Looper.getMainLooper())
    private var sensorManager: SensorManager? = null
    private var stepSensor: Sensor? = null
    private var lastNotificationTick = 0L

    private val ticker = object : Runnable {
        override fun run() {
            if (!OrbitWidgetStore.sessionActive(this@OrbitLiveWidgetService)) {
                stopSelfSafely()
                return
            }
            OrbitWidgetRenderer.updateService(this@OrbitLiveWidgetService, OrbitWidgetService.PEDOMETER)
            val now = System.currentTimeMillis()
            if (now - lastNotificationTick >= 5000L) {
                lastNotificationTick = now
                notifyForeground()
            }
            handler.postDelayed(this, 2000L)
        }
    }

    override fun onCreate() {
        super.onCreate()
        createChannel()
        sensorManager = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        stepSensor = sensorManager?.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null) {
            // START_STICKY restart: never invent a new walk, only resume one
            // that was already active.
            if (!OrbitWidgetStore.sessionActive(this)) {
                stopSelfSafely()
                return START_NOT_STICKY
            }
            startWalk()
            return START_STICKY
        }
        when (intent.action) {
            ACTION_STOP -> {
                // A stop request still arrives through startForegroundService on
                // modern Android, so post the required notification first.
                notifyForeground()
                stopWalk()
                return START_NOT_STICKY
            }
            else -> startWalk()
        }
        return START_STICKY
    }

    private fun startWalk() {
        if (!OrbitWidgetStore.sessionActive(this)) {
            OrbitWidgetStore.startSession(this)
        }
        notifyForeground()
        stepSensor?.let { sensor ->
            runCatching { sensorManager?.registerListener(this, sensor, SensorManager.SENSOR_DELAY_NORMAL) }
        }
        handler.removeCallbacks(ticker)
        handler.post(ticker)
        OrbitWidgetRenderer.updateService(this, OrbitWidgetService.PEDOMETER)
    }

    private fun stopWalk() {
        handler.removeCallbacks(ticker)
        runCatching { sensorManager?.unregisterListener(this) }
        OrbitWidgetStore.stopSession(this)
        stopSelfSafely()
    }

    private fun stopSelfSafely() {
        handler.removeCallbacks(ticker)
        runCatching { sensorManager?.unregisterListener(this) }
        runCatching { stopForeground(true) }
        stopSelf()
    }

    override fun onSensorChanged(event: SensorEvent?) {
        if (event?.sensor?.type != Sensor.TYPE_STEP_COUNTER || event.values.isEmpty()) return
        runCatching {
            PedometerDataStore.recordSensorCount(this, event.values[0].toLong())
        }
        OrbitWidgetRenderer.updateService(this, OrbitWidgetService.PEDOMETER)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    override fun onDestroy() {
        handler.removeCallbacks(ticker)
        runCatching { sensorManager?.unregisterListener(this) }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Walking session",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Keeps the pedometer widget timer and step count live during a walk."
            setShowBadge(false)
            enableVibration(false)
        }
        manager.createNotificationChannel(channel)
    }

    @Suppress("DEPRECATION")
    private fun notifyForeground() {
        val open = PendingIntent.getActivity(
            this,
            5201,
            OrbitWidgetIntents.mainActivityIntent(this, OrbitWidgetIntents.ROUTE_PEDOMETER),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val stop = PendingIntent.getService(
            this,
            5202,
            Intent(this, OrbitLiveWidgetService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val data = PedometerDataStore.snapshot(this)
        val minutes = OrbitWidgetStore.elapsedMillis(this) / 60000
        val notification: Notification = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Walk tracking")
            .setContentText("${data.steps} steps · $minutes min elapsed")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(open)
            .addAction(
                Notification.Action.Builder(
                    0,
                    "Stop",
                    stop,
                ).build(),
            )
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    companion object {
        private const val CHANNEL_ID = "orbit_walking_session"
        private const val NOTIFICATION_ID = 5210
        private const val ACTION_START = "com.orbitvault.app.widgets.LIVE_START"
        private const val ACTION_STOP = "com.orbitvault.app.widgets.LIVE_STOP"

        fun start(context: Context) {
            val intent = Intent(context, OrbitLiveWidgetService::class.java).setAction(ACTION_START)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                runCatching { context.startForegroundService(intent) }
            } else {
                runCatching { context.startService(intent) }
            }
        }

        fun stop(context: Context) {
            // Stop the session synchronously, then let the system tear down the
            // service. This avoids another background foreground-service start
            // just to stop a walk.
            if (OrbitWidgetStore.sessionActive(context)) {
                OrbitWidgetStore.stopSession(context)
            }
            runCatching { context.stopService(Intent(context, OrbitLiveWidgetService::class.java)) }
        }

        fun ensureRunning(context: Context) {
            if (!OrbitWidgetStore.sessionActive(context)) return
            start(context)
        }
    }
}
