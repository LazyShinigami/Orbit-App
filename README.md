# Orbit — Flutter Android utility app

Orbit is a Flutter utility app with Firebase email/password authentication. Its home screen presents Orbit Vault and Pedometer as separate features; the vault stores per-account Firestore password records.

## Open and run

1. Extract the `orbit_vault` folder and open it in Android Studio or VS Code.
2. Install Flutter and Android Studio, then create or start an Android emulator running Android 8 (API 26) or later.
3. In the project folder run `flutter pub get` and then `flutter run`.

The archive includes the Android project and Gradle wrapper. Machine-specific Flutter SDK paths and generated build/cache folders are excluded; Flutter will create those for your environment. The first dependency download needs an internet connection. Once built, the emulator itself can run offline, but Firebase sign-in and cloud sync need internet access.

## Firebase

This app is configured for Firebase project `vaultapp-ba716` and Android application ID `com.orbitvault.app`. Email/password sign-in should be enabled in Firebase Authentication. Firestore rules are in `firestore.rules`; deploy them from this folder with the Firebase CLI:

```sh
firebase login
firebase deploy --only firestore:rules --project vaultapp-ba716
```

The app stores records under `users/{uid}/passwords/{passwordId}`. Firebase options are in `lib/firebase_options.dart`.

Credential values are stored as plaintext fields in Firestore in this version. Firestore encrypts stored data at rest, but the project owner and trusted server-side administrators can access document contents. Avoid using real credentials until a client-side encryption and unlock-key design is added.

## Android Autofill

On Android 8 or later, sign in and open the vault, then tap **Enable** in the Autofill setup card. Android opens its Autofill settings; select **Orbit Vault** to enable it. This is an explicit, user-controlled system setting; Orbit Vault cannot silently take over as the provider. Developer mode, Accessibility permission, overlay permission, and a continuously running background process are not needed.

When a compatible app or Android browser exposes sign-in fields to the Android Autofill framework, Orbit Vault offers matching saved accounts and Android can show its native save prompt after sign-up or a password change. Websites match by domain, including common platform names such as Google, Instagram, Facebook, YouTube, and Netflix. Native apps match only when both the app package and signing certificate match the saved record; a native app credential becomes matchable the first time Android saves it through Orbit Vault. Accepting Android's save prompt stores the credential in the currently signed-in user's Firestore collection.

Autofill performs Firestore work only in response to Android fill/save requests; it does not poll in the background. Reads are scoped to the signed-in user's `ownerUid`. Autofill needs network access to query and save Firestore. Coverage depends on each app/browser exposing compatible fields; clients that do not support Android Autofill cannot be filled or saved by this integration. The integration targets Android only; iOS requires a separate Credential Provider extension and is not included.

## Pedometer and home-screen widget

Pedometer is a separate home-screen feature from Orbit Vault. Its dashboard and Android widget show a step-goal ring alongside steps, distance, and all-app screen time. The first time Pedometer opens, it explains and requests Activity Recognition and Health Connect access; Android's Usage Access settings grant is requested for screen time.

The app listens to Android's low-power step-counter sensor only while Pedometer is open. It does not keep a foreground service running and does not show a persistent notification. On supported Android 14+ devices, Health Connect can collect on-device steps in the background; a best-effort 15-minute WorkManager refresh keeps the widget updated when background Health Connect access is granted. Android may defer these updates, so exact real-time widget updates while the app is closed are not guaranteed. Without Health Connect data to backfill the day, live steps start at the first sensor reading while Pedometer is open.

Screen time is an on-device `UsageStatsManager` estimate and requires Usage Access. Distance uses Health Connect walking distance when available, otherwise a stride-based estimate. No public Nothing-specific step-count API is used.

## Project layout

```text
android/                         Android app and Gradle wrapper
lib/main.dart                    Flutter entry point
lib/app/app.dart                 App setup
lib/auth/                        Authentication and signed-in user state
lib/data/firestore_vault_repository.dart  Firestore CRUD scoped to the signed-in UID
lib/models/                      Vault record model
lib/screens/                     Login, home, Orbit Vault, and Pedometer screens
lib/theme/app_theme.dart         Dark shared theme
lib/widgets/                     Vault and utility app widgets
lib/services/                    Android Autofill and Pedometer bridges
android/app/src/main/kotlin/     Autofill, step sensor, usage stats, and widget code
firestore.rules                  Firestore security rules
firebase.json                    Firebase CLI configuration
pubspec.yaml / pubspec.lock      Flutter dependencies
```
