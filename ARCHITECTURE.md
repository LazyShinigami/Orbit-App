# Orbit Vault — Architecture

## 1. Layers

| Layer | Location | Responsibility |
| --- | --- | --- |
| Bootstrap | `lib/main.dart`, `lib/app/` | Firebase init, widget-request notifiers, `MaterialApp`, auth gate, app preferences |
| Auth | `lib/auth/` | Firebase Auth boundary and `AuthUserProvider` |
| Core | `lib/core/` | Firestore collection names, navigation routes, pure utilities |
| Models | `lib/models/` | Immutable domain models and (de)serialisation |
| Data | `lib/data/` | Local-first repositories plus Firestore sync |
| Services | `lib/services/` | Drive, backup, updates, notifications, widgets, media, domain logic |
| UI | `lib/screens/`, `lib/widgets/` | Feature screens, settings sections and reusable widgets |
| Theme | `lib/theme/` | Palette and component themes |
| Android | `android/app/src/main/kotlin/com/orbitvault/app/` | Widgets, autofill service, timer engine, camera/audio, Drive bridge, update installer |

State management stays deliberately small: `provider` supplies the
authenticated user and app preferences; screens own local state and use
`StreamBuilder` where a Firestore stream is required. No new state framework is
introduced by the refactor.

## 2. Microservices

- Vault / autofill (`vault`, `passwords`)
- Notes (`notes`, legacy `users/{uid}/notes`)
- Pedometer (Health Connect plus native step widget store)
- Day Planner (`planner`)
- Period Tracker (`periodCycles`, `periodLogs`)
- Orbit Pulse (`pulseHabits`, `pulseGoals`, `pulseLogs`)
- Orbit Timer (native engine + local store)
- Orbit Wallet (local JSON wallet document + widget snapshot)
- Geo-Scrapbook (`geoMemories`, `geoCollections` + device-local media)
- Polaroid camera / collections (device media)
- Widgets: 22 general Orbit widgets, 4 timer widgets, 5 wallet widgets

### 2.1 Display names

User-facing labels use short service names; storage identifiers, Firestore
collection paths, Drive folder names, SharedPreferences keys and Kotlin/Flutter
class names keep their original values so existing data and backups stay valid.

| Display name | Service | Preserved identifiers |
| --- | --- | --- |
| Vault | Password vault / autofill | `vault`, `passwords` |
| Stride | Pedometer | `pedometer`, `PedometerDataStore` |
| Scribble | Notes | `notes` |
| Daybook | Day Planner | `planner`, `Day Planner` folder |
| Bloom | Period Tracker | `periodCycles`, `periodLogs`, `Period Tracker` folder |
| Ritual | Orbit Pulse | `pulseHabits`, `pulseGoals`, `pulseLogs`, `Orbit Pulse` folder |
| Tempo | Orbit Timer | native engine, `Orbit Timer` classes |
| Tally | Orbit Wallet | wallet JSON document, wallet widgets |
| Atlas | Geo-Scrapbook | `geoMemories`, `geoCollections`, `Geo-Scrapbook` folder |
| Snaps | Polaroid camera / collection | device media, Polaroid gallery |

Firestore path constants live in
`lib/core/constants/firestore_collections.dart`.

## 3. Backup architecture

### 3.1 Existing components (audited before refactor)

- `GoogleDriveService`
  - `connect()` / `disconnect()` / `verify()` / `loadConnection()`.
  - Stores only connection metadata (email, version name, timestamps) in
    per-user `SharedPreferences`; access tokens stay in memory.
  - `prepareBackup(mergeLatest:)` creates or reuses a `backup_vN` folder and
    returns `DriveBackupLayout` with one folder per service.
  - `inspectVersions()` lists existing version folders; versions are never
    deleted.
  - `uploadFile()` / `uploadBytes()` upload into a service folder.
- `DriveBackupService`
  - Single Drive writer. Uploads `backup_metadata.json` per service into the
    resolved service folder, plus media for Polaroid/Geo.
  - Writes an index and never overwrites an older version folder.
  - Exposes `restorePeriodTracker` and `restoreOrbitPulse`.
- `FirestoreBackupService`
  - Live Firestore flush and per-service counts. Delegates pedometer writes to
    `FirestorePedometerRepository`.
- `BackupToolkitService` + `backup_toolkit_screen.dart`
  - Separate Storage Access Framework watcher for user-selected device folders.
  - Logs uploaded file metadata under `backupLogs/{uid}/files`.
  - Does **not** replace DriveBackupService; it is an optional mirror tool.
- `drive_backup_dialog.dart`
  - Asks merge-latest vs new-version when a backup already exists.

### 3.2 Duplication and gaps found

1. Home drawer (`_backupAll`) and Settings each orchestrate Firestore + Drive
   separately, including their own merge/new-version prompts. This is the main
   duplication.
2. The Backup Toolkit home card says "COMING SOON" while the screen exists,
   which is inaccurate.
3. No single result object describes both backup phases.
4. No in-app update mechanism exists at all.

### 3.3 Implemented target

- `lib/services/backup_coordinator.dart` is the only UI-facing entry point. It:
  - resolves Drive connection/versions,
  - lets the caller decide merge vs new version,
  - runs `FirestoreBackupService` then `DriveBackupService`,
  - returns per-stage outcomes without claiming success for a failed stage.
- `lib/screens/settings/backup_storage_card.dart` is the canonical UI.
- Home and service-level "back up" actions delegate to the coordinator/Settings.
- Version folders remain immutable; the coordinator only ever requests a merge
  or a new version.
- Period Tracker and Orbit Pulse keep their domain-specific restore buttons
  (`DriveBackupService.restorePeriodTracker` / `restoreOrbitPulse`) because the
  merge rules are service-specific. They are read-only restore paths and never
  create a competing backup writer.

### 3.4 First-run and returning-account behaviour

- `BackupOnboardingService` decides whether the signed-in account is new
  (Firebase `creationTime` and first `lastSignInTime` fall inside a short
  window) or returning.
- New accounts are invited once to connect Drive. Accepting runs the existing
  coordinator with `mergeLatest: false`, which creates
  `Orbit App Backup / backup_v0 / <service folders>` through the native Drive
  bridge.
- Returning accounts are inspected for existing `backup_vN` folders before any
  upload. If Drive is not connected, the prompt only offers to connect and
  check; the check uploads nothing.
- The seen marker is stored in per-user `SharedPreferences`. Onboarding never
  merges, overwrites or deletes a version.

## 4. Update architecture

- `AppUpdateService` (Dart):
  - Default manifest URL:
    `https://raw.githubusercontent.com/LazyShinigami/Orbit-App/main/updates/manifest.json`.
  - `--dart-define=ORBIT_UPDATE_MANIFEST_URL` overrides the channel.
  - Validates `versionCode`, `versionName`, `apkUrl`, `sha256`.
  - Compares against the installed version obtained from the native channel.
  - Downloads to cache, verifies SHA-256, then asks the native bridge to install.
- `com.orbitvault.app/updates` (Kotlin, `MainActivity` + `UpdateInstaller`):
  - `getInstalledVersion` returns `versionName` and `versionCode`.
  - `verifyAndInstall` checks the archive package name and `versionCode` with
    `PackageManager.getPackageArchiveInfo`, then starts the standard
    `ACTION_VIEW` installer through a `FileProvider` URI.
- The user always sees and confirms the Android install prompt.
- `tool/prepare_release.ps1` bumps `pubspec.yaml`, builds, hashes and rewrites
  `updates/manifest.json`; it never publishes a release.

## 5. Background strategy (audit)

| Component | Trigger | Mechanism | Limit / honesty note |
| --- | --- | --- | --- |
| Pedometer | Health Connect reads + widget refresh | `PedometerPlatformService`, native `PedometerDataStore`, widget providers | Android may throttle background health reads; widgets show the last synced value |
| Orbit Timer | Exact alarms | `AlarmManager` + `OrbitTimerAlarmReceiver`, boot receiver | Requires exact-alarm permission; no continuous background polling |
| Planner/Pulse/Period reminders | Scheduled local notifications | `flutter_local_notifications` + timezone, boot receiver | Delivery depends on OS battery policy; not guaranteed exact |
| Widgets | `AppWidgetProvider` updates, date/time/boot broadcasts | Native renderers + Flutter-driven snapshots | No unrestricted background execution |
| Widget/sync | App start, resume, explicit edits | `OrbitWidgetSyncService.syncAll()` and per-service merge | Foreground-driven; user can disable resume sync in Settings |
| Drive backup | Explicit user action only | Foreground Dart + native Drive bridge | No background auto-upload |

## 6. Navigation model

- Home is the single shell with an adaptive service grid (2 columns on phones,
  3–4 on larger widths).
- Multi-section services keep bottom navigation (Wallet, Period, Geo,
  Timer); single-purpose services push a plain route.
- `lib/core/navigation/service_routes.dart` provides one place for service
  routes so home grid, settings and widget deep links stay consistent.

## 7. Settings map

| Section | Implementation |
| --- | --- |
| Appearance | `SettingsScreen` + `AppPreferences` (text scale) |
| Backup & Storage | `lib/screens/settings/backup_storage_card.dart` + `BackupCoordinator` |
| Application Updates | `lib/screens/settings/updates_card.dart` + `AppUpdateService` |
| Notifications | `SettingsScreen` summary of each service's reminder ownership |
| Performance & Background | `SettingsScreen` + `AppPreferences.resumeWidgetSync` |
| About | `SettingsScreen` + native installed version |

## 8. Release/update artefacts

- `updates/manifest.json` — live channel committed to `main`.
- `updates/manifest.example.json` — schema example.
- `updates/README.md` — release and verification procedure.
- `tool/prepare_release.ps1` — bump, build, hash and manifest rewrite; does not
  publish.
- Build-time override: `--dart-define=ORBIT_UPDATE_MANIFEST_URL=...`.
- There is no background update polling and no silent installation capability.
