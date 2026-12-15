# Orbit Vault — Refactor Progress

Authoritative resume point for the application-wide refactor.

## Current status

| Checkpoint | State |
| --- | --- |
| 0 — Audit + documentation | Complete |
| 1 — Central backup coordinator | Complete |
| 2 — Settings restructure | Complete |
| 3 — Adaptive home | Complete |
| 4 — Navigation standardisation | Complete |
| 5 — Update manifest + Dart client | Complete; live GitHub channel wired |
| 6 — Native installer bridge | Complete (compiled; on-device confirmation not verified) |
| 7 — Background + performance audit | Complete |
| 8 — Backup UX consolidation | Complete |
| 9 — Verification | Complete for format/analyze/tests/APK; device checks blocked |
| 10 — Documentation close-out | Complete |
| 11 — Repository update channel + Drive onboarding | Complete |

## Repository and version

- Repository: <https://github.com/LazyShinigami/Orbit-App>
- Local branch tracks `origin/main`.
- Single version source: `pubspec.yaml` → `version: 1.0.0+1`.
- Installed builds read their version from Android; no version is duplicated in
  Dart.
- Live update channel:
  `https://raw.githubusercontent.com/LazyShinigami/Orbit-App/main/updates/manifest.json`.
  A build can still override it with `--dart-define=ORBIT_UPDATE_MANIFEST_URL`.

## Drive onboarding

- New accounts (account creation within the last 10 minutes and first sign-in
  within 2 minutes of creation) are offered a one-time Google Drive connection.
  Accepting connects Drive and runs the initial backup, creating
  `Orbit App Backup / backup_v0 / <service folders>` through the existing native
  Drive bridge.
- Returning accounts are checked for an existing versioned backup before any
  upload. If Drive is not connected, the prompt only offers to connect and look;
  nothing is uploaded during the check.
- No version is merged, overwritten or deleted by onboarding.
- Each account/device records that the prompt was seen; the user can always
  reconnect or inspect versions in Settings → Backup & Storage.

## Verification (this pass)

- `dart format` on all new/modified Dart files → no changes after the last edit.
- `flutter analyze --no-pub` → **No issues found**.
- `flutter test --no-pub` → **45 tests passed** (5 new onboarding tests, 5
  manifest tests, 3 coordinator tests).
- Debug APK build: see the final command result in this session; the update
  provider and install permission were previously confirmed in the merged
  manifest.
- Merged debug manifest contains `REQUEST_INSTALL_PACKAGES` and the
  `com.orbitvault.app.fileprovider` provider.

## Blockers (must stay honest)

- No Android device attached (`adb devices` empty). The update installer prompt,
  Drive consent screen, widget rendering and notification delivery are not
  device-verified.
- No Google account is available in this environment, so a live Drive backup
  round-trip and version listing were not executed.
- No release signing key is configured; the Gradle release build still uses the
  debug signing config. Do not distribute outside testing until it is replaced.
- No GitHub Release or APK asset has been published. `updates/manifest.json`
  currently describes `1.0.0` (the installed build) and its checksum is a
  bootstrap placeholder; `tool/prepare_release.ps1` replaces it for the next
  release.
- On-device installation of a newer APK cannot be verified without a stable
  signing key and a published asset.

## Exact next action

When a device, Drive test account and release signing key are available:

1. Install the debug APK and confirm the new-account Drive prompt creates
   `Orbit App Backup/backup_v0` with all service folders.
2. Sign out, sign back in on the same device and confirm the returning-account
   check offers the existing backup rather than creating another one.
3. Run `tool/prepare_release.ps1 -Version 1.0.1 -Build 2`, publish the APK asset
   and commit the generated `updates/manifest.json`.
4. On the older installed build, open Settings → Application Updates → Check,
   download, and confirm the SHA-256 and Android install prompt.
5. Re-run `flutter analyze`, `flutter test` and the debug build after any change.
