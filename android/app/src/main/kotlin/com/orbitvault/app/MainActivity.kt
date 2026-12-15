package com.orbitvault.app

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Matrix
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import android.view.autofill.AutofillManager
import androidx.core.content.ContextCompat
import com.google.firebase.auth.FirebaseAuth
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.AuthorizationResult
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.Scope
import com.orbitvault.app.autofill.OrbitVaultAutofillService
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.UnknownHostException
import java.net.URL
import java.security.MessageDigest
import org.json.JSONArray
import org.json.JSONObject
import com.orbitvault.app.widgets.OrbitWidgetKind
import com.orbitvault.app.widgets.OrbitWidgetRenderer
import com.orbitvault.app.widgets.OrbitWidgetService
import com.orbitvault.app.widgets.OrbitWidgetStore
import com.orbitvault.app.widgets.OrbitLiveWidgetService
import com.orbitvault.app.timer.OrbitTimerEngine
import com.orbitvault.app.timer.OrbitTimerNotifications
import com.orbitvault.app.timer.OrbitTimerStore
import com.orbitvault.app.timer.OrbitTimerWidgets
import com.orbitvault.app.wallet.WalletWidgets
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity(), SensorEventListener {
    private val autofillChannel = "com.orbitvault.app/autofill"
    private val widgetChannel = "com.orbitvault.app/widget"
    private val pedometerWidgetChannel = "com.orbitvault.app/pedometer/widget"
    private val pedometerUpdatesChannel = "com.orbitvault.app/pedometer/updates"
    private val pedometerMethodChannel = "com.orbitvault.app/pedometer"
    private val audioMethodChannel = "com.orbitvault.app/audio"
    private val notesWidgetChannel = "com.orbitvault.app/notes/widget"
    private val notesWidgetMethodChannel = "com.orbitvault.app/notes/widget-data"
    private val dayPlannerWidgetChannel = "com.orbitvault.app/day-planner/widget"
    private val dayPlannerWidgetMethodChannel = "com.orbitvault.app/day-planner/widget-data"
    private val pulseWidgetChannel = "com.orbitvault.app/orbit-pulse/widget"
    private val pulseWidgetMethodChannel = "com.orbitvault.app/orbit-pulse/widget-data"
    private val orbitWidgetsChannel = "com.orbitvault.app/orbit-widgets"
    private val orbitWidgetsEventsChannel = "com.orbitvault.app/orbit-widgets/events"
    private val walletWidgetsChannel = "com.orbitvault.app/wallet-widgets"
    private val timerChannel = "com.orbitvault.app/timer"
    private val timerEventsChannel = "com.orbitvault.app/timer/events"
    private val backupToolkitChannel = "com.orbitvault.app/backup-toolkit"
    private val updatesChannel = "com.orbitvault.app/updates"
    private val cameraPermissionChannel = "com.orbitvault.app/camera-permission"
    private val nativeCameraChannel = "com.orbitvault.app/native-camera"
    private val mediaThumbnailChannel = "com.orbitvault.app/media-thumbnail"
    private var widgetEventSink: EventChannel.EventSink? = null
    private var pedometerWidgetEventSink: EventChannel.EventSink? = null
    private var pedometerUpdatesEventSink: EventChannel.EventSink? = null
    private var notesWidgetEventSink: EventChannel.EventSink? = null
    private var dayPlannerWidgetEventSink: EventChannel.EventSink? = null
    private var dayPlannerChangeReceiver: BroadcastReceiver? = null
    private var pulseWidgetEventSink: EventChannel.EventSink? = null
    private var pulseChangeReceiver: BroadcastReceiver? = null
    private var orbitWidgetsEventSink: EventChannel.EventSink? = null
    private var orbitWidgetsChangeReceiver: BroadcastReceiver? = null
    private var timerEventSink: EventChannel.EventSink? = null
    private var timerChangeReceiver: BroadcastReceiver? = null
    private var pendingTimerNotificationResult: MethodChannel.Result? = null
    private var pendingAlarmSoundResult: MethodChannel.Result? = null
    private var pendingOrbitWidgetRoute: String? = null
    private var pendingOrbitWidgetRouteArg: String? = null
    private var pendingWidgetAction = false
    private var pendingPedometerAction = false
    private var pendingDayPlannerAction = false
    private var pendingPulseAction = false
    private var pendingWidgetNoteId: String? = null
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingCameraPermissionResult: MethodChannel.Result? = null
    private var pendingMediaPermissionResult: MethodChannel.Result? = null
    private var pendingGeoMediaPermissionResult: MethodChannel.Result? = null
    private var pendingAudioStartResult: MethodChannel.Result? = null
    private var audioRecorder: MediaRecorder? = null
    private var audioRecordingFile: File? = null
    private var audioPlayer: MediaPlayer? = null
    private var audioPlaybackFile: File? = null
    private var pendingBackupFolderResult: MethodChannel.Result? = null
    private var pendingBackupFolderKind: String? = null
    private var pendingDriveAuthorizationResult: MethodChannel.Result? = null
    private var pendingDrivePickerMode = false
    private var liveTracking = false

    private val sensorManager: SensorManager
        get() = getSystemService(SENSOR_SERVICE) as SensorManager

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pendingWidgetAction = pendingWidgetAction || isWidgetAddIntent(intent)
        pendingPedometerAction = pendingPedometerAction || isWidgetPedometerIntent(intent)
        pendingDayPlannerAction = pendingDayPlannerAction || isWidgetDayPlannerIntent(intent)
        pendingPulseAction = pendingPulseAction || isWidgetPulseIntent(intent)
        pendingWidgetNoteId = pendingWidgetNoteId ?: intent?.getStringExtra(EXTRA_OPEN_NOTE_ID_FROM_WIDGET)
        intent?.getStringExtra(EXTRA_WIDGET_ROUTE)?.let { route ->
            pendingOrbitWidgetRoute = route
            pendingOrbitWidgetRouteArg = intent?.getStringExtra(EXTRA_WIDGET_ROUTE_ARG)
        }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, widgetChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    widgetEventSink = events
                    if (pendingWidgetAction) {
                        events?.success("addPassword")
                        pendingWidgetAction = false
                    }
                }

                override fun onCancel(arguments: Any?) {
                    widgetEventSink = null
                }
            })
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, pedometerWidgetChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    pedometerWidgetEventSink = events
                    if (pendingPedometerAction) {
                        events?.success("openPedometer")
                        pendingPedometerAction = false
                    }
                }

                override fun onCancel(arguments: Any?) {
                    pedometerWidgetEventSink = null
                }
            })
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, dayPlannerWidgetChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    dayPlannerWidgetEventSink = events
                    if (pendingDayPlannerAction) {
                        events?.success("openDayPlanner")
                        pendingDayPlannerAction = false
                    }
                }

                override fun onCancel(arguments: Any?) {
                    dayPlannerWidgetEventSink = null
                }
            })
        if (dayPlannerChangeReceiver == null) {
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(context: Context?, intent: Intent?) {
                    if (intent?.action == DayPlannerWidgetProvider.ACTION_CHANGED) {
                        dayPlannerWidgetEventSink?.success("changed")
                    }
                }
            }
            val filter = IntentFilter(DayPlannerWidgetProvider.ACTION_CHANGED)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(receiver, filter)
            }
            dayPlannerChangeReceiver = receiver
        }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, pulseWidgetChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    pulseWidgetEventSink = events
                    if (pendingPulseAction) {
                        events?.success("openOrbitPulse")
                        pendingPulseAction = false
                    }
                }

                override fun onCancel(arguments: Any?) {
                    pulseWidgetEventSink = null
                }
            })
        if (pulseChangeReceiver == null) {
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(context: Context?, intent: Intent?) {
                    if (intent?.action == OrbitPulseWidgetProvider.ACTION_CHANGED) {
                        pulseWidgetEventSink?.success("changed")
                    }
                }
            }
            val filter = IntentFilter(OrbitPulseWidgetProvider.ACTION_CHANGED)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(receiver, filter)
            }
            pulseChangeReceiver = receiver
        }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, notesWidgetChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    notesWidgetEventSink = events
                    pendingWidgetNoteId?.let {
                        events?.success(it)
                        pendingWidgetNoteId = null
                    }
                }

                override fun onCancel(arguments: Any?) {
                    notesWidgetEventSink = null
                }
            })
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, notesWidgetMethodChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "updateCatalog" -> {
                        @Suppress("UNCHECKED_CAST")
                        val notes = call.arguments as? List<Map<String, String>> ?: emptyList()
                        NoteWidgetProvider.updateCatalog(this, notes)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, dayPlannerWidgetMethodChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "updateDay" -> {
                        val date = call.argument<String>("date")
                        val intention = call.argument<String>("intention") ?: ""
                        val tasks = call.argument<List<Map<String, Any?>>>("tasks") ?: emptyList()
                        if (date.isNullOrBlank()) {
                            result.error("planner_date_missing", "The planner date is missing.", null)
                        } else {
                            DayPlannerWidgetProvider.updateDay(this, date, intention, tasks)
                            result.success(null)
                        }
                    }
                    "getPendingChanges" ->
                        result.success(DayPlannerWidgetProvider.getPendingChanges(this))
                    "prepareForUser" -> {
                        val uid = call.argument<String>("uid") ?: ""
                        result.success(DayPlannerWidgetProvider.prepareForUser(this, uid))
                    }
                    "clear" -> {
                        DayPlannerWidgetProvider.clear(this)
                        result.success(null)
                    }
                    "refresh" -> {
                        DayPlannerWidgetProvider.updateAll(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, pulseWidgetMethodChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "updateToday" -> {
                        val date = call.argument<String>("date")
                        if (date.isNullOrBlank()) {
                            result.error("pulse_date_missing", "The Pulse date is missing.", null)
                        } else {
                            @Suppress("UNCHECKED_CAST")
                            val habits = call.argument<List<Map<String, Any?>>>("habits")
                                ?: emptyList()
                            OrbitPulseWidgetProvider.updateToday(
                                this,
                                date,
                                habits,
                                call.argument<Int>("done") ?: 0,
                                call.argument<Int>("partial") ?: 0,
                                call.argument<Int>("total") ?: 0,
                                call.argument<Int>("streak") ?: 0,
                                call.argument<String>("goal") ?: "",
                            )
                            result.success(null)
                        }
                    }
                    "getPendingChanges" ->
                        result.success(OrbitPulseWidgetProvider.getPendingChanges(this))
                    "prepareForUser" -> {
                        val uid = call.argument<String>("uid") ?: ""
                        result.success(OrbitPulseWidgetProvider.prepareForUser(this, uid))
                    }
                    "clear" -> {
                        OrbitPulseWidgetProvider.clear(this)
                        result.success(null)
                    }
                    "refresh" -> {
                        OrbitPulseWidgetProvider.updateAll(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // Unified bridge for the 22 Orbit widgets. Flutter pushes one snapshot
        // per service and consumes the mutation queue from here.
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, orbitWidgetsEventsChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    orbitWidgetsEventSink = events
                    pendingOrbitWidgetRoute?.let { route ->
                        events?.success(
                            mapOf(
                                "action" to route,
                                "argument" to pendingOrbitWidgetRouteArg,
                            ),
                        )
                        pendingOrbitWidgetRoute = null
                        pendingOrbitWidgetRouteArg = null
                    }
                }

                override fun onCancel(arguments: Any?) {
                    orbitWidgetsEventSink = null
                }
            })
        if (orbitWidgetsChangeReceiver == null) {
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(context: Context?, intent: Intent?) {
                    if (intent?.action != OrbitWidgetStore.ACTION_CHANGED) return
                    val service = intent.getStringExtra(OrbitWidgetStore.EXTRA_SERVICE) ?: ""
                    orbitWidgetsEventSink?.success(
                        mapOf("action" to "changed", "service" to service),
                    )
                }
            }
            val filter = IntentFilter(OrbitWidgetStore.ACTION_CHANGED)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(receiver, filter)
            }
            orbitWidgetsChangeReceiver = receiver
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, orbitWidgetsChannel)
            .setMethodCallHandler { call, result ->                when (call.method) {
                    "prepareForUser" -> {
                        val uid = call.argument<String>("uid") ?: ""
                        val changed = OrbitWidgetStore.prepareForUser(this, uid)
                        if (changed) OrbitWidgetRenderer.updateAll(this)
                        result.success(changed)
                    }
                    "updateSnapshot" -> {
                        val serviceKey = call.argument<String>("service") ?: ""
                        val json = call.argument<String>("json") ?: "{}"
                        val service = OrbitWidgetService.entries.firstOrNull { it.key == serviceKey }
                        if (service == null) {
                            result.error("unknown_service", "Unknown Orbit widget service.", null)
                        } else {
                            OrbitWidgetStore.saveSnapshot(this, service, json)
                            result.success(null)
                        }
                    }
                    "getPendingMutations" -> result.success(OrbitWidgetStore.takeMutations(this))
                    "restoreMutations" -> {
                        OrbitWidgetStore.restoreMutations(
                            this,
                            call.argument<String>("json") ?: "[]",
                        )
                        result.success(null)
                    }
                    "clear" -> {
                        OrbitWidgetStore.clear(this)
                        result.success(null)
                    }
                    "refresh" -> {
                        OrbitWidgetRenderer.updateAll(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, walletWidgetsChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "refresh" -> {
                        WalletWidgets.updateAll(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // Orbit Timer: Flutter renders the UI but every mutation and every
        // computed countdown comes from the native engine.
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, timerEventsChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    timerEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    timerEventSink = null
                }
            })
        if (timerChangeReceiver == null) {
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(context: Context?, intent: Intent?) {
                    if (intent?.action != OrbitTimerStore.ACTION_CHANGED) return
                    timerEventSink?.success(mapOf("action" to "changed"))
                }
            }
            val filter = IntentFilter(OrbitTimerStore.ACTION_CHANGED)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(receiver, filter)
            }
            timerChangeReceiver = receiver
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, timerChannel)
            .setMethodCallHandler { call, result ->
                val sessionId = call.argument<String>("sessionId") ?: ""
                val jsonArg = call.argument<String>("json") ?: "{}"
                when (call.method) {
                    "snapshot" -> result.success(OrbitTimerEngine.snapshotJson(this))
                    "reconcile" -> result.success(OrbitTimerEngine.reconcile(this))
                    "startPreset" -> {
                        val session = OrbitTimerEngine.startPreset(
                            this,
                            call.argument<String>("presetId") ?: "",
                            call.argument<Int>("widgetId") ?: 0,
                        )
                        result.success(session?.toString())
                    }
                    "startQueue" -> {
                        val session = OrbitTimerEngine.startQueue(
                            this,
                            call.argument<String>("queueId") ?: "",
                            call.argument<Int>("widgetId") ?: 0,
                        )
                        result.success(session?.toString())
                    }
                    "pause" -> result.success(OrbitTimerEngine.pause(this, sessionId))
                    "resume" -> result.success(OrbitTimerEngine.resume(this, sessionId))
                    "stop" -> result.success(OrbitTimerEngine.stop(this, sessionId))
                    "reset" -> result.success(OrbitTimerEngine.reset(this, sessionId))
                    "restart" -> result.success(OrbitTimerEngine.restart(this, sessionId))
                    "dismiss" -> result.success(OrbitTimerEngine.dismiss(this, sessionId))
                    "adjust" -> result.success(
                        OrbitTimerEngine.adjust(
                            this,
                            sessionId,
                            call.argument<Int>("delta") ?: 0,
                        ),
                    )
                    "advanceQueue" -> result.success(
                        OrbitTimerEngine.advanceQueue(this, sessionId)?.toString(),
                    )
                    "skipStage" -> result.success(OrbitTimerEngine.skipStage(this, sessionId))
                    "restartStage" -> result.success(OrbitTimerEngine.restartStage(this, sessionId))
                    "savePreset" -> result.success(
                        runCatching {
                            OrbitTimerEngine.savePreset(this, JSONObject(jsonArg)).toString()
                        }.getOrElse {
                            result.error("save_failed", it.message, null)
                            return@setMethodCallHandler
                        },
                    )
                    "deletePreset" -> {
                        OrbitTimerEngine.deletePreset(this, call.argument<String>("presetId") ?: "")
                        result.success(null)
                    }
                    "duplicatePreset" -> result.success(
                        OrbitTimerEngine.duplicatePreset(
                            this,
                            call.argument<String>("presetId") ?: "",
                        )?.toString(),
                    )
                    "saveCategory" -> result.success(
                        runCatching {
                            OrbitTimerEngine.saveCategory(this, JSONObject(jsonArg)).toString()
                        }.getOrElse {
                            result.error("save_failed", it.message, null)
                            return@setMethodCallHandler
                        },
                    )
                    "deleteCategory" -> {
                        OrbitTimerEngine.deleteCategory(this, call.argument<String>("categoryId") ?: "")
                        result.success(null)
                    }
                    "saveQueue" -> result.success(
                        runCatching {
                            OrbitTimerEngine.saveQueue(this, JSONObject(jsonArg)).toString()
                        }.getOrElse {
                            result.error("save_failed", it.message, null)
                            return@setMethodCallHandler
                        },
                    )
                    "deleteQueue" -> {
                        OrbitTimerEngine.deleteQueue(this, call.argument<String>("queueId") ?: "")
                        result.success(null)
                    }
                    "duplicateQueue" -> result.success(
                        OrbitTimerEngine.duplicateQueue(
                            this,
                            call.argument<String>("queueId") ?: "",
                        )?.toString(),
                    )
                    "clearHistory" -> {
                        OrbitTimerEngine.clearHistory(this)
                        result.success(null)
                    }
                    "alarmSound" -> {
                        result.success(OrbitTimerNotifications.alarmSound(this))
                    }
                    "pickAlarmSound" -> {
                        launchAlarmSoundPicker(result)
                    }
                    "prepareForUser" -> {
                        val changed = OrbitTimerStore.prepareForUser(
                            this,
                            call.argument<String>("uid") ?: "",
                        )
                        if (changed) {
                            OrbitTimerWidgets.updateAll(this)
                            OrbitTimerNotifications.syncOngoing(this, OrbitTimerStore.read(this))
                        }
                        result.success(changed)
                    }
                    "ensureNotifications" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                            ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.POST_NOTIFICATIONS,
                            ) == PackageManager.PERMISSION_GRANTED
                        ) {
                            OrbitTimerNotifications.syncOngoing(
                                this,
                                OrbitTimerStore.read(this),
                            )
                            result.success(true)
                        } else {
                            pendingTimerNotificationResult = result
                            requestPermissions(
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                REQUEST_TIMER_NOTIFICATIONS,
                            )
                        }
                    }
                    "ensureExactAlarms" -> {
                        val manager = getSystemService(ALARM_SERVICE) as android.app.AlarmManager
                        val can = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                            manager.canScheduleExactAlarms()
                        if (!can && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            runCatching {
                                startActivity(
                                    Intent(
                                        Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                                        Uri.parse("package:$packageName"),
                                    ),
                                )
                            }
                        }
                        result.success(can)
                    }
                    "canScheduleExactAlarms" -> {
                        val manager = getSystemService(ALARM_SERVICE) as android.app.AlarmManager
                        result.success(
                            Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                                manager.canScheduleExactAlarms(),
                        )
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, backupToolkitChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getConfig" -> result.success(backupConfig())
                    "pickWatchFolder" -> pickBackupFolder("watch", result)
                    "pickDriveFolder" -> startDriveAuthorization(
                        result,
                        showPicker = true,
                        folderId = call.argument<String>("folderId"),
                    )
                    "getDriveAccessToken" -> startDriveAuthorization(result, showPicker = false)
                    "saveDriveDestination" -> {
                        val folder = call.argument<Map<String, Any>>("folder")
                        if (folder == null || folder["id"] !is String) {
                            result.error("folder_missing", "Choose a Google Drive folder first.", null)
                        } else {
                            val json = JSONObject()
                                .put("id", folder["id"])
                                .put("name", folder["name"] as? String ?: "Drive folder")
                            backupPreferences().edit()
                                .putString(driveDestinationKey(), json.toString())
                                .apply()
                            result.success(backupConfig())
                        }
                    }
                    "removeWatchFolder" -> {
                        val uri = call.argument<String>("uri")
                        val folders = watchFolders().filterNot { it.optString("uri") == uri }
                        saveWatchFolders(folders)
                        releaseUri(uri)
                        result.success(backupConfig())
                    }
                    "listFiles" -> {
                        val folder = call.argument<Map<String, Any>>("folder")
                        if (folder == null) result.error("folder_missing", "Choose a folder first.", null)
                        else result.success(listBackupFiles(folder))
                    }
                    "listManagedDriveFileIds" -> {
                        val destinationId = call.argument<String>("destinationId")
                        val token = call.argument<String>("accessToken")
                        if (destinationId.isNullOrBlank() || token.isNullOrBlank()) {
                            result.error("drive_inventory_arguments", "Drive backup details are missing.", null)
                        } else {
                            Thread {
                                val inventory = runCatching {
                                    listManagedDriveFileIds(destinationId, token)
                                }
                                runOnUiThread {
                                    inventory
                                        .onSuccess(result::success)
                                        .onFailure {
                                            result.error(
                                                "drive_inventory_failed",
                                                it.message?.take(512) ?: "Could not check the Drive backup folder.",
                                                null,
                                            )
                                        }
                                }
                            }.start()
                        }
                    }
                    "uploadFile" -> {
                        val sourceUri = call.argument<String>("sourceUri")
                        val destinationUri = call.argument<String>("destinationUri")
                        val targetName = call.argument<String>("targetName")
                        if (sourceUri.isNullOrBlank() || destinationUri.isNullOrBlank() || targetName.isNullOrBlank()) {
                            result.error("upload_arguments", "The backup file details are incomplete.", null)
                        } else {
                            runCatching { uploadBackupFile(sourceUri, destinationUri, targetName) }
                                .onSuccess(result::success)
                                .onFailure { result.error("upload_failed", it.message ?: "Could not upload this file.", null) }
                        }
                    }
                    "uploadDriveFile" -> {
                        val sourceUri = call.argument<String>("sourceUri")
                        val folderId = call.argument<String>("destinationId")
                        val targetName = call.argument<String>("targetName")
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        val sourceFolderId = call.argument<String>("sourceFolderId")
                        val sourceFolderName = call.argument<String>("sourceFolderName")
                        val relativePath = call.argument<String>("relativePath")
                        val sourceFileId = call.argument<String>("sourceFileId")
                        val legacyDriveFileId = call.argument<String>("legacyDriveFileId")
                        val token = call.argument<String>("accessToken")
                        if (sourceUri.isNullOrBlank() || folderId.isNullOrBlank() ||
                            targetName.isNullOrBlank() || sourceFolderId.isNullOrBlank() ||
                            sourceFolderName.isNullOrBlank() || relativePath.isNullOrBlank() ||
                            sourceFileId.isNullOrBlank() || token.isNullOrBlank()
                        ) {
                            result.error("drive_upload_arguments", "Drive upload details are incomplete.", null)
                        } else {
                            // Drive uploads can take minutes for large files. Keep network and
                            // file streaming work off Android's UI thread.
                            Thread {
                                val upload = runCatching {
                                    uploadDriveFile(
                                        sourceUri, folderId, targetName, mimeType,
                                        sourceFolderId, sourceFolderName, relativePath, sourceFileId,
                                        legacyDriveFileId, token,
                                    )
                                }
                                runOnUiThread {
                                    upload
                                        .onSuccess(result::success)
                                        .onFailure {
                                            result.error(
                                                "drive_upload_failed",
                                                it.message?.take(512) ?: "Drive upload failed.",
                                                null,
                                            )
                                        }
                                }
                            }.start()
                        }
                    }
                    "getDriveAccount" -> {
                        val token = call.argument<String>("accessToken")
                        if (token.isNullOrBlank()) {
                            result.error("drive_token_missing", "Reconnect Google Drive first.", null)
                        } else {
                            runDriveTask(result) { driveAccountInfo(token).toMap() }
                        }
                    }
                    "inspectBackupRoot" -> {
                        val token = call.argument<String>("accessToken")
                        if (token.isNullOrBlank()) {
                            result.error("drive_token_missing", "Reconnect Google Drive first.", null)
                        } else {
                            runDriveTask(result) { inspectBackupRoot(token) }
                        }
                    }
                    "prepareBackupVersion" -> {
                        val token = call.argument<String>("accessToken")
                        val mergeLatest = call.argument<Boolean>("mergeLatest") ?: true
                        if (token.isNullOrBlank()) {
                            result.error("drive_token_missing", "Reconnect Google Drive first.", null)
                        } else {
                            runDriveTask(result) { prepareBackupVersion(token, mergeLatest) }
                        }
                    }
                    "uploadBackupContent" -> {
                        val token = call.argument<String>("accessToken")
                        val sourceUri = call.argument<String>("sourceUri")
                        val folderId = call.argument<String>("folderId")
                        val targetName = call.argument<String>("targetName")
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        val serviceName = call.argument<String>("serviceName") ?: "Backup"
                        val appKey = call.argument<String>("appKey") ?: targetName.orEmpty()
                        if (token.isNullOrBlank() || sourceUri.isNullOrBlank() ||
                            folderId.isNullOrBlank() || targetName.isNullOrBlank()
                        ) {
                            result.error("drive_upload_arguments", "Drive upload details are incomplete.", null)
                        } else {
                            runDriveTask(result) {
                                uploadBackupContent(
                                    token, sourceUri, folderId, targetName,
                                    mimeType, serviceName, appKey,
                                )
                            }
                        }
                    }
                    "downloadDriveContent" -> {
                        val token = call.argument<String>("accessToken")
                        val fileId = call.argument<String>("fileId")
                        val targetName = call.argument<String>("targetName") ?: "drive-file"
                        if (token.isNullOrBlank() || fileId.isNullOrBlank()) {
                            result.error("drive_download_arguments", "Drive download details are incomplete.", null)
                        } else {
                            runDriveTask(result) { downloadDriveContent(token, fileId, targetName) }
                        }
                    }
                    "trashDriveFile" -> {
                        val token = call.argument<String>("accessToken")
                        val fileId = call.argument<String>("fileId")
                        if (token.isNullOrBlank() || fileId.isNullOrBlank()) {
                            result.error("drive_trash_arguments", "Drive file details are incomplete.", null)
                        } else {
                            runDriveTask(result) { trashDriveFile(token, fileId) }
                        }
                    }
                    "listBackupFiles" -> {
                        val token = call.argument<String>("accessToken")
                        val folderId = call.argument<String>("folderId")
                        if (token.isNullOrBlank() || folderId.isNullOrBlank()) {
                            result.error("drive_list_arguments", "Drive folder details are incomplete.", null)
                        } else {
                            runDriveTask(result) { listDriveContents(token, folderId) }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, pedometerUpdatesChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    pedometerUpdatesEventSink = events
                    PedometerUsageStats.refresh(this@MainActivity)
                    events?.success(PedometerDataStore.snapshotMap(this@MainActivity))
                }

                override fun onCancel(arguments: Any?) {
                    pedometerUpdatesEventSink = null
                }
            })
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, autofillChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isSupported" -> result.success(isAutofillSupportedOnDevice())
                    "isEnabled" -> result.success(isOrbitVaultAutofillEnabled())
                    "requestEnable" -> {
                        if (!isAutofillSupportedOnDevice()) {
                            result.error(
                                "unsupported",
                                "Android Autofill requires Android 8 or later.",
                                null,
                            )
                        } else {
                            val intent = Intent(
                                Settings.ACTION_REQUEST_SET_AUTOFILL_SERVICE,
                                Uri.parse("package:$packageName"),
                            )
                            runCatching { startActivity(intent) }
                                .onSuccess { result.success(null) }
                                .onFailure {
                                    result.error("settings_unavailable", it.message, null)
                                }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, pedometerMethodChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getSnapshot" -> {
                        PedometerUsageStats.refresh(this)
                        result.success(PedometerDataStore.snapshotMap(this))
                    }
                    "getHistory" -> {
                        PedometerUsageStats.refresh(this)
                        val days = call.argument<Int>("days") ?: 7
                        result.success(PedometerDataStore.history(this, days))
                    }
                    "hasStepSensor" -> result.success(hasStepCounterSensor())
                    "requestActivityRecognitionPermission" ->
                        requestActivityRecognitionPermission(result)
                    "hasActivityRecognitionPermission" ->
                        result.success(hasActivityRecognitionPermission())
                    "hasUsageStatsAccess" ->
                        result.success(PedometerUsageStats.hasAccess(this))
                    "openUsageStatsSettings" -> openUsageStatsSettings(result)
                    "shouldShowPedometerSetup" ->
                        result.success(!PedometerDataStore.hasSetupBeenShown(this))
                    "markPedometerSetupShown" -> {
                        PedometerDataStore.markSetupShown(this)
                        result.success(null)
                    }
                    "startLiveTracking" ->
                        startPedometerSensor(result)
                    "stopLiveTracking" -> {
                        stopPedometerSensor()
                        result.success(null)
                    }
                    "syncHealthSummary" -> {
                        val steps = (call.argument<Number>("steps"))?.toInt()
                        val distance = (call.argument<Number>("distanceMeters"))?.toDouble()
                        PedometerDataStore.mergeHealthSummary(this, steps, distance)
                        PedometerWidgetProvider.updateAll(this)
                        sendPedometerSnapshot()
                        result.success(PedometerDataStore.snapshotMap(this))
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, audioMethodChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startRecording" -> requestAudioPermissionAndStart(result)
                    "stopRecording" -> stopAudioRecording(result)
                    "playAudio" -> playAudio(call.arguments as? ByteArray, result)
                    "stopPlayback" -> {
                        stopAudioPlayback()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, cameraPermissionChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "ensurePermission" -> requestCameraPermission(result)
                    "openSettings" -> openApplicationSettings(result)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, nativeCameraChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openCamera" -> openNativeCameraApp(result)
                    "ensureMediaPermission" -> ensureMediaPermission(result)
                    "ensureGeoMediaPermission" -> ensureGeoMediaPermission(result)
                    "openAppSettings" -> openAppSettings(result)
                    "latestPhoto" ->
                        latestCameraPhoto(
                            call.argument<Number>("since")?.toLong() ?: 0L,
                            result,
                        )
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, mediaThumbnailChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "generateVideoThumbnail" -> {
                        val path = call.argument<String>("path")
                        val maxWidth = call.argument<Number>("maxWidth")?.toInt() ?: 720
                        if (path.isNullOrBlank()) {
                            result.error("video_path_missing", "The video path is missing.", null)
                        } else {
                            Thread {
                                val thumbnail = runCatching {
                                    generateVideoThumbnail(path, maxWidth)
                                }
                                runOnUiThread {
                                    thumbnail
                                        .onSuccess(result::success)
                                        .onFailure {
                                            result.error(
                                                "thumbnail_failed",
                                                it.message?.take(512)
                                                    ?: "The video thumbnail could not be created.",
                                                null,
                                            )
                                        }
                                }
                            }.start()
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updatesChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInstalledVersion" -> {
                        result.success(UpdateInstaller.installedVersion(this))
                    }
                    "verifyAndInstall" -> {
                        val path = call.argument<String>("path")
                        val expectedPackage = call.argument<String>("expectedPackage")
                        val expectedVersionCode =
                            call.argument<Number>("expectedVersionCode")?.toLong()
                        if (path.isNullOrBlank() ||
                            expectedPackage.isNullOrBlank() ||
                            expectedVersionCode == null
                        ) {
                            result.error(
                                "update_args_missing",
                                "The update file or expected version is missing.",
                                null,
                            )
                        } else {
                            Thread {
                                val outcome = runCatching {
                                    UpdateInstaller.verifyAndInstall(
                                        this,
                                        path,
                                        expectedPackage,
                                        expectedVersionCode,
                                    )
                                }
                                runOnUiThread {
                                    outcome
                                        .onSuccess(result::success)
                                        .onFailure {
                                            result.error(
                                                "update_install_failed",
                                                it.message?.take(512)
                                                    ?: "The installer did not start.",
                                                null,
                                            )
                                        }
                                }
                            }.start()
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun backupPreferences() = getSharedPreferences("orbit_backup_toolkit", MODE_PRIVATE)

    private fun backupUserId(): String = FirebaseAuth.getInstance().currentUser?.uid ?: "signed_out"
    private fun watchFoldersKey(): String = "watch_folders_${backupUserId()}"
    private fun driveDestinationKey(): String = "drive_destination_${backupUserId()}"

    private fun watchFolders(): List<JSONObject> = runCatching {
        val source = JSONArray(backupPreferences().getString(watchFoldersKey(), "[]"))
        (0 until source.length()).mapNotNull { index ->
            source.optJSONObject(index)?.also { folder ->
                if (!folder.has("folderId")) folder.put("folderId", sha256(folder.optString("uri")))
            }
        }
    }.getOrDefault(emptyList())

    private fun saveWatchFolders(folders: List<JSONObject>) {
        backupPreferences().edit().putString(watchFoldersKey(), JSONArray(folders).toString()).apply()
    }

    private fun backupConfig(): Map<String, Any?> {
        val destination = runCatching {
            JSONObject(backupPreferences().getString(driveDestinationKey(), "{}"))
        }.getOrDefault(JSONObject())
        return mapOf(
            "watchFolders" to watchFolders().map { it.toMap() },
            "driveDestination" to if (destination.has("id")) destination.toMap() else null,
        )
    }

    private fun runDriveTask(result: MethodChannel.Result, block: () -> Any?) {
        Thread {
            val outcome = runCatching(block)
            runOnUiThread {
                outcome.onSuccess(result::success).onFailure { error ->
                    val message = error.message?.take(512) ?: "Google Drive request failed."
                    val code = if (message.contains("401") || message.contains("invalid_grant")) {
                        "drive_auth_expired"
                    } else {
                        "drive_request_failed"
                    }
                    result.error(code, message, null)
                }
            }
        }.start()
    }

    private fun escapeDriveQuery(value: String) = value
        .replace("\\", "\\\\")
        .replace("'", "\\'")

    private fun driveFolderMimeType() = "application/vnd.google-apps.folder"

    private fun findDriveChild(
        parentId: String,
        name: String,
        mimeType: String?,
        accessToken: String,
    ): JSONObject? {
        var query = "name = '${escapeDriveQuery(name)}' and '$parentId' in parents and trashed = false"
        if (mimeType != null) query += " and mimeType = '$mimeType'"
        return findDriveItem(query, accessToken)
    }

    private fun listDriveFolders(parentId: String, accessToken: String): List<JSONObject> {
        val query = "'$parentId' in parents and trashed = false and mimeType = '${driveFolderMimeType()}'"
        val items = mutableListOf<JSONObject>()
        var pageToken: String? = null
        do {
            val page = pageToken?.let { "&pageToken=${Uri.encode(it)}" } ?: ""
            val url = "https://www.googleapis.com/drive/v3/files?q=${Uri.encode(query)}" +
                "&pageSize=200&fields=nextPageToken,files(id,name,mimeType,parents,modifiedTime,createdTime)$page"
            val response = driveJsonRequest("GET", url, accessToken)
            val files = response.optJSONArray("files") ?: JSONArray()
            for (index in 0 until files.length()) {
                files.optJSONObject(index)?.let(items::add)
            }
            pageToken = response.optString("nextPageToken").takeIf { it.isNotBlank() }
        } while (pageToken != null)
        return items
    }

    private fun createDriveFolder(
        parentId: String,
        name: String,
        accessToken: String,
        appProperties: JSONObject = JSONObject(),
    ): JSONObject {
        val metadata = JSONObject()
            .put("name", name)
            .put("mimeType", driveFolderMimeType())
            .put("parents", JSONArray().put(parentId))
        if (appProperties.length() > 0) metadata.put("appProperties", appProperties)
        return driveJsonRequest(
            "POST",
            "https://www.googleapis.com/drive/v3/files?fields=id,name,modifiedTime,createdTime",
            accessToken,
            metadata,
        )
    }

    private fun ensureDriveFolder(
        parentId: String,
        name: String,
        accessToken: String,
    ): JSONObject {
        val key = sha256("$parentId/$name")
        val tagged = findDriveItem(
            "appProperties has { key='orbitBackupFolderKey' and value='$key' } and trashed = false",
            accessToken,
        )
        if (tagged != null) return tagged
        findDriveChild(parentId, name, driveFolderMimeType(), accessToken)
            ?.let { return it }
        return createDriveFolder(
            parentId,
            name,
            accessToken,
            JSONObject()
                .put("orbitBackupFolderKey", key)
                .put("orbitBackupFolderName", name)
                .put("orbitBackupFolderParent", parentId),
        )
    }

    private fun driveAccountInfo(accessToken: String): JSONObject = retryDriveDns {
        driveJsonRequest(
            "GET",
            "https://www.googleapis.com/drive/v3/about?fields=user(displayName,emailAddress,photoLink)",
            accessToken,
        )
    }

    private fun driveVersionNumber(name: String): Int =
        Regex("^backup_v(\\d+)$").find(name)?.groupValues?.getOrNull(1)?.toIntOrNull() ?: -1

    private fun backupVersionItems(rootId: String, accessToken: String): List<JSONObject> =
        listDriveFolders(rootId, accessToken)
            .filter { driveVersionNumber(it.optString("name")) >= 0 }
            .sortedBy { driveVersionNumber(it.optString("name")) }

    private fun versionMapList(versions: List<JSONObject>): List<Map<String, Any?>> =
        versions.map { version ->
            mapOf(
                "id" to version.getString("id"),
                "name" to version.optString("name"),
                "modifiedTime" to version.optString("modifiedTime"),
                "createdTime" to version.optString("createdTime"),
            )
        }

    private fun inspectBackupRoot(accessToken: String): Map<String, Any?> {
        val rootKey = sha256("root/Orbit App Backup")
        val root = findDriveItem(
            "appProperties has { key='orbitBackupFolderKey' and value='$rootKey' } and trashed = false",
            accessToken,
        ) ?: findDriveChild("root", "Orbit App Backup", driveFolderMimeType(), accessToken)
            ?: return mapOf(
                "exists" to false,
                "rootFolderId" to null,
                "versions" to emptyList<Map<String, Any?>>(),
            )
        val rootId = root.getString("id")
        val versions = backupVersionItems(rootId, accessToken)
        return mapOf(
            "exists" to true,
            "rootFolderId" to rootId,
            "versions" to versionMapList(versions),
        )
    }

    private fun prepareBackupVersion(accessToken: String, mergeLatest: Boolean): Map<String, Any?> {
        val root = ensureDriveFolder("root", "Orbit App Backup", accessToken)
        val rootId = root.getString("id")
        val versions = backupVersionItems(rootId, accessToken)
        val chosen: JSONObject
        val reused: Boolean
        if (versions.isEmpty()) {
            chosen = createDriveFolder(rootId, "backup_v0", accessToken)
            reused = false
        } else if (mergeLatest) {
            chosen = versions.maxWithOrNull(
                compareBy<JSONObject> { it.optString("modifiedTime") }
                    .thenBy { driveVersionNumber(it.optString("name")) },
            ) ?: versions.last()
            reused = true
        } else {
            val next = (versions.maxOfOrNull { driveVersionNumber(it.optString("name")) } ?: -1) + 1
            chosen = createDriveFolder(rootId, "backup_v$next", accessToken)
            reused = false
        }
        val versionId = chosen.getString("id")
        val versionName = chosen.optString("name")
        val folders = linkedMapOf<String, String>()
        for (service in BACKUP_SERVICE_FOLDERS) {
            val folder = ensureDriveFolder(versionId, service, accessToken)
            folders[service] = folder.getString("id")
        }
        val allVersions = (versions + chosen)
            .distinctBy { it.optString("id") }
            .sortedBy { driveVersionNumber(it.optString("name")) }
        return mapOf(
            "rootFolderId" to rootId,
            "versionFolderId" to versionId,
            "versionName" to versionName,
            "reused" to reused,
            "folders" to folders,
            "versions" to versionMapList(allVersions),
        )
    }

    private fun listDriveContents(
        accessToken: String,
        folderId: String,
    ): List<Map<String, Any?>> = retryDriveDns {
        val query = "'$folderId' in parents and trashed = false"
        val items = mutableListOf<Map<String, Any?>>()
        var pageToken: String? = null
        do {
            val page = pageToken?.let { "&pageToken=${Uri.encode(it)}" } ?: ""
            val url = "https://www.googleapis.com/drive/v3/files?q=${Uri.encode(query)}" +
                "&pageSize=200&fields=nextPageToken,files(id,name,mimeType,size,modifiedTime,webViewLink)$page"
            val response = driveJsonRequest("GET", url, accessToken)
            val files = response.optJSONArray("files") ?: JSONArray()
            for (index in 0 until files.length()) {
                val file = files.optJSONObject(index) ?: continue
                items.add(
                    mapOf(
                        "id" to file.optString("id"),
                        "name" to file.optString("name"),
                        "mimeType" to file.optString("mimeType"),
                        "size" to file.optLong("size"),
                        "modifiedTime" to file.optString("modifiedTime"),
                        "webViewLink" to file.optString("webViewLink"),
                    ),
                )
            }
            pageToken = response.optString("nextPageToken").takeIf { it.isNotBlank() }
        } while (pageToken != null)
        items
    }

    private fun uploadBackupContent(
        accessToken: String,
        source: String,
        folderId: String,
        targetName: String,
        mimeType: String,
        serviceName: String,
        appKey: String,
    ): Map<String, Any?> = retryDriveDns {
        val sourceUri = Uri.parse(source)
        val key = sha256("$folderId/$appKey")
        val managed = findDriveItem(
            "appProperties has { key='orbitBackupKey' and value='$key' } and trashed = false",
            accessToken,
        )
        val existing = managed ?: findDriveChild(folderId, targetName, null, accessToken)
        val fileId = existing?.optString("id")?.takeIf { it.isNotBlank() }
        val boundary = "orbitbackup_${System.currentTimeMillis()}"
        val endpoint = if (fileId == null) {
            "https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart&fields=id,name,webViewLink,modifiedTime,parents"
        } else {
            "https://www.googleapis.com/upload/drive/v3/files/${Uri.encode(fileId)}" +
                "?uploadType=multipart&fields=id,name,webViewLink,modifiedTime,parents"
        }
        val connection = (URL(endpoint).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            doOutput = true
            connectTimeout = 30_000
            readTimeout = 180_000
            setRequestProperty("Authorization", "Bearer $accessToken")
            setRequestProperty("Content-Type", "multipart/related; boundary=$boundary")
            if (fileId != null) setRequestProperty("X-HTTP-Method-Override", "PATCH")
            setChunkedStreamingMode(64 * 1024)
        }
        try {
            connection.outputStream.use { output ->
                val metadata = JSONObject()
                    .put("name", targetName)
                    .put("mimeType", mimeType)
                    .put(
                        "appProperties",
                        JSONObject()
                            .put("orbitBackupKey", key)
                            .put("orbitBackupService", serviceName)
                            .put("orbitBackupVersion", targetName)
                            .put("orbitBackupFolder", folderId),
                    )
                if (fileId == null) metadata.put("parents", JSONArray().put(folderId))
                output.write(
                    "--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$metadata\r\n".toByteArray(),
                )
                output.write("--$boundary\r\nContent-Type: $mimeType\r\n\r\n".toByteArray())
                contentResolver.openInputStream(sourceUri)?.use { input -> input.copyTo(output) }
                    ?: error("The backup file is no longer available.")
                output.write("\r\n--$boundary--".toByteArray())
            }
            val status = connection.responseCode
            val body = (if (status in 200..299) connection.inputStream else connection.errorStream)
                ?.bufferedReader()?.use { it.readText() }.orEmpty()
            if (status !in 200..299) error("Google Drive returned $status: $body")
            val uploadedId = JSONObject(body).getString("id")
            val verified = driveJsonRequest(
                "GET",
                "https://www.googleapis.com/drive/v3/files/${Uri.encode(uploadedId)}" +
                    "?fields=id,name,parents,trashed,modifiedTime,webViewLink",
                accessToken,
            )
            check(!verified.optBoolean("trashed") && folderId in driveParentIds(verified)) {
                "Google Drive did not confirm the backup file in its folder."
            }
            mapOf(
                "id" to uploadedId,
                "name" to verified.optString("name"),
                "webViewLink" to verified.optString("webViewLink"),
                "modifiedTime" to verified.optString("modifiedTime"),
                "folderId" to folderId,
            )
        } finally {
            connection.disconnect()
        }
    }

    private fun downloadDriveContent(
        accessToken: String,
        fileId: String,
        targetName: String,
    ): String = retryDriveDns {
        val safeName = targetName.replace(Regex("[^A-Za-z0-9._-]"), "_")
            .take(90)
            .ifBlank { "drive-file" }
        val folder = File(cacheDir, "orbit_drive_media").apply { mkdirs() }
        val target = File(folder, "${fileId.take(24)}_$safeName")
        val endpoint = "https://www.googleapis.com/drive/v3/files/${Uri.encode(fileId)}?alt=media"
        val connection = (URL(endpoint).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = 30_000
            readTimeout = 180_000
            setRequestProperty("Authorization", "Bearer $accessToken")
        }
        try {
            val status = connection.responseCode
            if (status !in 200..299) {
                val body = connection.errorStream?.bufferedReader()?.use { it.readText() }.orEmpty()
                error("Google Drive returned $status: $body")
            }
            connection.inputStream.use { input ->
                target.outputStream().use { output -> input.copyTo(output) }
            }
        } finally {
            connection.disconnect()
        }
        if (!target.exists() || target.length() <= 0L) {
            error("Google Drive did not return file content.")
        }
        target.absolutePath
    }

    private fun trashDriveFile(accessToken: String, fileId: String): Boolean {
        driveJsonRequest(
            "PATCH",
            "https://www.googleapis.com/drive/v3/files/${Uri.encode(fileId)}?fields=id,trashed",
            accessToken,
            JSONObject().put("trashed", true),
        )
        return true
    }

    private fun startDriveAuthorization(
        result: MethodChannel.Result,
        showPicker: Boolean,
        folderId: String? = null,
    ) {
        if (pendingDriveAuthorizationResult != null) {
            result.error("drive_picker_busy", "A Google Drive request is already open.", null)
            return
        }
        pendingDriveAuthorizationResult = result
        pendingDrivePickerMode = showPicker

        val requestBuilder = AuthorizationRequest.builder()
            .setRequestedScopes(listOf(Scope(DRIVE_FILE_SCOPE)))
            .setOptOutIncludingGrantedScopes(true)
        if (showPicker) {
            requestBuilder
                .setPrompt(AuthorizationRequest.Prompt.CONSENT)
                .addResourceParameter(
                    AuthorizationRequest.ResourceParameter.PICKER_OAUTH_TRIGGER,
                    "true",
                )
                .addResourceParameter(
                    AuthorizationRequest.ResourceParameter.PICKER_ALLOW_FOLDER_SELECTION,
                    "true",
                )
            if (!folderId.isNullOrBlank()) {
                requestBuilder.addResourceParameter(
                    AuthorizationRequest.ResourceParameter.PICKER_FILE_IDS,
                    folderId,
                )
            }
        }

        Identity.getAuthorizationClient(this)
            .authorize(requestBuilder.build())
            .addOnSuccessListener(::completeDriveAuthorization)
            .addOnFailureListener { error ->
                failDriveAuthorization("drive_authorization_failed", error.message)
            }
    }

    private fun completeDriveAuthorization(authorization: AuthorizationResult) {
        if (authorization.hasResolution()) {
            val pendingIntent = authorization.pendingIntent
            if (pendingIntent == null) {
                failDriveAuthorization("drive_authorization_missing_resolution", "Google did not return the Drive authorization screen.")
                return
            }
            try {
                startIntentSenderForResult(
                    pendingIntent.intentSender,
                    REQUEST_DRIVE_AUTHORIZATION,
                    null,
                    0,
                    0,
                    0,
                )
            } catch (error: Exception) {
                failDriveAuthorization("drive_authorization_failed", error.message)
            }
            return
        }

        val accessToken = authorization.accessToken
        if (accessToken.isNullOrBlank()) {
            failDriveAuthorization("drive_token_missing", "Google did not return a Drive access token.")
            return
        }

        val result = pendingDriveAuthorizationResult ?: return
        if (!pendingDrivePickerMode) {
            clearPendingDriveAuthorization()
            result.success(accessToken)
            return
        }

        val selectedId = authorization.tokenResponseParams
            ?.getString("picked_file_ids")
            ?.split(',')
            ?.firstOrNull()
            ?.trim()
            .orEmpty()
        if (selectedId.isBlank()) {
            clearPendingDriveAuthorization()
            result.success(null)
            return
        }

        Thread {
            val folder = runCatching { getDriveFolderInfo(selectedId, accessToken) }
            runOnUiThread {
                if (pendingDriveAuthorizationResult !== result) return@runOnUiThread
                clearPendingDriveAuthorization()
                folder
                    .onSuccess { info ->
                        result.success(
                            mapOf(
                                "id" to info.getString("id"),
                                "name" to info.getString("name"),
                                "mimeType" to info.getString("mimeType"),
                                "accessToken" to accessToken,
                            ),
                        )
                    }
                    .onFailure {
                        result.error(
                            "drive_folder_unavailable",
                            it.message?.take(512) ?: "Could not access the selected Drive folder.",
                            null,
                        )
                    }
            }
        }.start()
    }

    private fun getDriveFolderInfo(folderId: String, accessToken: String): JSONObject {
        val encodedId = Uri.encode(folderId)
        val connection = (URL("https://www.googleapis.com/drive/v3/files/$encodedId?fields=id,name,mimeType")
            .openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = 30_000
            readTimeout = 30_000
            setRequestProperty("Authorization", "Bearer $accessToken")
        }
        try {
            val status = connection.responseCode
            val body = (if (status in 200..299) connection.inputStream else connection.errorStream)
                ?.bufferedReader()?.use { it.readText() }.orEmpty()
            if (status !in 200..299) error("Google Drive returned $status: $body")
            val folder = JSONObject(body)
            if (folder.optString("mimeType") != "application/vnd.google-apps.folder") {
                error("The selected Drive item is not a folder.")
            }
            return folder
        } finally {
            connection.disconnect()
        }
    }

    private fun failDriveAuthorization(code: String, message: String?) {
        val result = pendingDriveAuthorizationResult ?: return
        clearPendingDriveAuthorization()
        result.error(code, message ?: "Could not authorize Google Drive.", null)
    }

    private fun clearPendingDriveAuthorization() {
        pendingDriveAuthorizationResult = null
        pendingDrivePickerMode = false
    }

    private fun pickBackupFolder(kind: String, result: MethodChannel.Result) {
        if (pendingBackupFolderResult != null) {
            result.error("picker_busy", "A folder picker is already open.", null)
            return
        }
        pendingBackupFolderResult = result
        pendingBackupFolderKind = kind
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
            }
            startActivityForResult(intent, REQUEST_BACKUP_FOLDER)
        } catch (error: Exception) {
            pendingBackupFolderResult = null
            pendingBackupFolderKind = null
            result.error("folder_picker_unavailable", error.message, null)
        }
    }

    private fun launchAlarmSoundPicker(result: MethodChannel.Result) {
        if (pendingAlarmSoundResult != null) {
            result.error(
                "alarm_picker_busy",
                "A sound picker is already open.",
                null,
            )
            return
        }
        pendingAlarmSoundResult = result
        val intent = Intent(RingtoneManager.ACTION_RINGTONE_PICKER).apply {
            putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_ALARM)
            putExtra(RingtoneManager.EXTRA_RINGTONE_TITLE, "Timer alarm sound")
            putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, true)
            putExtra(
                RingtoneManager.EXTRA_RINGTONE_DEFAULT_URI,
                Settings.System.DEFAULT_ALARM_ALERT_URI,
            )
            putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, true)
            putExtra(
                RingtoneManager.EXTRA_RINGTONE_EXISTING_URI,
                OrbitTimerNotifications.selectedAlarmUri(this@MainActivity),
            )
        }
        try {
            startActivityForResult(intent, REQUEST_TIMER_ALARM_SOUND)
        } catch (error: ActivityNotFoundException) {
            pendingAlarmSoundResult = null
            result.error(
                "alarm_picker_unavailable",
                "This device has no system alarm sound picker.",
                null,
            )
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_TIMER_ALARM_SOUND) {
            val result = pendingAlarmSoundResult ?: return
            pendingAlarmSoundResult = null
            if (resultCode != RESULT_OK || data == null) {
                result.success(null)
                return
            }
            val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                data.getParcelableExtra(
                    RingtoneManager.EXTRA_RINGTONE_PICKED_URI,
                    Uri::class.java,
                )
            } else {
                @Suppress("DEPRECATION")
                data.getParcelableExtra<Uri>(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
            }
            result.success(OrbitTimerNotifications.saveAlarmSound(this, uri))
            return
        }
        if (requestCode == REQUEST_DRIVE_AUTHORIZATION) {
            val result = pendingDriveAuthorizationResult ?: return
            if (resultCode != RESULT_OK || data == null) {
                clearPendingDriveAuthorization()
                result.success(null)
                return
            }
            try {
                val authorization = Identity.getAuthorizationClient(this)
                    .getAuthorizationResultFromIntent(data)
                completeDriveAuthorization(authorization)
            } catch (error: Exception) {
                failDriveAuthorization("drive_authorization_failed", error.message)
            }
            return
        }
        if (requestCode != REQUEST_BACKUP_FOLDER) return
        val result = pendingBackupFolderResult ?: return
        val kind = pendingBackupFolderKind
        pendingBackupFolderResult = null
        pendingBackupFolderKind = null
        if (resultCode != RESULT_OK || data?.data == null) {
            result.success(null)
            return
        }
        val treeUri = data.data!!
        val flags = data.flags and (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        try {
            contentResolver.takePersistableUriPermission(treeUri, flags)
            val name = treeDisplayName(treeUri)
            val location = runCatching { DocumentsContract.getTreeDocumentId(treeUri) }
                .getOrDefault(name).replace(':', '/')
            val folder = JSONObject().put("uri", treeUri.toString()).put("name", name)
                .put("location", location).put("folderId", sha256(treeUri.toString()))
            when (kind) {
                "drive" -> {
                    val authority = treeUri.authority.orEmpty().lowercase()
                    if (!authority.contains("docs") || !authority.contains("storage")) {
                        releaseUri(treeUri.toString())
                        result.error("not_google_drive", "Choose a folder from Google Drive in the system folder picker.", null)
                        return
                    }
                }
                else -> {
                    val folders = watchFolders().toMutableList()
                    if (folders.none { it.optString("uri") == treeUri.toString() }) folders.add(folder)
                    saveWatchFolders(folders)
                }
            }
            result.success(folder.toMap())
        } catch (error: Exception) {
            result.error("folder_access_failed", error.message ?: "Could not keep access to that folder.", null)
        }
    }

    private fun releaseUri(value: String?) {
        if (value.isNullOrBlank()) return
        runCatching {
            contentResolver.releasePersistableUriPermission(
                Uri.parse(value),
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
        }
    }

    private fun treeDisplayName(treeUri: Uri): String {
        val docUri = DocumentsContract.buildDocumentUriUsingTree(
            treeUri, DocumentsContract.getTreeDocumentId(treeUri),
        )
        contentResolver.query(docUri, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) return cursor.getString(0) ?: "Selected folder"
        }
        return "Selected folder"
    }

    private fun listBackupFiles(folder: Map<String, Any>): List<Map<String, Any?>> {
        val tree = Uri.parse(folder["uri"] as? String ?: error("Folder access was removed. Select the folder again."))
        val folderId = sha256(tree.toString())
        val files = mutableListOf<Map<String, Any?>>()
        val pending = ArrayDeque<Pair<String, String>>()
        pending.add(DocumentsContract.getTreeDocumentId(tree) to "")
        var visited = 0
        while (pending.isNotEmpty() && visited < 50000) {
            val (parentId, parentPath) = pending.removeFirst()
            val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parentId)
            contentResolver.query(
                childrenUri,
                arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    DocumentsContract.Document.COLUMN_MIME_TYPE,
                    DocumentsContract.Document.COLUMN_SIZE,
                    DocumentsContract.Document.COLUMN_LAST_MODIFIED,
                ), null, null, null,
            )?.use { cursor ->
                while (cursor.moveToNext() && visited++ < 50000) {
                    val documentId = cursor.getString(0) ?: continue
                    val name = cursor.getString(1) ?: "unnamed"
                    val mime = cursor.getString(2) ?: "application/octet-stream"
                    val relativePath = if (parentPath.isEmpty()) name else "$parentPath/$name"
                    if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                        pending.add(documentId to relativePath)
                    } else {
                        val size = if (cursor.isNull(3)) 0L else cursor.getLong(3)
                        val modified = if (cursor.isNull(4)) 0L else cursor.getLong(4)
                        val fileUri = DocumentsContract.buildDocumentUriUsingTree(tree, documentId)
                        files.add(
                            mapOf(
                                "uri" to fileUri.toString(), "folderId" to folderId,
                                "id" to sha256("${tree}\n${relativePath}"),
                                "folderName" to (folder["name"] as? String ?: "Folder"),
                                "relativePath" to relativePath, "displayName" to name,
                                "mimeType" to mime, "size" to size, "lastModifiedMs" to modified,
                            ),
                        )
                    }
                }
            }
        }
        return files.sortedBy { it["relativePath"].toString().lowercase() }
    }

    private fun uploadBackupFile(source: String, destination: String, targetName: String): String {
        val sourceUri = Uri.parse(source)
        val destinationTree = Uri.parse(destination)
        // The deterministic name also recovers cleanly if the app closed after
        // the Drive write but before its Firestore manifest entry was saved.
        var targetUri = findChildByName(destinationTree, targetName)
        if (targetUri == null) {
            val rootId = DocumentsContract.getTreeDocumentId(destinationTree)
            val root = DocumentsContract.buildDocumentUriUsingTree(destinationTree, rootId)
            targetUri = DocumentsContract.createDocument(contentResolver, root, contentResolver.getType(sourceUri) ?: "application/octet-stream", targetName)
                ?: error("Google Drive could not create the backup file.")
        }
        contentResolver.openInputStream(sourceUri)?.use { input ->
            contentResolver.openOutputStream(targetUri!!, "wt")?.use { output -> input.copyTo(output) }
                ?: error("Google Drive did not open the target file for writing.")
        } ?: error("The selected source file is no longer available.")
        return targetUri.toString()
    }

    private fun uploadDriveFile(
        source: String,
        destinationId: String,
        targetName: String,
        mimeType: String,
        sourceFolderId: String,
        sourceFolderName: String,
        relativePath: String,
        sourceFileId: String,
        legacyDriveFileId: String?,
        accessToken: String,
    ): String = retryDriveDns {
        uploadDriveFileOnce(
            source, destinationId, targetName, mimeType,
            sourceFolderId, sourceFolderName, relativePath, sourceFileId,
            legacyDriveFileId, accessToken,
        )
    }

    private fun <T> retryDriveDns(action: () -> T): T {
        var dnsFailure: UnknownHostException? = null
        for (attempt in 0..2) {
            try {
                return action()
            } catch (error: Exception) {
                val unknownHost = generateSequence(error as Throwable?) { it.cause }
                    .filterIsInstance<UnknownHostException>()
                    .firstOrNull() ?: throw error
                dnsFailure = unknownHost
                if (attempt < 2) Thread.sleep(800L * (attempt + 1))
            }
        }
        throw IOException(
            "Google Drive could not be reached because DNS lookup failed. Check this device's internet connection and try again.",
            dnsFailure,
        )
    }

    private fun uploadDriveFileOnce(
        source: String,
        destinationId: String,
        targetName: String,
        mimeType: String,
        sourceFolderId: String,
        sourceFolderName: String,
        relativePath: String,
        sourceFileId: String,
        legacyDriveFileId: String?,
        accessToken: String,
    ): String {
        val sourceUri = Uri.parse(source)
        val driveFolderId = ensureDrivePath(
            destinationId, sourceFolderId, sourceFolderName, relativePath, accessToken,
        )
        val fileKey = sha256("$destinationId/$sourceFolderId/$sourceFileId")
        val managedFile = findDriveItem(
            "appProperties has { key='orbitSourceFile' and value='$fileKey' } and trashed = false",
            accessToken,
        )
        val legacyId = legacyDriveFileId?.takeIf { it.isNotBlank() }
        val legacyFile = if (managedFile == null && legacyId != null) {
            runCatching {
                driveJsonRequest(
                    "GET",
                    "https://www.googleapis.com/drive/v3/files/${Uri.encode(legacyId)}?fields=id,name,mimeType,parents,trashed",
                    accessToken,
                )
            }.getOrNull()?.takeIf { old ->
                val oldParents = old.optJSONArray("parents") ?: JSONArray()
                !old.optBoolean("trashed") &&
                    (0 until oldParents.length()).any { oldParents.optString(it) == destinationId }
            }
        } else null
        val legacyName = "ov_${sourceFileId.take(20)}__" +
            targetName.replace(Regex("[^A-Za-z0-9._-]"), "_")
        val legacyByName = if (managedFile == null && legacyFile == null && legacyId == null) {
            findDriveItem(
                "name = '$legacyName' and '$destinationId' in parents and trashed = false",
                accessToken,
            )
        } else null
        val existing = managedFile ?: legacyFile ?: legacyByName
        val fileId = existing?.optString("id")?.takeIf { it.isNotBlank() }
        val boundary = "orbitvault_${System.currentTimeMillis()}"
        val existingParents = existing?.let(::driveParentIds).orEmpty()
        val parentUpdates = buildString {
            if (fileId != null && driveFolderId !in existingParents) {
                append("&addParents=${Uri.encode(driveFolderId)}")
            }
            val obsoleteParents = existingParents.filterNot { it == driveFolderId }
            if (obsoleteParents.isNotEmpty()) {
                append("&removeParents=${Uri.encode(obsoleteParents.joinToString(","))}")
            }
        }
        val endpoint = if (fileId == null) {
            "https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart&fields=id,name,webViewLink"
        } else {
            "https://www.googleapis.com/upload/drive/v3/files/${Uri.encode(fileId)}?uploadType=multipart&fields=id,name,webViewLink" +
                parentUpdates
        }
        val connection = (URL(endpoint).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            doOutput = true
            connectTimeout = 30_000
            readTimeout = 120_000
            setRequestProperty("Authorization", "Bearer $accessToken")
            setRequestProperty("Content-Type", "multipart/related; boundary=$boundary")
            if (fileId != null) setRequestProperty("X-HTTP-Method-Override", "PATCH")
            setChunkedStreamingMode(64 * 1024)
        }
        return try {
            connection.outputStream.use { output ->
                val metadata = JSONObject()
                    .put("name", targetName)
                    .put("appProperties", JSONObject()
                        .put("orbitSourceFile", fileKey)
                        .put("orbitDestination", destinationId))
                if (fileId == null) metadata.put("parents", JSONArray().put(driveFolderId))
                metadata.put("mimeType", mimeType)
                output.write("--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n${metadata}\r\n".toByteArray())
                output.write("--$boundary\r\nContent-Type: $mimeType\r\n\r\n".toByteArray())
                contentResolver.openInputStream(sourceUri)?.use { input -> input.copyTo(output) }
                    ?: error("The selected source file is no longer available.")
                output.write("\r\n--$boundary--".toByteArray())
            }
            val status = connection.responseCode
            val body = (if (status in 200..299) connection.inputStream else connection.errorStream)
                ?.bufferedReader()?.use { it.readText() }.orEmpty()
            if (status !in 200..299) error("Google Drive returned $status: $body")
            val response = JSONObject(body)
            val uploadedId = response.getString("id")
            val verified = driveJsonRequest(
                "GET",
                "https://www.googleapis.com/drive/v3/files/${Uri.encode(uploadedId)}?fields=id,name,parents,trashed",
                accessToken,
            )
            check(!verified.optBoolean("trashed") && driveFolderId in driveParentIds(verified)) {
                "Google Drive did not confirm the file in its expected folder. It will remain in the review list."
            }
            "https://drive.google.com/open?id=$uploadedId"
        } finally {
            connection.disconnect()
        }
    }

    private fun ensureDrivePath(
        destinationId: String,
        sourceFolderId: String,
        sourceFolderName: String,
        relativePath: String,
        accessToken: String,
    ): String {
        var parentId = ensureDriveFolder(
            destinationId,
            sourceFolderName,
            sha256("$destinationId/$sourceFolderId/"),
            sourceFolderId,
            "",
            destinationId,
            accessToken,
        )
        val parentPath = relativePath.substringBeforeLast('/', "")
        var accumulatedPath = ""
        for (part in parentPath.split('/').filter { it.isNotBlank() }) {
            accumulatedPath = if (accumulatedPath.isEmpty()) part else "$accumulatedPath/$part"
            parentId = ensureDriveFolder(
                parentId,
                part,
                sha256("$destinationId/$sourceFolderId/$accumulatedPath"),
                sourceFolderId,
                accumulatedPath,
                destinationId,
                accessToken,
            )
        }
        return parentId
    }

    private fun ensureDriveFolder(
        parentId: String,
        name: String,
        pathKey: String,
        sourceFolderId: String,
        relativePath: String,
        destinationId: String,
        accessToken: String,
    ): String {
        val existing = findDriveItem(
            "appProperties has { key='orbitFolderPath' and value='$pathKey' } and trashed = false",
            accessToken,
        )
        existing?.optString("id")?.takeIf { it.isNotBlank() }?.let { existingId ->
            val properties = existing.optJSONObject("appProperties") ?: JSONObject()
            val currentParents = driveParentIds(existing)
            val updateDestination = properties.optString("orbitDestination") != destinationId
            val parentUpdates = buildString {
                if (parentId !in currentParents) append("&addParents=${Uri.encode(parentId)}")
                val obsoleteParents = currentParents.filterNot { it == parentId }
                if (obsoleteParents.isNotEmpty()) {
                    append("&removeParents=${Uri.encode(obsoleteParents.joinToString(","))}")
                }
            }
            if (updateDestination) {
                properties.put("orbitDestination", destinationId)
            }
            if (updateDestination || parentUpdates.isNotEmpty()) {
                driveJsonRequest(
                    "PATCH",
                    "https://www.googleapis.com/drive/v3/files/${Uri.encode(existingId)}?fields=id,appProperties$parentUpdates",
                    accessToken,
                    JSONObject().put("appProperties", properties),
                )
            }
            return existingId
        }

        val metadata = JSONObject()
            .put("name", name)
            .put("mimeType", "application/vnd.google-apps.folder")
            .put("parents", JSONArray().put(parentId))
            .put("appProperties", JSONObject()
                .put("orbitFolderPath", pathKey)
                .put("orbitSourceFolder", sourceFolderId)
                .put("orbitRelativePath", relativePath)
                .put("orbitDestination", destinationId))
        val response = driveJsonRequest(
            "POST",
            "https://www.googleapis.com/drive/v3/files?fields=id,name,mimeType",
            accessToken,
            metadata,
        )
        return response.getString("id")
    }

    private fun findDriveItem(query: String, accessToken: String): JSONObject? {
        val url = "https://www.googleapis.com/drive/v3/files?q=${Uri.encode(query)}" +
            "&fields=files(id,name,mimeType,parents,appProperties)&pageSize=100"
        val response = driveJsonRequest("GET", url, accessToken)
        return response.optJSONArray("files")?.optJSONObject(0)
    }

    private fun driveParentIds(item: JSONObject): List<String> {
        val parents = item.optJSONArray("parents") ?: return emptyList()
        return (0 until parents.length()).mapNotNull { parents.optString(it).takeIf { id -> id.isNotBlank() } }
    }

    private fun listManagedDriveFileIds(
        destinationId: String,
        accessToken: String,
    ): List<String> = retryDriveDns {
        val query = "appProperties has { key='orbitDestination' and value='$destinationId' } and trashed = false"
        val items = mutableListOf<JSONObject>()
        var pageToken: String? = null
        do {
            val page = pageToken?.let { "&pageToken=${Uri.encode(it)}" } ?: ""
            val url = "https://www.googleapis.com/drive/v3/files?q=${Uri.encode(query)}" +
                "&pageSize=1000&fields=nextPageToken,files(id,mimeType,parents,appProperties)$page"
            val response = driveJsonRequest("GET", url, accessToken)
            val files = response.optJSONArray("files") ?: JSONArray()
            for (index in 0 until files.length()) {
                files.optJSONObject(index)?.let(items::add)
            }
            pageToken = response.optString("nextPageToken").takeIf { it.isNotBlank() }
        } while (pageToken != null)

        val folderParents = items
            .filter { it.optString("mimeType") == "application/vnd.google-apps.folder" }
            .associate { it.getString("id") to driveParentIds(it) }
        val backedUpFiles = items.filter {
            it.optString("mimeType") != "application/vnd.google-apps.folder"
        }
        backedUpFiles.filter { file ->
            var layer = driveParentIds(file)
            val visited = mutableSetOf<String>()
            var insideDestination = false
            while (layer.isNotEmpty()) {
                if (destinationId in layer) {
                    insideDestination = true
                    break
                }
                val nextLayer = mutableListOf<String>()
                for (parentId in layer) {
                    if (visited.add(parentId)) nextLayer.addAll(folderParents[parentId].orEmpty())
                }
                layer = nextLayer
            }
            insideDestination
        }.map { it.getString("id") }
    }

    private fun driveJsonRequest(
        method: String,
        url: String,
        accessToken: String,
        body: JSONObject? = null,
    ): JSONObject {
        val connection = (URL(url).openConnection() as HttpURLConnection).apply {
            requestMethod = if (method == "PATCH") "POST" else method
            connectTimeout = 30_000
            readTimeout = 30_000
            setRequestProperty("Authorization", "Bearer $accessToken")
            if (method == "PATCH") setRequestProperty("X-HTTP-Method-Override", "PATCH")
            if (body != null) {
                doOutput = true
                setRequestProperty("Content-Type", "application/json; charset=UTF-8")
            }
        }
        return try {
            if (body != null) connection.outputStream.use { it.write(body.toString().toByteArray()) }
            val status = connection.responseCode
            val text = (if (status in 200..299) connection.inputStream else connection.errorStream)
                ?.bufferedReader()?.use { it.readText() }.orEmpty()
            if (status !in 200..299) error("Google Drive returned $status: $text")
            JSONObject(text)
        } finally {
            connection.disconnect()
        }
    }

    private fun findChildByName(tree: Uri, name: String): Uri? {
        val rootId = DocumentsContract.getTreeDocumentId(tree)
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, rootId)
        contentResolver.query(
            children,
            arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME),
            null, null, null,
        )?.use { cursor ->
            while (cursor.moveToNext()) {
                if (cursor.getString(1) == name) {
                    return DocumentsContract.buildDocumentUriUsingTree(tree, cursor.getString(0))
                }
            }
        }
        return null
    }

    private fun sha256(value: String): String = MessageDigest.getInstance("SHA-256")
        .digest(value.toByteArray()).joinToString("") { "%02x".format(it) }

    private fun JSONObject.toMap(): Map<String, Any?> = keys().asSequence().associateWith { key -> get(key) }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (isWidgetAddIntent(intent)) {
            if (widgetEventSink == null) {
                pendingWidgetAction = true
            } else {
                widgetEventSink?.success("addPassword")
            }
        }
        if (isWidgetPedometerIntent(intent)) {
            if (pedometerWidgetEventSink == null) {
                pendingPedometerAction = true
            } else {
                pedometerWidgetEventSink?.success("openPedometer")
            }
        }
        if (isWidgetDayPlannerIntent(intent)) {
            if (dayPlannerWidgetEventSink == null) {
                pendingDayPlannerAction = true
            } else {
                dayPlannerWidgetEventSink?.success("openDayPlanner")
            }
        }
        if (isWidgetPulseIntent(intent)) {
            if (pulseWidgetEventSink == null) {
                pendingPulseAction = true
            } else {
                pulseWidgetEventSink?.success("openOrbitPulse")
            }
        }
        intent.getStringExtra(EXTRA_OPEN_NOTE_ID_FROM_WIDGET)?.let { noteId ->
            if (notesWidgetEventSink == null) {
                pendingWidgetNoteId = noteId
            } else {
                notesWidgetEventSink?.success(noteId)
            }
        }
        intent.getStringExtra(EXTRA_WIDGET_ROUTE)?.let { route ->
            val payload = mapOf(
                "action" to route,
                "argument" to intent.getStringExtra(EXTRA_WIDGET_ROUTE_ARG),
            )
            if (orbitWidgetsEventSink == null) {
                pendingOrbitWidgetRoute = route
                pendingOrbitWidgetRouteArg = intent.getStringExtra(EXTRA_WIDGET_ROUTE_ARG)
            } else {
                orbitWidgetsEventSink?.success(payload)
            }
        }
    }

    override fun onResume() {
        super.onResume()
        OrbitTimerEngine.reconcile(this)
        PedometerUsageStats.refresh(this)
        PedometerWidgetProvider.updateAll(this)
        OrbitWidgetRenderer.updateService(this, OrbitWidgetService.PEDOMETER)
        sendPedometerSnapshot()
    }

    override fun onPause() {
        stopPedometerSensor()
        stopAudioPlayback()
        super.onPause()
    }

    override fun onSensorChanged(event: SensorEvent?) {
        if (event?.sensor?.type != Sensor.TYPE_STEP_COUNTER || event.values.isEmpty()) return
        PedometerDataStore.recordSensorCount(this, event.values[0].toLong())
        PedometerWidgetProvider.updateAll(this)
        OrbitWidgetRenderer.updateService(this, OrbitWidgetService.PEDOMETER)
        sendPedometerSnapshot()
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_TIMER_NOTIFICATIONS) {
            val result = pendingTimerNotificationResult
            pendingTimerNotificationResult = null
            val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
            if (granted) {
                OrbitTimerNotifications.syncOngoing(this, OrbitTimerStore.read(this))
            }
            result?.success(granted)
            return
        }
        if (requestCode == REQUEST_RECORD_AUDIO) {
            if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
                pendingAudioStartResult?.let(::beginAudioRecording)
            } else {
                pendingAudioStartResult?.error(
                    "microphone_denied",
                    "Allow microphone access to record a voice note.",
                    null,
                )
                pendingAudioStartResult = null
            }
            return
        }
        if (requestCode == REQUEST_MEDIA_PERMISSION) {
            val result = pendingMediaPermissionResult
            pendingMediaPermissionResult = null
            result?.success(hasReadMediaPermission())
            return
        }
        if (requestCode == REQUEST_GEO_MEDIA_PERMISSION) {
            val result = pendingGeoMediaPermissionResult
            pendingGeoMediaPermissionResult = null
            result?.success(hasGeoMediaPermission())
            return
        }
        if (requestCode == REQUEST_CAMERA) {
            val result = pendingCameraPermissionResult
            pendingCameraPermissionResult = null
            if (result != null) {
                val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
                if (granted) {
                    result.success("granted")
                } else {
                    val permanentlyDenied =
                        !shouldShowRequestPermissionRationale(Manifest.permission.CAMERA)
                    result.success(if (permanentlyDenied) "permanentlyDenied" else "denied")
                }
            }
            return
        }
        if (requestCode != REQUEST_ACTIVITY_RECOGNITION) return
        pendingPermissionResult?.success(hasActivityRecognitionPermission())
        pendingPermissionResult = null
    }

    override fun onDestroy() {
        dayPlannerChangeReceiver?.let {
            runCatching { unregisterReceiver(it) }
            dayPlannerChangeReceiver = null
        }
        pulseChangeReceiver?.let {
            runCatching { unregisterReceiver(it) }
            pulseChangeReceiver = null
        }
        orbitWidgetsChangeReceiver?.let {
            runCatching { unregisterReceiver(it) }
            orbitWidgetsChangeReceiver = null
        }
        stopPedometerSensor()
        audioRecorder?.runCatching { stop() }
        audioRecorder?.release()
        audioRecorder = null
        stopAudioPlayback()
        super.onDestroy()
    }

    private fun isWidgetAddIntent(intent: Intent?): Boolean =
        intent?.getBooleanExtra(EXTRA_ADD_PASSWORD_FROM_WIDGET, false) == true

    private fun isWidgetPedometerIntent(intent: Intent?): Boolean =
        intent?.getBooleanExtra(EXTRA_OPEN_PEDOMETER_FROM_WIDGET, false) == true

    private fun isWidgetDayPlannerIntent(intent: Intent?): Boolean =
        intent?.getBooleanExtra(EXTRA_OPEN_DAY_PLANNER_FROM_WIDGET, false) == true

    private fun isWidgetPulseIntent(intent: Intent?): Boolean =
        intent?.getBooleanExtra(EXTRA_OPEN_ORBIT_PULSE_FROM_WIDGET, false) == true

    companion object {
        const val EXTRA_ADD_PASSWORD_FROM_WIDGET =
            "com.orbitvault.app.extra.ADD_PASSWORD_FROM_WIDGET"
        const val EXTRA_OPEN_PEDOMETER_FROM_WIDGET =
            "com.orbitvault.app.extra.OPEN_PEDOMETER_FROM_WIDGET"
        const val EXTRA_OPEN_DAY_PLANNER_FROM_WIDGET =
            "com.orbitvault.app.extra.OPEN_DAY_PLANNER_FROM_WIDGET"
        const val EXTRA_OPEN_ORBIT_PULSE_FROM_WIDGET =
            "com.orbitvault.app.extra.OPEN_ORBIT_PULSE_FROM_WIDGET"
        const val EXTRA_OPEN_NOTE_ID_FROM_WIDGET =
            "com.orbitvault.app.extra.OPEN_NOTE_ID_FROM_WIDGET"
        const val EXTRA_WIDGET_ROUTE = "com.orbitvault.app.extra.WIDGET_ROUTE"
        const val EXTRA_WIDGET_ROUTE_ARG = "com.orbitvault.app.extra.WIDGET_ROUTE_ARG"
        private const val REQUEST_ACTIVITY_RECOGNITION = 2403
        private const val REQUEST_RECORD_AUDIO = 2404
        private const val REQUEST_CAMERA = 2407
        private const val REQUEST_MEDIA_PERMISSION = 2408
        private const val REQUEST_GEO_MEDIA_PERMISSION = 2409
        private const val REQUEST_TIMER_NOTIFICATIONS = 2410
        private const val REQUEST_TIMER_ALARM_SOUND = 2411
        private const val REQUEST_BACKUP_FOLDER = 2405
        private const val REQUEST_DRIVE_AUTHORIZATION = 2406
        private const val DRIVE_FILE_SCOPE = "https://www.googleapis.com/auth/drive.file"
        private val BACKUP_SERVICE_FOLDERS = listOf(
            "Geo-Scrapbook",
            "Notes",
            "Polaroid Camera",
            "Day Planner",
            "Period Tracker",
            "Orbit Pulse",
            "Password Manager",
        )
    }

    private fun requestAudioPermissionAndStart(result: MethodChannel.Result) {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            beginAudioRecording(result)
            return
        }
        if (pendingAudioStartResult != null) {
            result.error("request_in_progress", "A voice recording is already starting.", null)
            return
        }
        pendingAudioStartResult = result
        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST_RECORD_AUDIO)
    }

    private fun beginAudioRecording(result: MethodChannel.Result) {
        pendingAudioStartResult = null
        try {
            val file = File(cacheDir, "orbit-note-${System.currentTimeMillis()}.m4a")
            val recorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                MediaRecorder(this)
            } else {
                @Suppress("DEPRECATION")
                MediaRecorder()
            }
            recorder.setAudioSource(MediaRecorder.AudioSource.MIC)
            recorder.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            recorder.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            recorder.setAudioSamplingRate(22050)
            recorder.setAudioEncodingBitRate(48000)
            recorder.setOutputFile(file.absolutePath)
            recorder.prepare()
            recorder.start()
            audioRecordingFile = file
            audioRecorder = recorder
            result.success(null)
        } catch (error: Exception) {
            audioRecorder?.release()
            audioRecorder = null
            audioRecordingFile?.delete()
            audioRecordingFile = null
            result.error("recording_failed", error.message, null)
        }
    }

    private fun stopAudioRecording(result: MethodChannel.Result) {
        val recorder = audioRecorder
        val file = audioRecordingFile
        audioRecorder = null
        audioRecordingFile = null
        if (recorder == null || file == null) {
            result.error("not_recording", "There is no voice recording in progress.", null)
            return
        }
        try {
            recorder.stop()
            recorder.release()
            if (!file.exists() || file.length() == 0L) {
                file.delete()
                result.error("empty_recording", "The voice note was empty.", null)
            } else {
                result.success(file.readBytes())
                file.delete()
            }
        } catch (error: Exception) {
            recorder.release()
            file.delete()
            result.error("recording_failed", error.message, null)
        }
    }

    private fun playAudio(bytes: ByteArray?, result: MethodChannel.Result) {
        if (bytes == null || bytes.isEmpty()) {
            result.error("audio_missing", "The voice note is empty.", null)
            return
        }
        try {
            stopAudioPlayback()
            val file = File(cacheDir, "orbit-note-playback-${System.currentTimeMillis()}.m4a")
            file.writeBytes(bytes)
            val player = MediaPlayer()
            audioPlaybackFile = file
            audioPlayer = player
            player.setDataSource(file.absolutePath)
            player.setOnCompletionListener { stopAudioPlayback() }
            player.setOnPreparedListener { it.start() }
            player.prepareAsync()
            result.success(null)
        } catch (error: Exception) {
            stopAudioPlayback()
            result.error("playback_failed", error.message, null)
        }
    }

    private fun stopAudioPlayback() {
        audioPlayer?.runCatching { stop() }
        audioPlayer?.release()
        audioPlayer = null
        audioPlaybackFile?.delete()
        audioPlaybackFile = null
    }

    private fun requestActivityRecognitionPermission(result: MethodChannel.Result) {
        if (pendingPermissionResult != null) {
            result.error("request_in_progress", "A permission request is already in progress.", null)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || hasActivityRecognitionPermission()) {
            result.success(true)
            return
        }
        pendingPermissionResult = result
        requestPermissions(
            arrayOf(Manifest.permission.ACTIVITY_RECOGNITION),
            REQUEST_ACTIVITY_RECOGNITION,
        )
    }

    private fun hasActivityRecognitionPermission(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.ACTIVITY_RECOGNITION,
            ) == PackageManager.PERMISSION_GRANTED

    private fun requestCameraPermission(result: MethodChannel.Result) {
        if (
            ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success("granted")
            return
        }
        if (pendingCameraPermissionResult != null) {
            result.error("request_in_progress", "A camera permission request is already in progress.", null)
            return
        }
        pendingCameraPermissionResult = result
        requestPermissions(arrayOf(Manifest.permission.CAMERA), REQUEST_CAMERA)
    }

    /**
     * Opens the installed full camera application with the documented
     * still-image camera intent. No ACTION_IMAGE_CAPTURE fallback is used, so
     * Android never silently swaps in a different capture flow.
     */
    private fun openNativeCameraApp(result: MethodChannel.Result) {
        val intent = Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA)
        val resolved = intent.resolveActivity(packageManager)
        if (resolved == null) {
            result.success(
                mapOf(
                    "launched" to false,
                    "reason" to "no_handler",
                    "message" to
                        "No installed camera app handles Android's full still-image camera intent.",
                ),
            )
            return
        }

        try {
            startActivity(intent)
            result.success(
                mapOf(
                    "launched" to true,
                    "packageName" to resolved.packageName,
                    "activityName" to resolved.className,
                ),
            )
        } catch (error: ActivityNotFoundException) {
            result.success(
                mapOf(
                    "launched" to false,
                    "reason" to "activity_not_found",
                    "message" to "The camera app could not be found on this device.",
                ),
            )
        } catch (error: SecurityException) {
            result.success(
                mapOf(
                    "launched" to false,
                    "reason" to "security_exception",
                    "message" to
                        (error.message
                            ?: "The camera app could not be opened because of a security restriction."),
                ),
            )
        } catch (error: Exception) {
            result.success(
                mapOf(
                    "launched" to false,
                    "reason" to "launch_failed",
                    "message" to (error.message ?: "The camera app could not be opened."),
                ),
            )
        }
    }

    private fun readMediaPermission(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_IMAGES
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }

    private fun hasReadMediaPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, readMediaPermission()) ==
            PackageManager.PERMISSION_GRANTED

    private fun ensureMediaPermission(result: MethodChannel.Result) {
        if (hasReadMediaPermission()) {
            result.success(true)
            return
        }
        if (pendingMediaPermissionResult != null) {
            result.error("request_in_progress", "A media permission request is already in progress.", null)
            return
        }
        pendingMediaPermissionResult = result
        requestPermissions(arrayOf(readMediaPermission()), REQUEST_MEDIA_PERMISSION)
    }

    private fun geoMediaPermissions(): Array<String> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            arrayOf(
                Manifest.permission.READ_MEDIA_IMAGES,
                Manifest.permission.READ_MEDIA_VIDEO,
            )
        } else {
            arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
        }

    private fun hasGeoMediaPermission(): Boolean {
        val permissions = mutableListOf(
            Manifest.permission.READ_MEDIA_IMAGES,
            Manifest.permission.READ_MEDIA_VIDEO,
        )
        if (Build.VERSION.SDK_INT >= 34) {
            permissions.add(Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED)
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            permissions.add(Manifest.permission.READ_EXTERNAL_STORAGE)
        }
        return permissions.any {
            ContextCompat.checkSelfPermission(this, it) ==
                PackageManager.PERMISSION_GRANTED
        }
    }

    private fun ensureGeoMediaPermission(result: MethodChannel.Result) {
        if (hasGeoMediaPermission()) {
            result.success(true)
            return
        }
        if (pendingGeoMediaPermissionResult != null) {
            result.error(
                "request_in_progress",
                "A media permission request is already in progress.",
                null,
            )
            return
        }
        pendingGeoMediaPermissionResult = result
        requestPermissions(geoMediaPermissions(), REQUEST_GEO_MEDIA_PERMISSION)
    }

    private fun openAppSettings(result: MethodChannel.Result) {
        try {
            val intent = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", packageName, null),
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            result.success(true)
        } catch (error: Exception) {
            result.error("settings_unavailable", error.message, null)
        }
    }

    private fun generateVideoThumbnail(path: String, maxWidth: Int): ByteArray? {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(path)
            val frame = retriever.getFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                ?: retriever.getFrameAtTime(1_000_000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                ?: return null
            val rotation = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                ?.toIntOrNull() ?: 0
            val oriented = if (rotation % 360 != 0) {
                val matrix = Matrix().apply { postRotate(rotation.toFloat()) }
                Bitmap.createBitmap(
                    frame,
                    0,
                    0,
                    frame.width,
                    frame.height,
                    matrix,
                    true,
                ).also { if (it !== frame) frame.recycle() }
            } else {
                frame
            }
            val targetWidth = maxWidth.coerceIn(1, 2048)
            val scaled = if (oriented.width > targetWidth) {
                val targetHeight = (
                    oriented.height.toLong() * targetWidth / oriented.width
                ).coerceAtLeast(1L).toInt()
                Bitmap.createScaledBitmap(
                    oriented,
                    targetWidth,
                    targetHeight,
                    true,
                ).also { if (it !== oriented) oriented.recycle() }
            } else {
                oriented
            }
            val output = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.JPEG, 78, output)
            val bytes = output.toByteArray()
            scaled.recycle()
            bytes
        } finally {
            retriever.release()
        }
    }

    /**
     * Finds the newest gallery image added since the camera was opened and
     * returns its bytes so the Polaroid editor can open it automatically.
     *
     * Runs off the main thread: reading a full-resolution camera photo from
     * MediaStore can take long enough to jank or ANR the UI otherwise.
     */
    private fun latestCameraPhoto(sinceMillis: Long, result: MethodChannel.Result) {
        if (!hasReadMediaPermission()) {
            result.success(mapOf("status" to "permission_required"))
            return
        }

        Thread {
            val response = runCatching { queryLatestCameraPhoto(sinceMillis) }
                .getOrElse { error ->
                    mapOf(
                        "status" to "error",
                        "message" to
                            (error.message ?: "The newest photo could not be read."),
                    )
                }
            runOnUiThread { result.success(response) }
        }.start()
    }

    private fun queryLatestCameraPhoto(sinceMillis: Long): Map<String, Any> {
        val collection =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
            } else {
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            }
        val projection = arrayOf(MediaStore.Images.Media._ID)
        // Camera apps publish the MediaStore row a moment after the shutter
        // tap, and DATE_ADDED only has second precision, so allow a small
        // overlap instead of missing a shot taken right at launch.
        val sinceSeconds = (sinceMillis / 1000L) - 10L
        val selection = "${MediaStore.Images.Media.DATE_ADDED} >= ?"
        val selectionArgs = arrayOf(sinceSeconds.toString())
        val sortOrder =
            "${MediaStore.Images.Media.DATE_ADDED} DESC, ${MediaStore.Images.Media._ID} DESC"

        contentResolver.query(
            collection,
            projection,
            selection,
            selectionArgs,
            sortOrder,
        )?.use { cursor ->
            if (!cursor.moveToFirst()) {
                return mapOf("status" to "none")
            }
            val idColumn = cursor.getColumnIndexOrThrow(MediaStore.Images.Media._ID)
            val contentUri =
                ContentUris.withAppendedId(collection, cursor.getLong(idColumn))
            val bytes = contentResolver.openInputStream(contentUri)?.use { it.readBytes() }
            return if (bytes == null || bytes.isEmpty()) {
                mapOf("status" to "empty")
            } else {
                mapOf("status" to "ok", "data" to bytes)
            }
        }
        return mapOf("status" to "none")
    }

    private fun openApplicationSettings(result: MethodChannel.Result) {
        try {
            val intent =
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.parse("package:$packageName")
                }
            startActivity(intent)
            result.success(true)
        } catch (error: Exception) {
            result.error("settings_unavailable", error.message, null)
        }
    }

    private fun openUsageStatsSettings(result: MethodChannel.Result) {
        try {
            startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
            result.success(null)
        } catch (error: android.content.ActivityNotFoundException) {
            result.error("settings_unavailable", error.message, null)
        } catch (error: SecurityException) {
            result.error("settings_unavailable", error.message, null)
        }
    }

    private fun startPedometerSensor(result: MethodChannel.Result) {
        if (!hasStepCounterSensor()) {
            result.error(
                "sensor_unavailable",
                "This device does not provide a hardware step counter.",
                null,
            )
            return
        }
        if (!hasActivityRecognitionPermission()) {
            result.error("permission_required", "Activity recognition permission is required.", null)
            return
        }

        if (liveTracking) {
            result.success(null)
            return
        }

        val sensor = sensorManager.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
        if (sensor == null || !sensorManager.registerListener(
                this,
                sensor,
                SensorManager.SENSOR_DELAY_NORMAL,
            )
        ) {
            result.error("sensor_unavailable", "Could not start the hardware step counter.", null)
            return
        }
        liveTracking = true
        PedometerDataStore.setTracking(this, true)
        OrbitLiveWidgetService.start(this)
        PedometerWidgetProvider.updateAll(this)
        sendPedometerSnapshot()
        result.success(null)
    }

    private fun stopPedometerSensor() {
        if (liveTracking) {
            sensorManager.unregisterListener(this)
            liveTracking = false
        }
        if (PedometerDataStore.snapshot(this).tracking) {
            PedometerDataStore.setTracking(this, false)
            OrbitLiveWidgetService.stop(this)
            PedometerWidgetProvider.updateAll(this)
            sendPedometerSnapshot()
        }
    }

    private fun hasStepCounterSensor(): Boolean =
        sensorManager.getDefaultSensor(Sensor.TYPE_STEP_COUNTER) != null

    private fun sendPedometerSnapshot() {
        pedometerUpdatesEventSink?.success(PedometerDataStore.snapshotMap(this))
    }

    private fun isOrbitVaultAutofillEnabled(): Boolean {
        if (!isAutofillSupportedOnDevice()) return false
        val manager = getSystemService(AutofillManager::class.java) ?: return false
        if (!manager.hasEnabledAutofillServices()) return false
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.P ||
            manager.autofillServiceComponentName?.className == OrbitVaultAutofillService::class.java.name
    }

    private fun isAutofillSupportedOnDevice(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return getSystemService(AutofillManager::class.java)?.isAutofillSupported == true
    }
}
