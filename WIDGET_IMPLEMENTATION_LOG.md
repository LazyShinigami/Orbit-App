# Orbit Vault - Widget Implementation Log

Chronological implementation record. Timestamps are local working time.

## 2026-12-11 - Checkpoint 0: inspection

- Inspected `AndroidManifest.xml`, old widget providers, layouts, info XML,
  `MainActivity`, `PedometerDataStore`, and the existing Flutter widget
  services/repositories.
- Existing widgets: Add Password, Pedometer, Note, Day Planner, Orbit Pulse.
- Existing pattern: Flutter pushes JSON to native preferences, native renders
  RemoteViews and queues mutations, Flutter merges on resume.
- Decided to reuse all existing repositories and sync paths.
- No files modified.

## 2026-12-11 - Checkpoint 1: shared native foundation

- Created `OrbitWidgetKind` registry covering all 22 approved widgets.
- Created `OrbitWidgetStore` for account snapshots, per-instance config,
  mutations and pedometer session state.
- Created `OrbitWidgetProvider`, 22 provider subclasses and
  `OrbitWidgetIntents`.
- Created `OrbitWidgetRenderer` with responsive list, metric, live, week, note,
  cycle and photo templates.
- Created shared drawables, eight layout templates, widget strings and 22
  `appwidget-provider` info XML files.
- Added a generic per-instance config activity.

## 2026-12-11 - Checkpoint 2: interaction and synchronisation

- Added `lib/services/orbit_widget_bridge.dart` with one method channel and one
  event channel.
- Added `lib/services/orbit_widget_sync_service.dart`:
  - pushes vault, pedometer, notes, planner, period, habits, geo and Polaroid
    snapshots from the existing repositories;
  - consumes planner, habit and period mutations into the existing
    repositories so offline queues and Firestore sync still apply.
- Added unified channels to `MainActivity` and widget route extras.
- Wired `HomeScreen` lifecycle: initial sync, resume sync, sync after returning
  from each feature screen, mutation merge on change, sign-out clearing.
- Added focused route handling for vault, vault add/copy, notes, new note,
  planner, period, habits, pedometer, Geo and Polaroid.

## 2026-12-11 - Checkpoint 3: Notes and Day Planner

- N1/N2/N3 render pinned/recent notes in note and list templates.
- D1 toggles planner tasks from RemoteViews through the shared mutation queue.
- D2 shows today's completion/focus; D5 renders a seven-day task overview.
- Notes screen gained a focused `openNew` path for N3 quick capture.

## 2026-12-11 - Checkpoint 4: Habits and Period

- H1 toggles or skips habits, H2/H5 show completion and streak metrics, H4
  renders a seven-day check-in chart.
- PT1 shows cycle status, PT2 prediction, PT3 provides one-tap start/flow/mood
  quick logging.
- Period widgets use summary-only content and never show symptom notes.

## 2026-12-11 - Checkpoint 5: Pedometer

- PD1 shows live steps while tracking; PD4 shows a live session timer.
- PD2 shows today's steps/distance/screen time; PD5 shows seven-day history.
- Added `OrbitLiveWidgetService` with a low-importance foreground notification,
  step sensor, restart on boot when a session is active, and a stop action.
- Starting/stopping live tracking from Flutter now starts/stops the same
  foreground service.

## 2026-12-11 - Checkpoint 6: Geo-Scrapbook and Polaroid

- G2 lists recent local-first memories; G3 shows memory/place/country/
  collection totals.
- Added `PolaroidGalleryService` for app-private recent/favourite Polaroid
  copies.
- Saving a Polaroid now records a private copy and refreshes PC1/PC3 without
  exposing media publicly.

## 2026-12-11 - Checkpoint 7: Password Vault

- P4 shows titles/usernames only and never a password.
- COPY starts `OrbitVaultAuthActivity`, which requires device credentials when
  the device has a secure lock, then opens the focused vault screen with the
  selected entry.
- Vault screen copies the requested password once and shows a confirmation.
- Added FOREGROUND_SERVICE permissions and registered all new receivers,
  activities and the live service in the manifest.

## 2026-12-12 - Checkpoint 8: replacement and cleanup

- Kept the old providers registered as a compatibility path. Existing
  placements continue to work while the new widgets are verified. No old data
  or configuration was deleted.
- New widgets read the same underlying repositories, so no user record
  migration is required; old cached widget data remains untouched.
- Old provider removal is intentionally deferred until a physical-device pass
  confirms every new widget.

## 2026-12-12 - Checkpoint 9: verification

- `flutter analyze --no-pub`: no issues.
- `flutter test`: 12 tests passed.
- Android debug Kotlin compilation: `:app:compileDebugKotlin` BUILD SUCCESSFUL
  (Gradle 9.3.1 / AGP 9, offline). Only pre-existing deprecation warnings and
  plugin Kotlin warnings were emitted.
- Manifest audit: 22 new provider classes registered, 22 info XML files, eight
  layout templates; all widget XML parsed and every referenced `ow_*` id and
  widget drawable exists.
- Widget failures are retried: a mutation that cannot be applied is restored to
  the native queue by `OrbitWidgetBridge.restoreMutations`.
- Outstanding device checks: launcher resize behaviour, credential prompt,
  reboot restore, live-session battery and per-launcher previews.

## Files created

### Native

- `android/app/src/main/kotlin/com/orbitvault/app/widgets/OrbitWidgetKind.kt`
- `.../OrbitWidgetStore.kt`
- `.../OrbitWidgetIntents.kt`
- `.../OrbitWidgetProvider.kt`
- `.../OrbitWidgetProviders.kt`
- `.../OrbitWidgetRenderer.kt`
- `.../OrbitWidgetConfigActivity.kt`
- `.../OrbitVaultAuthActivity.kt`
- `.../OrbitLiveWidgetService.kt`

### Resources

- Eight `res/layout/orbit_widget_*.xml` templates.
- Eight `res/drawable/orbit_widget_*.xml` backgrounds/chips/actions/placeholder.
- `res/values/orbit_widgets.xml`.
- 22 `res/xml/orbit_widget_<kind>_info.xml` provider definitions.

### Flutter

- `lib/services/orbit_widget_bridge.dart`
- `lib/services/orbit_widget_sync_service.dart`
- `lib/services/polaroid_gallery_service.dart`

## Files modified

- `android/app/src/main/AndroidManifest.xml`
- `android/app/src/main/kotlin/com/orbitvault/app/MainActivity.kt`
- `lib/screens/home_screen.dart`
- `lib/screens/notes_screen.dart`
- `lib/screens/vault_screen.dart`
- `lib/screens/orbit_vault_feature_screen.dart`
- `lib/screens/polaroid_editor_screen.dart`

## Decisions

- One native renderer and one store instead of 22 duplicated widget stacks.
- Native caches only disposable summaries; all real data remains in existing
  repositories.
- Only PD1/PD4 use a continuously running foreground service.
- Vault copy requires device credentials; passwords never reach RemoteViews.
- Old widget removal is deferred to avoid breaking existing placements before
  device verification.

## RemoteViews inflation fix

- Symptom: launchers showed "Can't load widget" for most widgets.
- Cause: every template used a plain `<View>` as the accent bar. RemoteViews
  rejects plain `android.view.View` (`Class not allowed to be inflated`), which
  was confirmed in logcat while the Nothing launcher inflated
  `orbit_widget_metric`.
- Fix: replaced the accent `<View>` with `<ImageView>` in all eight widget
  templates and in the legacy `pedometer_widget_tall.xml` /
  `pedometer_widget_wide.xml` layouts.
- Verified: rebuilt and reinstalled the debug APK, then triggered
  `com.orbitvault.app.widgets.REFRESH` on the connected device; logcat showed no
  `InflateException`, `Class not allowed`, `Render failed` or
  `Fallback failed` entries.

## Widget picker previews

- Symptom: widget picker showed no useful preview.
- Cause: providers only had `android:previewLayout`; OEM launchers may ignore
  it, and the shared dark template inherits launcher text colours, so the
  static preview could render blank.
- Fix: generated seven template preview PNGs under `res/drawable-nodpi`,
  attached `android:previewImage` to all 22 provider info XMLs and removed
  `android:previewLayout` so the bitmap is always used.
- Verified: `aapt2 dump xmltree` reports `previewImage` on 22/22 providers, the
  seven PNGs are packaged, and `dumpsys appwidget` lists all 22 Orbit providers.
- Rebuilt and reinstalled the debug APK.

## Obsolete widget registrations removed

- `AndroidManifest.xml` no longer registers `AddPasswordWidgetProvider`,
  `PedometerWidgetProvider`, `NoteWidgetProvider`, `DayPlannerWidgetProvider`,
  `OrbitPulseWidgetProvider`, `NoteWidgetConfigureActivity` or
  `DayPlannerTaskActivity`.
- Deleted the five obsolete app-widget info XML files. The manifest now has
  exactly 22 `android.appwidget.provider` entries, matching the 22 approved
  kinds.
- The legacy Kotlin classes/layouts remain on disk but are unreachable from the
  launcher. They are retained until the approved widgets pass a device pass
  because `MainActivity` still calls helper methods on two of them; deleting
  them now would require a wider, unrelated refactor.
- Re-ran `flutter build apk --debug` after the removal to confirm the
  resource/manifest change compiles.

## Independent-data verification

- Confirmed read path: `OrbitWidgetSyncService.syncAll()` reads only the
  existing repositories and pushes summaries via `OrbitWidgetBridge` into
  `OrbitWidgetStore` private preferences.
- Confirmed write path: only planner toggle, habit state and period logging
  queue mutations; `consumeMutations()` applies them to
  `FirestorePlannerRepository`, `FirestorePulseRepository` and
  `FirestorePeriodRepository` with `saveLocal()` + `sync()`, then refreshes the
  snapshot.
- Confirmed all other taps are route intents and create no widget-only records.
- Confirmed PD1/PD2/PD4/PD5 read `PedometerDataStore`, the same store Flutter
  uses, and PD4 toggles that shared store rather than a parallel session.
- Confirmed account switch/sign-out wipe snapshots (`prepareForUser`, `clear`).
- Conclusion: widgets do not own data; they own disposable projections.

## Corrected behaviour-gap audit

The earlier flag list was incomplete. Full status by approved widget:

- Faithful: H1, PT1, PD1, PD4, and the capture action of N1.
- Partial/mismatched: P4 (no favourite flag), PD5 (steps only), PD2 (today
  metric, not a week grid), H2 (aggregate streak), H5 (focus metric, week map is
  on H4), D1 (list, not live timeline), D2 (read-only), D5 (no gap
  calculation), PT2 (prediction, symptoms are on PT3), PT3 (quick log, no
  calendar), G2 (recent, not "on this day"), G3 (stats, no capture deep link).
- Unsupported app features, flagged rather than fabricated: N2 interactive
  checklist, N3 pinned notes, H4 routine runner, P4 favourites.
- Polaroid collection added later: PC1/PC3 now show the photo alone and tapping
  opens the in-app collection; PC3 favourites are editable there.

No passwords are present in snapshots; vault copy still requires device
credentials before Flutter reads the credential.

## 2026-12-12 - Polaroid collection and image-only widget

- Added `PolaroidCollectionScreen`: saved Polaroids are grouped by month, can
  be opened full-screen, marked as favourites and captured from the collection.
  The home Polaroid card now opens this collection instead of jumping straight
  into the camera.
- Favourite changes go through `PolaroidGalleryService` and then refresh the
  native PC1/PC3 snapshots, so the existing live photo frame has real data.
- Redesigned `orbit_widget_photo.xml` so PC1/PC3 show only the Polaroid image:
  no service/status label, caption, date or action row. Tapping the photo opens
  the in-app collection.
- Regenerated the photo picker preview to match the image-only widget.
- Verified `flutter analyze --no-pub`, `flutter test` (24 passed), debug APK
  build, install and PC1/PC3 refresh with no RemoteViews errors.

## 2026-12-13 - Premium service-specific widget redesign

Rebuilt the widget presentation around a premium, service-specific visual
system while keeping the same 22 registrations, snapshots, routes and
interactions.

### New shared foundation

- Added service gradient surfaces for vault, notes, planner, period, habits,
  geo and pedometer in dark and light, plus the cream Polaroid surface.
- Added dark/light row, chip and monogram drawables and eight vector service
  icons.
- Added `OrbitWidgetArt`: segmented rings with centred values, rounded bar
  charts, dot-line timelines, intensity heatmaps and rounded photo collages,
  all rendered to bitmaps for RemoteViews.
- Replaced the old template renderer with per-kind dispatch that reads the real
  launcher size and selects compact, medium, tall, expanded or wide
  composition. Charts are regenerated at fixed internal resolution.

### Layout assignment (all 22)

- P4 -> `orbit_widget_vault`.
- PD1/PD4 -> `orbit_widget_pedometer_live`; PD2 -> `orbit_widget_ring_metric`;
  PD5 -> `orbit_widget_week_chart`.
- N1/N3 -> `orbit_widget_note`; N2 -> `orbit_widget_notes_list`.
- D1 -> `orbit_widget_service_list`; D2 -> `orbit_widget_planner_focus`;
  D5 -> `orbit_widget_week_chart`.
- PT1/PT2 -> `orbit_widget_period`; PT3 -> `orbit_widget_service_list`.
- H1 -> `orbit_widget_service_list`; H2/H5 -> `orbit_widget_ring_metric`;
  H4 -> `orbit_widget_week_chart`.
- G2 -> `orbit_widget_geo`; G3 -> `orbit_widget_geo_stats`.
- PC1/PC3 -> image-only `orbit_widget_photo`.
- Updated `OrbitWidgetKind` initial/preview layouts and every provider info
  XML's `initialLayout`.

### Behaviour preserved

- Vault copy still goes through `OrbitVaultAuthActivity`; no password is placed
  in a snapshot or RemoteViews payload.
- Planner toggle, habit check-in/skip and period logging still apply
  optimistically and queue mutations for Flutter.
- Notes, Geo and Polaroid still honour per-instance selection.
- PD1/PD4 still use the shared walking session and live update service.
- Polaroid still shows only the photo and opens the in-app collection.
- Period data remains local and account-scoped.

### Picker previews

- Generated eight premium service previews (`orbit_widget_preview_vault`,
  `_notes`, `_planner`, `_period`, `_habits`, `_geo`, `_pedometer`,
  `_polaroid`) and mapped every info XML to its service preview, so all 22
  picker entries show a branded, non-blank tile.

### Verification

- `flutter analyze --no-pub`: no issues.
- `flutter test --no-pub`: 24 passed.
- `flutter build apk --debug --no-pub`: built `app-debug.apk`. PowerShell
  still reports exit code 1 because Gradle writes the KGP warning to stderr; the
  build itself succeeded.
- Responsive pass added size ladders so compact widgets hide rows, rings,
  detail strips and charts instead of clipping: 1 row from 120 dp up to 4 rows
  from 380 dp, list rings at 190 dp, metric rings at 220 dp, details at 270 dp
  and charts at 310 dp. A rebuilt APK after this pass also succeeded.
- First build caught three Kotlin errors in the new renderer (a `Long` colour
  literal and two `JSONArray.isEmpty()` calls); fixed and rebuilt successfully.
- On-device install, all-22 provider refresh, resizing and logcat inspection
  could not run because `adb devices` showed no attached device.
