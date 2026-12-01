# Android Release Checklist

## Internal testing artifact — 1 December 2026

- Prepared **1.0.0 (6)** for `com.eurotrex.e4`; Play Console All app bundles verified highest uploaded code **5** before building.
- Payment-enabled release with the existing Android RevenueCat SDK key, sandbox entitlement support for Internal testing, and production Play Integrity.
- Signed AAB: `build/releases/1.0.0+6/EuroTrex-1.0.0+6.aab`. Signature/upload-certificate match, BILLING permission, all required ABIs, 16 KB ZIP/ELF alignment, embedded public SDK key and absence of simulator credentials verified.
- Release notes, validation, checksum, R8 mapping and source/QA summary retained alongside the AAB.
- Current QA: 344 shared tests, 46 Android native cases and 46 iOS cases passed; analysis clean. Fixed offline-controller refresh when switching trails. Real Android checkout remains unverified because emulator billing was unavailable.
- **Not uploaded:** user requested the build for Internal testing upload. Existing Internal testing build 5 remains active.

## Billing-enabled internal testing artifact — 27 November 2026

- Prepared **1.0.0 (5)**, package `com.eurotrex.e4`, using a build override.
  The user's Play Console screenshot confirmed active build 4; other tracks
  and draft version codes were not independently inspected.
- Upload file: `build/releases/1.0.0+5/EuroTrex-1.0.0+5.aab`.
- Configured the supplied Google Play public RevenueCat SDK key in ignored
  `commerce.local.json`. This artifact enables commerce and sandbox purchases
  for **Internal testing only**. Google Play product setup remains pending.
- Final bundle includes `com.android.vending.BILLING` and the configured
  Android public key in all app ABIs. The archived build 4 lacks billing permission.
- Bundletool validation, existing upload-certificate match, non-debuggable
  manifest, all required ABIs, 16 KB alignment, and absence of configured
  simulator credentials passed. Release attestation remains Play Integrity.
- Current QA evidence: 318 shared tests and 14 Android native commerce/map
  tests passed; the subsequent homepage arrow fix passed its affected test
  and analysis. An additional 16 attestation/purchase-controller tests passed
  while preparing this bundle. Actual Google Play checkout remains untested.
- Retained validation, billing checks, checksum, mapping, release notes and a
  non-secret build configuration summary beside the bundle.
- **Not uploaded.** Ready for the user's manual Internal testing upload.
  Confirm version code 5 is unused before upload. Complete product linking,
  license tester configuration and Play-installed device testing afterward.

## Internal testing artifact — 22 November 2026

- Signed and verified candidate: **1.0.0 (4)**, package `com.eurotrex.e4`.
- Build used an explicit version override; `pubspec.yaml` remains `1.0.0+3`.
- Upload file: `build/releases/1.0.0+4/EuroTrex-1.0.0+4.aab`.
- Bundletool validation, upload-certificate match, non-debuggable manifest,
  required ABIs, 16 KB ZIP/ELF alignment and absence of configured simulator
  credentials passed. Production releases retain Play Integrity.
- Validation, checksum, source-file hashes, mapping and release notes are
  retained alongside the AAB.
- QA: 290 shared tests; nine distinct Android native GPS/map/report scenarios;
  nine distinct iOS scenarios; permission/service recovery checked; analysis clean.
- **Not uploaded.** The user requested the AAB for manual upload. The highest
  Play version code could not be checked with the available account; confirm
  code 4 is unused before uploading to the existing internal track.
- Physical-device GPS/photo/production-attestation testing remains outstanding.

Earlier entries below are historical, not the status of this candidate.

## Internal testing update - 15 October 2026

The current release candidate is **1.0.0 (3)** for `com.eurotrex.e4`.
The previous recorded testing release was `1.0.0 (2)`. Confirm the highest
uploaded version code in Play Console before uploading this candidate. If code
3 has already been used, increment the number and rebuild.

Prepared artifacts (relative to `mobile/`):

- `build/releases/1.0.0+3/EuroTrex-1.0.0+3.aab` - signed App Bundle,
  90,025,813 bytes.
- `build/releases/1.0.0+3/release-notes.txt` - tester release notes.
- `build/releases/1.0.0+3/mapping.zip` - retained release deobfuscation mapping.
- `build/releases/1.0.0+3/validation.json` and `SHA256SUMS.txt` - verified
  package/version, signing certificate, compatibility and artifact checksum.

Verification completed:

- [x] All 243 shared Flutter unit/widget tests and localization checks passed.
- [x] All 11 Android native checks passed on the Pixel 8 API 36 emulator.
- [x] All 11 iOS native checks passed on the iPhone 17 Pro simulator.
- [x] Static analysis passed with no issues.
- [x] Signed release App Bundle built using the current Mapbox configuration.
- [x] Google bundletool validation passed; JAR signature verified and matched
      the existing upload keystore.
- [x] Version name `1.0.0`, version code `3`, minimum API 24, target API 36,
      non-debuggable application and ARM64/ARMv7/x86-64 libraries verified.
- [x] Bundle requests 16 KB ZIP alignment; all included 64-bit native library
      load segments support 16 KB pages.
- [x] Private simulator App Check debug credentials are absent from the bundle.
      Release builds select Play Integrity on Android.
- [x] Existing production photo-upload rules can read report ownership in
      Firestore; a complete live photo submission and privacy check passed.
- [ ] Confirm the highest version code already uploaded to Play Console.
- [ ] Upload to the existing **Internal testing** track and roll out to the
      existing tester group. The currently connected browser Google account
      does not have access to EuroTrex's Play developer account.
- [ ] Install/update through Google Play on a tester's physical phone and check
      a report with a photo, so production Play Integrity is exercised.

Repeatable publication steps:

1. In Play Console, check **Test and release > Latest releases and bundles**
   and choose a version code above every previous upload. Update
   `mobile/pubspec.yaml`.
2. From `mobile/`, run
   `flutter build appbundle --release --dart-define-from-file=env.local.json`.
   Allow the normal package/plugin refresh, particularly after integration
   tests; skipping it can leave the generated test-plugin registration in a
   release build. Do not pass `firebase-debug.local.json` to a release build.
3. Verify the package/version, upload signature and 16 KB compatibility. Retain
   the App Bundle, checksum, release notes and mapping for this version.
4. Open **Test and release > Testing > Internal testing > Create new release**.
   Upload the AAB and add the release notes. Retain the existing tester group.
5. Review Play's errors/warnings and start the rollout to internal testers.
6. Ask an existing tester to update through Google Play and check maps, GPS,
   saved routes and a report/photo upload. Use the existing opt-in link for any
   tester who has not joined yet.

The sections below preserve the earlier setup checklist and its historical
verification record.

Status checked: 21 August 2026

Android development is now active. The local toolchain and a representative
Android emulator are ready, and the current app has completed Android debug,
unsigned release, and signed release App Bundle builds.

## Current state

- The Flutter application contains a working Android project.
- The canonical application ID is `com.eurotrex.e4`.
- Firebase is configured through `android/app/google-services.json`, and its
  Android package matches the application ID.
- Mapbox is supplied through `--dart-define-from-file=env.local.json`.
- Coarse location, precise location, and internet permissions are declared.
- The Android-facing application label is `EuroTrex`.
- Release builds no longer fall back to the debug signing key. A dedicated
  upload keystore and ignored `android/key.properties` configuration are now
  present locally, and release bundles are signed with the upload key.

## Development environment

- [x] Install Android Studio Quail 3 (2026.1.3 Patch 1).
- [x] Install and configure OpenJDK 17 for Flutter.
- [x] Install Android SDK command-line tools and platform tools.
- [x] Install Android API 36 and Build Tools 36.0.0.
- [x] Install the Android emulator and Google Play ARM64 API 36 system image.
- [x] Install build dependencies discovered by the first app build: NDK
      28.2.13676358, CMake 3.22.1, Android Platform 34, and Build Tools 35.0.0.
- [x] Accept all Android SDK licences.
- [x] Create and boot `EuroTrex_Pixel_8_API_36` (Android 16/API 36).
- [x] Confirm that `flutter doctor -v` reports a working Android toolchain.
- [x] Confirm that `flutter emulators` lists the EuroTrex Pixel AVD.

`flutter doctor` only reports missing Chrome. Chrome is not required for
Android development and is not an Android release blocker.

## Android project configuration

- [x] Add `android.permission.INTERNET` to the main Android manifest so release
      builds can use Mapbox, Firebase, booking links, and email links.
- [x] Confirm the Android-facing application label is `EuroTrex`.
- [x] Migrate the application ID, namespace, and Kotlin package to
      `com.eurotrex.e4`.
- [x] Register a fresh Firebase Android app for `com.eurotrex.e4` and replace
      the previous local Firebase configuration.
- [x] Review Flutter's effective SDK versions: minimum 24, target 36, compile
      36.
- [x] Configure Flutter and `android/local.properties` to use the standard
      Android SDK location and Java 17.
- [x] Confirm the Mapbox token is loaded with
      `--dart-define-from-file=env.local.json`.
- [x] Verify Firebase starts and Firestore trail data downloads on Android.
- [x] Review the Android launcher and adaptive icons on the Pixel launcher.
- [ ] Add and visually verify a branded Android launch screen, including the
      Android 12+ splash-screen path and dark mode.
- [x] Investigate the Mapbox Common `ClassNotFoundException` messages printed
      during debug startup. The referenced classes are packaged in the APK,
      Mapbox Common installs its JNI class-loader fallback, initialization
      completes, and the map renders. They are handled first-pass JNI lookup
      messages exposed by Android's debug `-Xcheck:jni`, not an application
      `NoClassDefFoundError`; no custom `Application` workaround is retained.
- [x] Cold-start a release APK and confirm there is no fatal exception or
      `NoClassDefFoundError`. Mapbox Common 24.26.0 still prints handled JNI
      `ClassNotFoundException` probes in release mode; APK analysis confirms
      the referenced classes are packaged, Mapbox initializes, and the app
      remains functional.
- [ ] Recheck the handled Mapbox JNI probe logging after future Mapbox SDK
      updates and raise it with Mapbox support if clean release logs are a
      release requirement.
- [x] Fix the Stage Info map-preview initial camera on both Android and iOS.
      The preview now starts on the selected stage and applies deterministic
      bounds after the map loads instead of relying on a racy initial overview
      viewport.
- [x] Respect the selected measurement system in the full-map scale bar.
- [x] Format large off-trail GPS distances in km/mi instead of unwieldy m/ft.
- [x] Show a persistent localized download failure state with a retry action.
- [x] Expose explicit accessibility tap actions for custom bottom navigation
      buttons on Stages, Stage Info, Elevation, and Accommodation.

## Build verification completed

- [x] Build, install, and launch the debug APK on the Pixel 8 emulator with
      `env.local.json`.
- [x] Load the 123 Cyprus E4 stages from Firebase on Android.
- [x] Render the Cyprus trail and basemap in the full Mapbox Trail Map.
- [x] Build an unsigned release App Bundle at
      `build/app/outputs/bundle/release/app-release.aab` (79.1 MB).
- [x] Build and verify the signed `1.0.0+2` release App Bundle at
      `build/app/outputs/bundle/release/app-release.aab` (81.0 MB) using
      `env.local.json` and the dedicated upload key.
- [x] Cold-start a temporarily debug-signed copy of the release APK on the
      Android emulator and load all 123 stages from the fresh Firebase app.
- [x] Verify the generated package metadata: application ID, `EuroTrex` label,
      minimum API 24, target API 36, and required permissions.
- [x] Verify the bundle contains ARM64, ARMv7, and x86-64 native libraries.
- [x] Run `flutter analyze` with no issues.
- [x] Run all 166 Flutter tests successfully for the `1.0.0+2` release build.

## Functional verification still required

- [ ] Explore Trails and all trail navigation on Android.
- [ ] Map route colours, stage markers, start/finish flags, accommodation,
      excursion, and detour markers.
- [ ] Map camera positioning, stage selection, and reverse direction.
- [ ] Stage map and elevation previews, including the Android camera issue
      recorded above.
- [ ] Elevation chart, stage selection, and GPS position.
- [ ] GPS permission flow for denied, approximate, precise, and permanently
      denied states, plus Find My Stage.
- [ ] Offline trail and map downloads, including deletion and restored states.
- [ ] Accommodation loading, filtering, and map selection.
- [ ] Booking and website links.
- [ ] Phone links open the Android dialer with the full `+357` number.
- [ ] Email links open the user's default email application.
- [ ] All supported languages and metric/imperial settings.
- [ ] Android system back navigation and predictive-back behaviour.
- [ ] Layout at small and large Android screen sizes, landscape orientation,
      increased text scale, and light/dark system modes.

## Release signing and artifact preparation

- [x] Create a dedicated Android upload keystore with user-chosen secure
      passwords.
- [ ] Store the upload keystore and passwords securely outside source control
      and confirm that the backup can be recovered.
- [x] Configure Gradle to load release signing from ignored
      `android/key.properties` only when it exists.
- [x] Add the safe template `android/key.properties.example`.
- [x] Copy the template to `android/key.properties` and add the real upload-key
      details.
- [ ] Enrol in Play App Signing and securely retain the upload certificate and
      fingerprints.
- [x] Build and verify a **signed** Android App Bundle:
      `flutter build appbundle --release
      --dart-define-from-file=env.local.json`.
- [x] Increment the shared Flutter version and Android `versionCode` to
      `1.0.0+2` for the current testing release.
- [ ] Increment the build number again before every subsequent Play Console
      upload.
- [ ] Decide whether to enable R8 resource/code shrinking and verify the release
      build if enabled.
- [ ] Verify 16 KB page-size compatibility for native Flutter and Mapbox
      libraries using Play Console checks or an Android 15+ test device.
- [ ] Review Play Console's generated download size and asset-delivery limits;
      the signed local universal AAB is currently 81.0 MB before device splits.
- [ ] Retain mapping/native debug-symbol artifacts for each release if
      obfuscation or symbol splitting is enabled.

## Device and Play Console release

- [ ] Test the signed release build on at least one physical Android phone.
- [ ] Test on the minimum supported API and the latest supported API.
- [ ] Prepare the Play Console application record and enable Play App Signing.
- [ ] Prepare the store title, short/full descriptions, icon, feature graphic,
      phone/tablet screenshots, category, and contact details.
- [ ] Provide a public privacy-policy URL covering precise/approximate location,
      Firebase data, offline storage, external booking links, and email/phone
      intents.
- [ ] Complete the Data safety, app access, content rating, ads, target audience,
      and permissions declarations.
- [ ] Explain location use in-app before Android's permission prompt where
      needed, and confirm the request is limited to foreground location.
- [ ] Run the Play pre-launch report and resolve crashes, accessibility issues,
      security warnings, and device-compatibility findings.
- [ ] Upload first to an internal Play testing track and complete tester
      installation/update testing before promoting the release.
