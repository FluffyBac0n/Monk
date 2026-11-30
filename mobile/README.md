# EuroTrex

Cross-platform Flutter app for Cyprus E4 and Germany E4.

## Current vertical slice

- Android and iOS Flutter targets
- Trail-library home screen with Cyprus E4 first and Germany E4 second
- Riverpod application state and dependency injection
- Firestore stage reader scoped to the selected trail, ordered by route distance
- Transactional SQLite stage cache
- Firestore route-chunk decoding and SQLite elevation cache
- Interactive full-trail elevation profile with touch inspection
- Mapbox Outdoors trail map using the SQLite-cached route geometry
- Tappable stage markers, stage-focused maps, and current-location controls
- Persistent Mapbox Outdoors style and Cyprus E4 corridor downloads for offline maps
- Offline download progress, storage status, retry, and removal controls
- Offline-first stage list
- Reversible trail direction and service-based stage filters
- English, German, and Spanish interface localization
- Persistent metric and imperial measurement preferences
- Empty, loading, error, and download states
- Material 3 light and dark themes

## Run locally

```bash
flutter pub get
flutter run --dart-define-from-file=env.local.json
```

Keep the public Mapbox token in the ignored `env.local.json` file:

```json
{
  "MAPBOX_ACCESS_TOKEN": "pk.your_public_token"
}
```

Always include `--dart-define-from-file=env.local.json` when launching the app on a simulator
or device. Without it, the map screen will show setup instructions instead of map tiles. Do not
commit the token file.

### Simulators with live Firebase reports

Run from `mobile/` with **both** local configuration files (use the Android emulator ID for Android):

```bash
flutter run -d <ios-simulator-id> --dart-define-from-file=env.local.json --dart-define-from-file=firebase-debug.local.json
```

The ignored `firebase-debug.local.json` contains the private
`FIREBASE_APP_CHECK_IOS_DEBUG_TOKEN` and `FIREBASE_APP_CHECK_ANDROID_DEBUG_TOKEN`
registered for local testing in their respective Firebase apps. Do not print,
share, or commit it. Omitting it selects App Attest, which cannot verify an iOS
simulator and causes report uploads to remain saved on the device. On Android,
omitting its debug token selects Play Integrity, which rejects a locally installed
emulator build. Changes to
these build definitions require a full relaunch, not hot reload.

Use this configuration only for local debug builds. Release and profile builds
always use App Attest on iOS and Play Integrity on Android, even if a debug token
is supplied. Keep App Check enforced
for production services.

## Connect Firebase

The app is configured for the `eurotrex` Firebase project on Android and iOS. To regenerate the
configuration after changing platforms or Firebase services, run:

```bash
dart pub global activate flutterfire_cli
flutterfire configure
```

Generated configuration files:

```text
android/app/google-services.json
ios/Runner/GoogleService-Info.plist
lib/firebase_options.dart
```

## Next MVP slice

1. Add trail metadata and download/version records to SQLite.
2. Cache lodgings and richer route markers.
3. Load additional trails into the trail library from Firebase.
4. Add selectable offline detail levels and storage estimates.
5. Synchronize trail progress across map and elevation views.
