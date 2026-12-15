# Orbit Vault - Android Home-Screen Widget Replacement Plan

## Objective

Replace the five ad-hoc widgets with the 22 approved Orbit Vault widgets. The
new widgets share one responsive, theme-aware, interactive native foundation
and reuse the app's existing repositories, models, offline queues and Firestore
sync instead of creating a second data layer.

## Approved widgets

| Service | Widgets |
| --- | --- |
| Password Vault | P4 |
| Pedometer | PD1, PD2, PD4, PD5 |
| Notes | N1, N2, N3 |
| Day Planner | D1, D2, D5 |
| Period Tracker | PT1, PT2, PT3 |
| Orbit Pulse (habits) | H1, H2, H4, H5 |
| Geo-Scrapbook | G2, G3 |
| Polaroid Camera | PC1, PC3 |

## Checkpoints

| # | Checkpoint | Status |
| --- | --- | --- |
| 0 | Inspection and migration planning | Complete |
| 1 | Shared widget foundation | Complete |
| 2 | Shared interaction and synchronisation layer | Complete |
| 3 | Notes and Day Planner | Implemented; N2/N3/D2/D5 interaction gaps flagged |
| 4 | Habit and Period Tracker | Implemented; H4/H5/PT2/PT3 gaps flagged |
| 5 | Pedometer | Implemented; PD1/PD4 faithful, PD2/PD5 partial |
| 6 | Geo-Scrapbook and Polaroid Camera | Implemented; Polaroid collection browsing/favourites added; G2/G3 gaps flagged |
| 7 | Password Manager | Implemented; P4 shows all accounts, no favourite flag |
| 8 | Replacement and cleanup | Registrations removed — launcher exposes exactly 22; legacy sources unregistered but retained until device pass |
| 9 | Final verification | Analyze/tests/build pass; premium redesign build pass; device interaction pass outstanding (no adb device attached) |

## Architecture

### Native

- `OrbitWidgetKind`: one registry for the 22 kinds, their service, accent,
  layout template, minimum sizes and provider class.
- `OrbitWidgetStore`: single account-scoped SharedPreferences store for
  per-service snapshots, per-instance configuration, widget mutations and the
  pedometer walking session.
- `OrbitWidgetProvider` plus 22 tiny subclasses: one launcher entry per widget,
  shared update/resize/delete/action logic.
- `OrbitWidgetRenderer`: renders all templates (`LIST`, `METRIC`, `LIVE`,
  `WEEK`, `NOTE`, `CYCLE`, `PHOTO`) from the current launcher dimensions.
- `OrbitWidgetIntents`: PendingIntent factory for focused routes, row actions,
  device-credential authentication and live-session control.
- `OrbitWidgetConfigActivity`: per-instance theme and selection (note, memory,
  Polaroid) configuration.
- `OrbitVaultAuthActivity`: device-credential confirmation before a vault
  password can be copied.
- `OrbitLiveWidgetService`: the only continuously updating background service.
  It owns live pedometer steps/timer while a walk is tracking and stops with the
  walk.

### Flutter

- `OrbitWidgetBridge`: unified `com.orbitvault.app/orbit-widgets` method channel
  and `.../events` event channel.
- `OrbitWidgetSyncService`: builds compact snapshots from the existing local
  repositories, pushes them to native, and applies native mutations back
  through those same repositories (which retain their Firestore sync and
  offline queues).
- `PolaroidGalleryService`: app-private Polaroid collection, browsable in
  `PolaroidCollectionScreen` and used by PC1/PC3; the full Polaroid still goes
  to the phone gallery and is never exposed publicly.

### Data contract

Flutter pushes one JSON snapshot per service:

- `password`: account id, title, username, category (never a password)
- `pedometer`: steps, distance, goal, tracking and availability flags
- `notes`: id, title, preview, updated time
- `planner`: today key, per-day tasks, seven-day summary
- `period`: phase, cycle day, prediction, averages, logged-today flag
- `habits`: today's habits and state, totals, streak, goal, seven-day summary
- `geo`: recent memories and aggregate place/country/collection counts
- `polaroid`: recent and favourite private image paths

The native layer only caches these summaries. It never becomes a second source
of truth.

## Responsiveness

Every widget reads `OPTION_APPWIDGET_MIN/MAX_WIDTH` and `HEIGHT` on each update.
Visible rows, detail columns, text sizes and live stats change with the real
dimensions. Per-instance configuration is stored as `config_<appWidgetId>`, so
resizing or rebooting never loses theme or selection, and multiple instances of
one kind can show different notes, memories or Polaroids.

## Interaction model

- Planner row: toggle task completion immediately in the snapshot and queue the
  mutation for the repository.
- Habit row: cycle/skip state immediately and queue it.
- Period quick log: start period, flow or mood, queued and privacy-preserving.
- Pedometer live widget: start/stop the foreground walking service.
- Vault: show titles/usernames only; tapping COPY requires device credentials,
  then opens the focused vault screen that copies the selected password.
- Notes, Geo, Polaroid, Planner and Period detail taps open focused feature
  screens, not a generic app home.

## Privacy and battery

- Passwords never enter widget snapshots, RemoteViews or logs.
- Vault copy is gated by device credentials.
- Period widgets expose only a concise cycle summary.
- Snapshot data is app-private, cleared on account switch and sign-out.
- No widget except PD1/PD4 runs a continuous timer or sensor; all others update
  from repository snapshots, date changes, resize events or explicit refreshes.

## Verification strategy

- `flutter analyze` and `flutter test`.
- Kotlin/Android debug compilation through Gradle.
- Manifest/resource cross-checks for all 22 providers, info XML and layouts.
- On-device pass still recommended for launcher resize, credential prompt,
  reboot restore and live-session battery behaviour.
- No Firebase rules, databases or remote resources are modified.

## Obsolete widget removal (registration layer)

The launcher no longer exposes any pre-existing widget. The manifest now
registers exactly 22 providers, all of them the approved Orbit widgets.

Removed registrations:

- `AddPasswordWidgetProvider`
- `PedometerWidgetProvider`
- `NoteWidgetProvider`
- `DayPlannerWidgetProvider`
- `OrbitPulseWidgetProvider`
- `NoteWidgetConfigureActivity` / `DayPlannerTaskActivity`

Removed provider metadata: `add_password_widget_info.xml`,
`pedometer_widget_info.xml`, `note_widget_info.xml`, `planner_widget_info.xml`,
`orbit_pulse_widget_info.xml`.

The obsolete Kotlin provider sources and their layouts are still on disk but are
no longer exported or listed. They are retained deliberately until the 22
widgets pass a physical-device launcher pass; deleting them also removes native
helper methods still called by `MainActivity` and would need a wider refactor.
They cannot appear in the widget picker because they have no manifest receiver.

## No independent widget data — verified

Decision: widgets must never own data. Verified end to end:

1. **Read path.** Flutter derives every snapshot from the existing repositories
   (`FirestoreNotesRepository`, `FirestorePlannerRepository`,
   `FirestorePulseRepository`, `FirestorePeriodRepository`,
   `FirestoreVaultRepository`, `GeoScrapbookService`,
   `PolaroidGalleryService`) in `OrbitWidgetSyncService.syncAll()` and pushes it
   through `OrbitWidgetBridge.updateSnapshot()` to
   `OrbitWidgetStore.saveSnapshot()`.
2. **Native storage.** Snapshots live only in app-private
   `orbit_widgets_v1` SharedPreferences and are overwritten on every sync.
   `prepareForUser()` wipes all snapshots when the Firebase uid changes and
   `clear()` wipes them on sign-out. They are disposable caches, not records.
3. **Write path.** Only three services accept mutations:
   `planner` toggle, `habits` state and `period` logging. Each is applied
   optimistically to the snapshot, queued in the same private preferences, then
   consumed by `OrbitWidgetSyncService.consumeMutations()`, which calls
   `saveLocal()` + `sync()` on the real repository and re-pushes the snapshot.
4. **No silent second store.** Every other widget tap is a navigation intent
   (`openRoute`), so it cannot create a widget-only record. There is no widget
   database, no widget Firestore collection and no widget-only model.
5. **Pedometer.** PD1/PD2/PD4/PD5 read `PedometerDataStore`, the same native
   store the Flutter pedometer screen reads through
   `PedometerPlatformService`. PD4 start/stop changes that shared store; it does
   not keep a parallel session.
6. **Vault.** Snapshots contain title, username and category only. Passwords are
   read by Flutter after device-credential confirmation, never by the widget.

Residual limitation: `consumeMutations()` intentionally handles only the three
mutation types above. If a future widget queues an unsupported service, the
mutation is dropped rather than persisted natively. Current widgets do not
queue any other type.

## Approved-widget behaviour status

Faithful to the approved intent:

- H1 Daily Habit Board — check in / skip today.
- PT1 Cycle Overview — phase, cycle day and next period.
- PD1 Live Step Dashboard — live steps and distance.
- PD4 Walking Session — start/stop timer and session stats.
- N1 Quick Capture (capture action) — opens a new note.

Partial or mismatched — displayed, but the approved interaction is not fully
implemented:

- P4 Favourite Accounts Launcher — shows all accounts; no favourite flag exists.
- PD5 Activity Insights — weekly step bars only.
- PD2 Weekly Activity Grid — shows today's metric, not a weekly grid.
- H2 Streak Monitor — completion and active streak, not per-habit streaks.
- H5 Weekly Consistency Map — shows a focus-streak metric; weekly data is on H4.
- D1 Live Daily Timeline — task list with times and toggle, not a live timeline.
- D2 Quick Task Manager — read-only focus metric; cannot add a task from it.
- D5 Schedule Gap Finder — week task counts, no gap calculation.
- PT2 Quick Symptom Logger — shows the next-period prediction; symptom logging
  lives on PT3.
- PT3 Cycle Calendar — quick-log list, no calendar view.
- G2 On This Day — recent memories, no same-day-in-history filter.
- G3 Quick Memory Capture — travel stats; no direct new-memory deep link.

PC1 and PC3 now render the Polaroid alone, with no service label, status,
caption, date or action row. Tapping either opens the in-app Polaroid collection.
PC3 can show favourites because `PolaroidCollectionScreen` now exposes the
existing `setFavourite` action.

Not supported by the app at all (flagged, not invented):

- N2 Interactive Checklist — notes have no widget-togglable checklist items.
- N3 Pinned Notes Board — notes have no pinned state.
- H4 Routine Runner — the app has no routine runner.
- P4 favourites — vault entries have no favourite flag.

## Widget picker previews

The picker previously relied only on `android:previewLayout`. On several
launchers that renders as a blank or near-blank tile because the template uses a
dark background with default text colours inherited from the launcher theme.

Fix:

- Generated premium service preview PNGs in `res/drawable-nodpi/`:
  `orbit_widget_preview_vault`, `_notes`, `_planner`, `_period`, `_habits`,
  `_geo`, `_pedometer`, `_polaroid`. Each one mirrors the real redesign:
  segmented vault rows, an editorial paper note, planner ring and timeline,
  rose cycle ring with metrics, habit heatmap, photographic geo hero, pedometer
  rings plus bars, and a clean Polaroid frame.
- Every one of the 22 provider info XMLs sets `android:previewImage` to the
  preview for its service, so all four pedometer widgets share the fitness art
  and all three notes widgets share the editorial art.
- Removed `android:previewLayout` so every launcher version (including OEM
  pickers that ignore it) uses the guaranteed bitmap preview.
- Verified with `aapt2 dump xmltree` that all 22 compiled providers contain
  `previewImage`, and that all eight PNGs are packaged. `dumpsys appwidget`
  shows all 22 providers registered.

## Visual refinement (premium redesign)

The widgets were rebuilt around a service-specific visual language rather than
seven generic templates. The 22 registrations, data sources, interactions,
persistence and resize behaviour are unchanged.

### A shared premium foundation

- Layered gradient surfaces per service: `orbit_widget_bg_<service>_dark` and
  `_light` for vault (purple/indigo), notes (warm paper/amber), planner
  (blue/navy), period (rose), habits (green), geo (teal) and pedometer (blue),
  plus a cream Polaroid surface.
- Shared row, chip and monogram surfaces in dark and light so contrast stays
  correct with every accent.
- Eight custom service icons (`orbit_widget_ic_*`) replace the single template
  glyph, and `ow_accent` is a restrained 20 dp rule rather than a top border.
- Typography now leads: an 18 sp bold title, a 10 sp secondary line, a 9 sp
  letter-spaced service label and an 8 sp status. Chart and detail text is
  sized for the nearest launcher cells.

### Real composition, not scaled templates

- `OrbitWidgetArt` draws each visualisation to a bitmap because RemoteViews
  cannot host a custom canvas: segmented progress rings with centred values,
  rounded bar charts with weekday labels, dot-line timelines, intensity
  heatmaps, and rounded photo collages.
- Password Vault (`P4`): account rows with monogram badges, usernames and a
  per-row `COPY` chip. Copy still routes through device-credential
  authentication; no password text is ever placed in a RemoteViews payload.
- Notes (`N1`, `N3`): an editorial paper card with title, body preview, edited
  date and a single action. `N2` is a recent-notes shelf with paragraph leads.
- Day Planner (`D1`, `D2`, `D5`): `D1` pairs a completion ring with a timed
  row list and DONE/UNDO toggles; `D2` is an intention card with next-up
  detail; `D5` uses a dot-line week timeline.
- Period (`PT1`, `PT2`, `PT3`): rose segmented cycle rings, cycle-day and
  prediction centres, and metric columns. `PT3` keeps the private quick-log
  rows. Period content stays local and account-scoped.
- Habits (`H1`, `H2`, `H4`, `H5`): `H1` combines a ring with check-in rows;
  `H2`/`H5` pair a ring with a seven-day heatmap; `H4` is a full consistency
  heatmap.
- Geo-Scrapbook (`G2`, `G3`): `G2` leads with a real saved photo hero, place
  and date; `G3` uses a four-photo collage with memory, place, country and
  collection metrics. Photos come from the existing `imagePath` thumbnails.
- Pedometer (`PD1`, `PD2`, `PD4`, `PD5`): large fitness rings for daily steps
  and walking sessions, distance/screen-time/goal metrics, and a seven-day bar
  chart. `PD1`/`PD4` still own start/stop and live updates only while tracking.
- Polaroid (`PC1`, `PC3`): the approved image-only frame. The photo fills the
  card with no service label, caption, date or action row, and a tap opens the
  in-app Polaroid collection.

### Responsive behaviour

- Each renderer reads the real launcher options and chooses content by size:
  at roughly 2x2 the card keeps the headline/service chrome, one action and the
  top metric; at 2x3/4x2 it adds rows and the ring; at 4x3 and larger it adds
  the detail strip and chart. Wide instances keep the ring beside the copy
  instead of stacking it.
- Concrete thresholds: a list card shows 1 row from 120 dp, 2 rows from 260 dp,
  3 from 320 dp and 4 from 380 dp. The list ring appears at 190 dp. Metric
  rings appear at 220 dp, the detail strip at 270 dp and charts at 310 dp.
  Week-chart titles drop below 150 dp so the chart keeps the space.
- Compositions change, not just scale: compact instances drop to the ring or
  headline plus one action, while expanded instances add rows, metrics and
  charts. Resize keeps every tap target reachable, and zero-row compact cards
  suppress the empty-state copy so they never imply missing data.
- Charts are regenerated at a fixed internal resolution and scaled with
  `fitXY`, so widening a widget increases the number of visible bars/labels
  rather than stretching thin text.

### Verification

- `flutter analyze --no-pub` reports no issues.
- Debug APK builds successfully (`assembleDebug`) with the new renderer, art
  generator and layouts.
- All 22 info XMLs point at the redesigned layouts and the eight premium
  preview PNGs.
- On-device install, provider refresh and logcat inspection are outstanding
  because no adb device is currently attached (previously the connected phone
  was PIN-locked).

## Unresolved / follow-up

- Physical-device pass for resize, interactions, reboot restore, account switch,
  vault credential prompt and PD1/PD4 battery use. No adb device was attached at
  the end of the redesign; earlier the connected phone was PIN-locked.
- Run `flutter test` once the device pass begins; the redesign changed native
  Kotlin and resources, so the existing 24 Dart tests are unaffected but should
  be rerun with the device build.
- Delete the unregistered legacy provider sources once that pass completes.
- Launcher-specific preview clipping and exact cell sizing.
