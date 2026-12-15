# Orbit Vault — Refactoring Log

## 2026-12-11 — Baseline

- **Checkpoint:** 0 — project inspection and baseline.
- **Files:** none modified.
- **Verification:** `flutter analyze` → `No issues found` (132 s).
  `flutter test` → 3 tests passed (`widget_test`, `pedometer_dashboard_test`).
- **Notes:** `analyze.txt` / `analyze_output.txt` in the root are stale
  artifacts from an older session; the live analyzer is clean. Left untouched.

## 2026-12-11 — Tracking files

- **Checkpoint:** 1.
- **Files created:** `REFACTOR_PLAN.md`, `REFACTOR_LOG.md`.
- **Changes:** documented architecture, issues and checkpoint list.

## 2026-12-11 — Core constants and collection names

- **Checkpoint:** 2 — data-layer single source of truth.
- **Files created:** `lib/core/constants/firestore_collections.dart`.
- **Files modified:** `lib/data/firestore_notes_repository.dart`,
  `firestore_planner_repository.dart`, `firestore_period_repository.dart`,
  `firestore_pulse_repository.dart`, `firestore_vault_repository.dart`,
  `firestore_pedometer_repository.dart`,
  `lib/services/geo_scrapbook_service.dart`,
  `firestore_backup_service.dart`, `backup_toolkit_service.dart`,
  `drive_backup_service.dart`, `lib/screens/orbit_vault_feature_screen.dart`.
- **Changes:** every hard-coded Firestore collection name now references
  `FirestoreCollections`. Legacy paths (`users/{uid}/notes`,
  `users/{uid}/passwords`) use the named legacy constants. No path, document
  ID or field name changed, so stored data remains compatible.
- **Verification:** `flutter analyze` → `No issues found` (21 s).

## 2026-12-11 — Data-layer cleanup

- **Checkpoint:** 4 — duplication, logging and resource handling.
- **Files modified:** `lib/data/firestore_pedometer_repository.dart`,
  `lib/services/firestore_backup_service.dart`,
  `lib/data/firestore_notes_repository.dart`,
  `lib/data/firestore_vault_repository.dart`.
- **Changes:**
  - `FirestorePedometerRepository.sync` accepts an optional `User` so the
    backup service can pass the authenticated user explicitly.
  - `FirestoreBackupService` now delegates its pedometer sync to that
    repository instead of re-implementing the batched writes.
  - All `print` debug output uses `debugPrint` (kept out of release logging).
- **Verification:** `flutter analyze` clean after the change.
- **Notes:** sync payload fields and 250-record batch size are unchanged.

## 2026-12-11 — Geo-Scrapbook structure

- **Checkpoint:** 3 — UI decomposition and helper separation.
- **Files created:**
  - `lib/screens/geo_memories_tab.dart`
  - `lib/screens/geo_map_tab.dart`
  - `lib/screens/geo_collections_tab.dart`
  - `lib/screens/geo_trails_tab.dart`
  - `lib/screens/geo_discovery_tab.dart`
  - `lib/core/utils/geo_formatters.dart`
- **Files modified:** `lib/screens/geo_scrapbook_screen.dart` (1,858 → 470
  lines, shell only), `geo_scrapbook_widgets.dart` (widgets only),
  `geo_collection_editor_screen.dart`, `geo_import_screen.dart`,
  `geo_memory_viewer_screen.dart`, `lib/models/geo_scrapbook.dart`.
- **Changes:**
  - Each bottom-navigation tab now lives in its own file with public
    `Geo*Tab` widgets; private per-file state classes.
  - Removed the unused `service` parameter from the Memories and Map tabs.
  - Pure formatting/mood/error helpers moved to `core/utils`, with explicit
    imports instead of implicit re-exports.
  - `memoryInCollection` became `geoCoverMemory` in the model layer, matching
    its domain responsibility.
  - `_MapTabState` now disposes its `MapController`.
- **Verification:** `flutter analyze` clean; widget code preserved verbatim
  apart from class visibility, unused parameters and colour constants.

## 2026-12-11 — Theme naming and semantic colours

- **Checkpoint:** 5 — theme consistency.
- **Files modified:** `lib/theme/app_theme.dart`, `lib/app/app.dart`,
  all `lib/screens/geo_*.dart` files.
- **Changes:**
  - `AppTheme.light` renamed to `AppTheme.dark`, which reflects the actual
    dark `ThemeData`.
  - Added semantic geo colours (`success`, `successSoft`, `successMuted`,
    `successSurface`, `danger`, `dangerStrong`) and replaced repeated raw
    hex values in the Geo-Scrapbook screens.
- **Verification:** `flutter analyze` → `No issues found`.

## 2026-12-11 — Geo-Scrapbook local-first import

- **Checkpoint:** 7 — import works without published Firestore rules.
- **Root cause:** `GeoScrapbookService.importDraft` wrote metadata to
  Firestore before finishing, so a `permission-denied` response aborted the
  whole import and surfaced the "Publish the Firestore rules" message.
- **Files modified:** `lib/services/geo_scrapbook_service.dart`,
  `lib/models/geo_scrapbook.dart`, `lib/services/drive_backup_service.dart`,
  `lib/screens/geo_scrapbook_widgets.dart`,
  `lib/screens/geo_memory_viewer_screen.dart`, the five Geo tab files,
  `lib/screens/geo_collection_editor_screen.dart`, `pubspec.yaml`.
- **Changes:**
  - Geo metadata is now stored on the device (`SharedPreferencesAsync`) as the
    source of truth, with a one-time best-effort Firestore refresh.
  - `importDraft` copies media and thumbnails into application support storage,
    records the memory locally, then mirrors to Firestore and uploads to Google
    Drive without letting either failure abort the import.
  - `GeoMemory` carries `localMediaPath` / `localThumbPath`; `GeoThumb` and the
    memory viewer prefer them, falling back to Drive media when present.
  - Collections, trails, discovery and postcard edits read and write the local
    snapshot, so denied rules or an offline device no longer block them.
  - `DriveBackupService` writes the Geo folder from the local snapshot and calls
    `uploadPendingMedia()` so media missed at import time reaches Drive with the
    normal backup. `migrateLegacyMedia` now also reads the local snapshot.
  - Added `path_provider` as a direct dependency (it was already present
    transitively) for the app-support media directory.
- **Verification:** `dart format` (3 files, no changes), `flutter analyze` →
  `No issues found`, `flutter test` → 12/12 passed (3 new local-media tests).
- **Notes:** no Firestore rules, databases or remote resources were changed.
  Firestore and Drive remain best-effort mirrors; local data is unaffected by
  their availability.

## 2026-12-11 — Final verification

- **Checkpoint:** 6.
- **Formatting:** `dart format` run over all modified/new Dart files
  (26 files checked, 13 reformatted). No unrelated files reformatted.
- **Analysis:** `flutter analyze` → `No issues found` (21 s).
- **Tests:** `flutter test` → 9/9 passed, including the new
  `test/geo_formatters_test.dart` covering date/range formatting, error
  mapping and collection-cover selection.
- **Review:** imports checked; no unused imports or dependencies introduced.
  No Firebase rules, databases or deployments touched.
- **Outstanding:** large planner/period/pulse screens remain; kept out of scope
  to avoid behaviour changes.
