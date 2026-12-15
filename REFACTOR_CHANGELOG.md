# Orbit Vault — Refactor Changelog

Newest first. Only changes actually applied to the working tree are listed.

## Unreleased — application-wide refactor

### Checkpoint 11 — live repository channel + Drive onboarding

- Wired the default update channel to the repository manifest:
  `updates/manifest.json` at the `LazyShinigami/Orbit-App` `main` branch.
  `--dart-define=ORBIT_UPDATE_MANIFEST_URL` still overrides it.
- Added `updates/manifest.json` for the current `1.0.0+1` build and
  `tool/prepare_release.ps1` to bump the version, build, hash and rewrite the
  manifest without publishing.
- Added `BackupOnboardingService` and `backup_onboarding_dialogs.dart`:
  - new accounts are offered a one-time Drive setup that creates
    `Orbit App Backup/backup_v0` and the service folders through
    `BackupCoordinator`;
  - returning accounts are checked for existing versioned backups before any
    upload;
  - the prompt is recorded per account/device and never overwrites or deletes a
    version.
- Added 5 onboarding tests and a default-channel assertion (45 tests total).

### Checkpoint 10 — documentation close-out

- Added `updates/README.md` and `updates/manifest.example.json` describing the
  release manifest and the exact checksum/version contract.
- Updated `ARCHITECTURE.md` with the implemented backup, update, navigation and
  background models.
- Recorded verification results and remaining device/release blockers in
  `REFACTOR_PROGRESS.md`.

### Checkpoint 9 — verification

- `flutter analyze --no-pub` → no issues.
- `flutter test --no-pub` → 39 tests passed (4 new manifest tests, 3 new
  coordinator tests).
- `flutter build apk --debug --no-pub` → debug APK built successfully.
- Merged manifest confirmed `REQUEST_INSTALL_PACKAGES` and
  `com.orbitvault.app.fileprovider`.
- Fixed three pre-existing `curly_braces_in_flow_control_structures` lints in
  `orbit_wallet_service.dart` exposed by formatting.

### Checkpoint 8 — backup UX consolidation

- Removed the duplicate home-drawer backup orchestration (`_backupAll`).
- The drawer now opens **Settings → Backup & Storage**.
- The misleading “Backup Toolkit · Coming Soon” home card was removed; the real
  toolkit opens from Backup & Storage.
- Period/Pulse restore actions remain service-scoped because they apply
  domain-specific merge logic; they do not create competing backups.

### Checkpoint 7 — background + performance audit

- Added a real “Refresh widgets when Orbit resumes” preference
  (`AppPreferences.resumeWidgetSync`), used by `HomeScreen`.
- Documented the trigger/boundary for pedometer, timer, reminders, widgets and
  sync in `ARCHITECTURE.md`.
- No background service was added and no unrestricted execution is claimed.

### Checkpoint 6 — native installer bridge

- Added `UpdateInstaller.kt`: reads the installed version, re-reads the APK
  archive, checks package name and version code, opens the Android
  “install unknown apps” setting when blocked, and starts the standard
  `ACTION_VIEW` installer through `FileProvider`.
- Added channel `com.orbitvault.app/updates` in `MainActivity`.
- Added `REQUEST_INSTALL_PACKAGES`, the FileProvider provider entry and
  `res/xml/file_paths.xml`.
- No silent installation path exists.

### Checkpoint 5 — update manifest + Dart client

- Added `lib/services/app_update_service.dart`:
  - manifest schema validation (`versionCode`, `versionName`, HTTPS `apkUrl`,
    64-hex `sha256`),
  - installed-version comparison,
  - download to cache with progress,
  - SHA-256 verification and deletion of a mismatched file,
  - normal installer handoff, with blocked/failed states reported honestly.
- Added the Application Updates settings card.

### Checkpoint 4 — navigation standardisation

- Added `lib/core/navigation/service_routes.dart` with one `OrbitService` enum
  and one route builder used by home cards, widget deep links and settings.
- Removed the duplicated `MaterialPageRoute` construction from `HomeScreen`.

### Checkpoint 3 — adaptive home

- Replaced the fixed vertical service stack with `_ServiceGrid`: 2 columns on
  phones, 3 on large tablets/foldables, 4 on wide screens.
- Consolidated the 10 service cards into an explicit `_ServiceSpec` list.
- Removed tilt/offset decoration from the grid for a calmer, scannable layout.

### Checkpoint 2 — settings restructure

- Rebuilt `SettingsScreen` around six sections: Appearance, Backup & Storage,
  Application Updates, Notifications, Performance & Background, About.
- Added `AppPreferences` (text scale + resume widget sync) and applied the text
  scale through `MaterialApp`'s builder.
- Extracted `BackupStorageCard` and `UpdatesCard` under `lib/screens/settings/`.

### Checkpoint 1 — central backup coordinator

- Added `lib/services/backup_coordinator.dart`. It composes the existing
  `FirestoreBackupService` and `DriveBackupService` and returns per-stage
  results, so a failed stage is never reported as success.
- Settings now runs backups through the coordinator.
- Drive version folders remain immutable; merge-latest vs new-version is still
  chosen by the user.

### Checkpoint 0 — audit + documentation

- Replaced `REFACTOR_PLAN.md` with the application-wide scope.
- Added `REFACTOR_PROGRESS.md`, `REFACTOR_CHANGELOG.md`, `ARCHITECTURE.md` and
  `GIT_HISTORY.md`.
- Added ignore rules for keystores, secrets, local archives and stale analyzer
  output.
- Audited the existing Drive/Firestore backup, settings, home navigation and
  background components before changing code.
