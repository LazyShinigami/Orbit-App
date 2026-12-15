# Orbit Vault — Application-Wide Refactor Plan

> This plan supersedes the earlier, narrower refactor recorded in
> `REFACTOR_LOG.md`. The earlier pass (collection constants, Geo-Scrapbook
> split, theme naming, local-first geo import) is complete and must remain
> intact.

## Goal

Refactor Orbit end to end for consistent UX and maintainable architecture while
preserving every microservice, every stored data set and every existing
integration. The refactor is incremental, audit-first and reversible.

## Hard constraints

- Preserve Firebase Auth, Google OAuth, Firestore collections, local databases,
  SharedPreferences keys, wallet JSON, widget snapshots and every microservice
  entry point.
- Never delete or overwrite an existing Drive backup version silently.
- Never duplicate a Drive/OAuth integration, and never change OAuth scopes
  blindly.
- Never claim silent APK installation, fabricated progress, a successful
  backup/update, or unrestricted background execution.
- Do not publish releases, deploy Firestore rules, expose signing keys/secrets,
  commit or push until explicitly instructed.
- One authoritative version source: `pubspec.yaml` (`version:`) mirrored to
  Android through Flutter's Gradle plugin.

## Checkpoints

| # | Checkpoint | Deliverable |
| --- | --- | --- |
| 0 | Audit + documentation | `REFACTOR_PLAN.md`, `REFACTOR_PROGRESS.md`, `REFACTOR_CHANGELOG.md`, `ARCHITECTURE.md`, `GIT_HISTORY.md` |
| 1 | Central backup coordinator | `BackupCoordinator` wraps the existing Firestore + Drive services; service actions delegate to it |
| 2 | Settings restructure | One Settings surface with Appearance, Backup & Storage, Application Updates, Notifications, Performance & Background, About |
| 3 | Adaptive home | Replace the vertical service stack with a responsive grid plus one shared service spec |
| 4 | Navigation standardisation | Shared `ServiceRoutes` helper; consistent push/pop and widget-request handling |
| 5 | Update manifest + Dart client | `AppUpdateService`: manifest fetch, semver/versionCode compare, APK download, SHA-256 verification, package check |
| 6 | Native installer bridge | Android channel `com.orbitvault.app/updates`, FileProvider, verified package metadata, normal package-installer Intent |
| 7 | Background + performance audit | Documented strategy for pedometer, timers, reminders, widgets, sync; real user-facing background controls |
| 8 | Backup UX consolidation | Home/drawer/service backup entries delegate to Settings → Backup & Storage; no competing flows |
| 9 | Verification | `dart format`, `flutter analyze`, `flutter test`, debug APK build, manifest checks |
| 10 | Documentation close-out | Changelog, progress resume point, git history preparation |

## Non-goals

- No rewrite of wallet, timer, planner, period, pulse, geo or notes domain
  logic.
- No new state-management framework; keep Provider plus local widget state.
- No new cloud backend. Update delivery uses a static release manifest and
  GitHub Releases downloads.
- No changes to Firestore rules or Firebase project settings.

## Update delivery model

1. A signed release publishes `updates/manifest.json` alongside the APK.
2. The manifest is versioned and contains `versionCode`, `versionName`,
   `apkUrl`, `sha256`, `releaseNotes`, `mandatory`, `publishedAt`.
3. The app fetches the manifest, compares `versionCode` with the installed
   package, downloads the APK to cache, verifies SHA-256, asks Android to
   verify the archive package name, then launches the standard
   `ACTION_VIEW` package installer. The user always confirms installation.
4. No silent install, no background elevation, no bypass of Android prompts.

## Backup model

- `DriveBackupService` remains the single Drive writer and keeps every
  version folder (`backup_vN`) immutable once created.
- `FirestoreBackupService` remains the live Firestore flush.
- `BackupCoordinator` is the only entry point used by UI; it runs both phases,
  reports honest per-stage results and never marks a stage successful unless
  the underlying service returned success.
- Settings → Backup & Storage owns connect/disconnect, backup now, version
  listing, legacy migration and the optional Backup Toolkit.
