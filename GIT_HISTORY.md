# Orbit Vault — Git History Preparation

## State

- The working directory is a Git repository tracking
  <https://github.com/LazyShinigami/Orbit-App> (`origin/main`).
- The repository was provided by the user and the local tree already tracked
  `origin/main` before this pass.
- Commits and pushes are now allowed for this refactor. No release, tag or APK
  asset has been published.

## Intended repository shape

```
orbit_vault/
  lib/                     Flutter app
  android/                 Android host, widgets, services
  assets/                  Fonts and static assets
  test/                    Unit/widget tests
  docs: ARCHITECTURE.md, REFACTOR_*.md, *_IMPLEMENTATION_*.md
  firebase.json, firestore.rules, .firebaserc
```

## Ignore rules

`.gitignore` already excludes Flutter/Dart build output, `.dart_tool/`,
IntelliJ files and widget previews. The refactor adds exclusions for local
signing material, keystores, environment files and ad-hoc archive copies so no
secret or large blob is committed accidentally.

Never commit:

- `*.keystore`, `*.jks`, `key.properties`, `*.pem`, `*.p12`
- `.env*`, `google-services.json` if it contains private project material not
  meant for the repository
- `build/`, `.dart_tool/`, `.gradle/`, `.idea/`
- `orbit_vault_pre_rebuild_*.zip` and other ad-hoc backups
- `.tmp-appdata/`, `.widget_preview/`

## Suggested first commits (when authorised)

1. `chore: add repository ignore rules and architecture docs`
2. `refactor(backup): add central backup coordinator and settings surface`
3. `feat(updates): add verified release manifest and installer flow`
4. `refactor(home): adaptive service grid and shared routes`
5. `feat(backup): add first-run Drive setup and returning-account check`
6. `docs: background strategy and refactor close-out`

## Pre-commit checklist

- `dart format --output=none --set-exit-if-changed lib test`
- `flutter analyze --no-pub`
- `flutter test --no-pub`
- `flutter build apk --debug --no-pub`
- Confirm no keystore, token, service-account JSON or `.env` is staged.
- Confirm `pubspec.yaml` `version:` is the single version source.
