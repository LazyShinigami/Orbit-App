# Orbit release manifest

Orbit checks updates only when the user taps **Settings → Application Updates →
Check for updates**. There is no background update polling.

## Publishing a release

1. Build a signed release APK from the single version source in `pubspec.yaml`
   (`version: x.y.z+build`).
2. Upload the APK as a GitHub Release asset (or any stable HTTPS host).
3. Compute the checksum:

   ```powershell
   (Get-FileHash .\app-release.apk -Algorithm SHA256).Hash.ToLower()
   ```

4. Copy `manifest.example.json` to `manifest.json` and fill in:
   - `versionCode` — must equal the APK's version code and be greater than the
     installed build for an update to appear.
   - `versionName` — user-facing version.
   - `apkUrl` — **https** URL; `http` is rejected by the app.
   - `sha256` — 64 lowercase hex characters.
   - `releaseNotes`, `publishedAt`, `mandatory`.
5. Host the manifest at a stable HTTPS URL and build the app with:

   ```powershell
   flutter build apk --release --dart-define=ORBIT_UPDATE_MANIFEST_URL=https://example.com/updates/manifest.json
   ```

## Verification performed by Orbit

- Manifest schema and checksum format.
- Installed `versionCode` vs manifest `versionCode`.
- Download must be HTTPS and return HTTP 200.
- SHA-256 of the downloaded file must match exactly; otherwise the file is
  deleted and nothing is installed.
- Android re-reads the APK archive and checks the package name and version code
  before launching the package installer.
- The user must allow "install unknown apps" for Orbit and confirm the system
  install prompt. Orbit cannot install silently.

## Notes

- Never overwrite an existing release asset; publish a new version.
- Keep the signing key outside the repository.
- A manifest pointing at a new `versionCode` with the same signing key is the
  only supported update path. Changing the signing key requires a user
  reinstall.
