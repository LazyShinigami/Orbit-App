# Orbit release manifest

Orbit checks updates only when the user taps **Settings → Application Updates →
Check for updates**. There is no background update polling and no silent
installation.

## Production channel

The default channel is the manifest committed to this repository:

```
https://raw.githubusercontent.com/LazyShinigami/Orbit-App/main/updates/manifest.json
```

A build can override it without code changes:

```powershell
flutter build apk --release --dart-define=ORBIT_UPDATE_MANIFEST_URL=https://example.com/updates/manifest.json
```

The committed `manifest.json` currently describes the first `1.0.0` build. Its
`sha256` is a bootstrap placeholder because the installed build is already
`versionCode 1`, so no download is attempted until a newer version is
published. `tool/prepare_release.ps1` replaces it with the real checksum of the
next release.

## Publishing a release

1. Bump the single version source in `pubspec.yaml` (`version: x.y.z+build`).
   The `+build` component is the Android `versionCode`.
2. Build a release APK signed with the **same key** as the installed app.
3. Compute the checksum:

   ```powershell
   (Get-FileHash .\app-release.apk -Algorithm SHA256).Hash.ToLower()
   ```

4. Upload the APK as a GitHub Release asset named
   `orbit-vault-<version>.apk`.
5. Set `updates/manifest.json`:
   - `versionCode` — the APK's version code; must be greater than the installed
     build for an update to appear.
   - `versionName` — user-facing version.
   - `apkUrl` — **https** URL; `http` is rejected by the app.
   - `sha256` — 64 lowercase hex characters.
   - `releaseNotes`, `publishedAt`, `mandatory`.
6. Commit `pubspec.yaml` and `updates/manifest.json`, then push.

The helper does steps 1–3 and 5 without publishing:

```powershell
powershell -ExecutionPolicy Bypass -File tool/prepare_release.ps1 `
  -Version 1.0.1 -Build 2 -ReleaseNotes "Bug fixes and faster widget sync."
```

## Verification performed by Orbit

- Manifest schema and checksum format.
- Installed `versionCode` vs manifest `versionCode`.
- Download must be HTTPS and return HTTP 200.
- SHA-256 of the downloaded file must match exactly; otherwise the file is
  deleted and nothing is installed.
- Android re-reads the APK archive and checks the package name and version code
  before launching the package installer.
- The user must allow “install unknown apps” for Orbit and confirm the system
  install prompt. Orbit cannot install silently.

## Notes

- Never overwrite an existing release asset; publish a new version.
- Keep the signing key outside the repository.
- Changing the signing key requires a user reinstall; Android will refuse to
  update over a different signature.
- The current Gradle release config uses the debug signing config. Replace it
  with a private release keystore before distributing builds outside testing.
