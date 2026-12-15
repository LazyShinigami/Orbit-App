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
| 5 — Update manifest + Dart client | Complete (manifest URL must be supplied at build time) |
| 6 — Native installer bridge | Complete (compiled; on-device confirmation not verified) |
| 7 — Background + performance audit | Complete |
| 8 — Backup UX consolidation | Complete |
| 9 — Verification | Complete for format/analyze/tests/APK; device checks blocked |
| 10 — Documentation close-out | Complete |

## Verification (this pass)

- `dart format` on all new/modified Dart files → no changes after the last edit.
- `flutter analyze --no-pub` → **No issues found**.
- `flutter test --no-pub` → **39 tests passed** (32 existing + 4 manifest + 3
  coordinator).
- `flutter build apk --debug --no-pub` → **Built**
  `build\app\outputs\flutter-apk\app-debug.apk`. PowerShell still exits `1` on
  Kotlin Gradle Plugin deprecation warnings; the build itself succeeds.
- Merged debug manifest contains `REQUEST_INSTALL_PACKAGES` and the
  `com.orbitvault.app.fileprovider` provider.

## Blockers (must stay honest)

- No Android device attached (`adb devices` empty). The update installer prompt,
  widget rendering and notification delivery are not device-verified.
- No Google account is available in this environment, so a live Drive backup
  round-trip and version listing were not executed.
- No GitHub repository URL or release signing key provided, so commit/push and a
  signed-release end-to-end update remain intentionally blocked.
- `ORBIT_UPDATE_MANIFEST_URL` is empty in this debug build, so the updates
  section correctly reports “Not configured”.

## Exact next action

When a device and Drive test account are available:

1. Connect a device and install the debug APK.
2. Verify Settings → Application Updates → Check reports the installed version
   and the not-configured message.
3. Publish a test manifest + APK on HTTPS, rebuild with
   `--dart-define=ORBIT_UPDATE_MANIFEST_URL=...`, and confirm the verified
   download, SHA-256 rejection path and Android install prompt.
4. Connect Drive and run Backup & Storage → Back up all; confirm a new or merged
   `backup_vN` folder and that older versions remain.
5. Re-run `flutter analyze`, `flutter test` and the debug build after any change.
