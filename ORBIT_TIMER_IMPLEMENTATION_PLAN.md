# Orbit Timer - Implementation Plan

## Objective

Add a complete Orbit Timer microservice to the existing Orbit Vault Flutter app:
saved presets, concurrent timestamp-based sessions, queues, history, four Android
home-screen widgets, and native notification controls. The native engine is the
single source of truth so Flutter, widgets and notifications cannot diverge.

## Architecture decision

- `OrbitTimerStore` (Kotlin) owns presets, categories, queues, sessions, history
  and per-widget configuration in private SharedPreferences JSON.
- `OrbitTimerEngine` (Kotlin) performs every action, computes remaining time
  from wall-clock/elapsed timestamps, completes timers exactly once, drives
  queues, schedules alarms, posts notifications and refreshes widgets.
- `com.orbitvault.app/timer` MethodChannel exposes the engine to Flutter.
  `com.orbitvault.app/timer/events` streams change events for UI refresh.
- Flutter renders the UI and calls the same engine. No Dart-owned countdown or
  parallel timer storage.
- `AlarmManager` wakes a receiver at the next completion; ongoing notifications
  use chronometer countdown so no polling service is required. A boot receiver
  restores schedules.
- Four widget providers (`T1`-`T4`) call the engine directly from PendingIntent
  broadcasts and use RemoteViews chronometers for live countdowns.

## Data model

- Category: id, name, accent, builtIn.
- Preset: id, name, seconds, description, emoji, categoryId, accent, favourite,
  sound, vibrate, createdAt, updatedAt.
- Queue: id, name, autoAdvance, favourite, stages[], timestamps.
- Queue stage: id, name, seconds, instructions.
- Session: id, presetId, queueId, name, emoji, categoryId, accent,
  configuredSeconds, state, endAtWall, endElapsed, anchorElapsed,
  remainingAtPause, startedAt, completedAt, notifyId, instructions,
  autoAdvance, stageIndex, stageCount, queueName.
- History: completed/stopped snapshot with name, durations, timestamps, status.

## Checkpoints

| # | Checkpoint | Status |
| --- | --- | --- |
| 0 | Project inspection and plan/log | COMPLETED |
| 1 | Models, persistence, CRUD | COMPLETED (code written) |
| 2 | Shared timestamp timer engine | COMPLETED (code written) |
| 3 | Flutter application UI | COMPLETED (code written) |
| 4 | Notifications, alarms, permissions | COMPLETED (code written) |
| 5 | Four Android widgets | COMPLETED (code written) |
| 6 | Reliability and lifecycle | COMPLETED (code written) |
| 7 | Visual refinement | COMPLETED (code written) |
| 8 | Final verification | COMPLETED (build/analyze/test; device pass blocked) |

## Feature status

- Preset CRUD, categories, favourites, duplicate, search/filter/sort: implemented.
- Concurrent independent sessions, same preset multiple times: implemented.
- Start/pause/resume/stop/reset/±1/±5: implemented.
- Timestamp accuracy across process/reboot/clock changes: implemented (elapsed + wall fallback, boot receiver, reconciliation).
- Sequential queues, auto/manual, skip/restart/edit stage: implemented.
- History with repeat/save-as-preset: implemented.
- Timers/Presets/Queues/History UI and editors: implemented.
- Ongoing grouped notifications with controls: implemented.
- Completion notification, sound/vibration, dismiss/restart: implemented.
- T1 dashboard, T2 launcher, T3 single, T4 queue widgets: implemented.
- Widget config, multiple instances, responsive composition: implemented.
- Light/dark Midnight Studio styling: implemented.

## Files

Existing files to modify:
- `lib/screens/home_screen.dart` (feature card + native route).
- `lib/main.dart` only if a route handoff is required.
- `android/app/src/main/AndroidManifest.xml` (receivers, permissions).
- `android/app/src/main/kotlin/com/orbitvault/app/MainActivity.kt`
  (MethodChannel/EventChannel registration).

New Flutter files:
- `lib/models/orbit_timer.dart`
- `lib/services/orbit_timer_service.dart`
- `lib/screens/orbit_timer_screen.dart`
- `lib/screens/timer_preset_editor_screen.dart`
- `lib/screens/timer_session_screen.dart`
- `lib/screens/timer_queue_editor_screen.dart`

New Kotlin files under `android/app/src/main/kotlin/com/orbitvault/app/timer/`:
- `OrbitTimerStore.kt`
- `OrbitTimerEngine.kt`
- `OrbitTimerNotifications.kt`
- `OrbitTimerReceivers.kt`
- `OrbitTimerWidgets.kt` (renderers, providers and config activity)

New resources:
- `res/layout/orbit_timer_widget_t1..t4.xml`
- `res/xml/orbit_timer_widget_t1..t4_info.xml`
- `res/drawable/orbit_timer_*` surfaces/icons/previews
- manifest receiver entries.

## Verification plan

- `flutter analyze --no-pub`
- `flutter test --no-pub`
- `flutter build apk --debug --no-pub`
- Native unit reasoning for state transitions; widget action audit.
- Device pass blocked if no adb device is attached.

## Known issues

- Exact-alarm delivery depends on the user granting the special access on
  Android 12+; fallback is inexact in Doze. Countdown display remains accurate
  because it is timestamp-based.
- Ongoing-notification countdown uses the system chronometer, so it updates
  without a permanent foreground service. Completion still requires the alarm
  receiver; Doze may delay an alert.
- Physical-device verification is pending because no adb device was attached
  during the previous widget pass.

## Next task

No implementation work remains. Optional device pass when an adb device is
attached: install the debug APK, add T1-T4 widgets, run two overlapping sessions,
lock the screen, reboot to confirm alarm restoration, and grant POST_NOTIFICATIONS
and exact-alarm access to verify notification controls and on-time completion.
