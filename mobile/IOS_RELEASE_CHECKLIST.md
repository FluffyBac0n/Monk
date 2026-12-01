# iOS Release Checklist

## TestFlight candidate — 1 December 2026

- Current source built as **1.0.0 (7)** for `com.eurotrex.e4`, team
  `5B7KGRSAGA`, with Xcode/iOS SDK 27.2, arm64 and minimum iOS 15.
- Commerce is explicitly enabled, with sandbox entitlement support for this beta.
  No simulator Firebase debug configuration was supplied to the release.
- Exact App Store IPA passed deep/strict signature validation, including production
  App Attest, `get-task-allow=false`, associated domains and 29 privacy manifests.
  Public SDK configuration is present; simulator credentials are absent.
- Archive, distribution IPA, dSYMs, checksums, source manifest and tester notes are
  retained under `build/releases/ios/1.0.0+7/`. Native `objective_c` symbols match;
  only the two known Mapbox vendor dSYMs are unavailable.
- Existing QA for unchanged source: 344 shared tests and 46 native scenarios per
  platform, plus the trail-switch regression checks. Physical-device checkout,
  camera and production attestation still require real-device verification.
- Apple rejected the first candidate because cached `objective_c.framework` was
  built for IOSSIMULATOR. That candidate is marked not for distribution under
  `1.0.0+7-rejected-simulator-native-asset/`; it was not uploaded.
- Clean rebuild passed all embedded iOS platform checks and Apple validation.
  Xcode upload and Apple processing completed. Build 7 is assigned to
  **EuroTrex Internal**, with the existing one tester retained. Test notes are
  saved and the previously approved outside-France compliance scope is preserved.
  The native-symbol build phase now rejects simulator
  native assets in device Release/Profile builds.
  Four native-symbol tests pass, including actual ARM64 iOS/simulator fixtures.
- The corrected development-signed copy is installed on the paired iPhone.
  The user confirmed that the corrected build opens to the home screen normally.

## TestFlight candidate — 29 November 2026

- Latest payment-enabled source built as **1.0.0 (6)** for `com.eurotrex.e4`,
  team `5B7KGRSAGA`, with Xcode/iOS SDK 27.2, arm64 and minimum iOS 15.
- App Store export passed deep/strict signature validation. Distribution profile
  has `get-task-allow=false`, production App Attest and the Firebase associated
  domain. 29 privacy manifests are packaged; simulator App Check tokens are absent.
- Exact archive, exported IPA, checksums, source manifest, validation evidence and
  tester notes are retained under `build/releases/ios/1.0.0+6/`.
- Apple validation succeeded and Xcode upload completed on 29 November. App Store
  Connect processing is complete. Build 6 is assigned to **EuroTrex Internal**;
  the existing tester is shown as **Installed 1.0.0 (6)** on iPhone 17 Pro Max.
  Existing membership and manual distribution were preserved. The beta retains
  the previously approved outside-France export-compliance scope.
- The `objective_c.framework` dSYM matches and passes DWARF verification; Apple
  no longer reports its symbol warning. Only the expected MapboxCommon and
  MapboxCoreMaps vendor-symbol warnings remain.
- Relevant QA: 334 shared tests and 25 native iOS scenarios passed before the
  final two-pixel purchase-card padding adjustment. After that adjustment,
  24 shared purchase-screen tests and five Android small-screen layout cases
  passed; Flutter analysis is clean. Native billing tests use fake billing.
- A successful real Apple purchase/restore/download remains to be verified by
  the user through TestFlight. Upload success does not establish checkout success.

## Commerce retest — 25 November 2026

- Real RevenueCat/Apple product lookup now passes for `cyprus_e4_offline`,
  offering `default`, package `cyprus_e4`; test storefront price $8.99.
- User approved enabling the live sales switch; `commerceConfig/public.salesEnabled`
  is true and was verified by server read. Applies to all payment-enabled builds.
- Reloaded the normal iOS simulator; Buy & download reaches Apple's account
  sign-in prompt. Cancellation returned safely without downloading. Completed
  checkout/restore and purchase webhook delivery still require the user's
  TestFlight test. Earlier product/contract blockers below are historical.

## Symbol warning repair — 24 November 2026

- Build 5's `objective_c.framework` has UUID
  `F7D858EC-C8A1-3A41-9DC0-9D97A821E0D8`. Its retained native object files
  contain real debug information. Generated a matching dSYM, verified its DWARF
  data with Apple's tools, and added it to the local `build/ios/archive/Runner.xcarchive`.
  Every app file's SHA-256 remained unchanged. The original distribution IPA
  and versioned archive ZIP remain untouched.
- The recovered symbols and app-file hashes are retained under
  `build/releases/ios/1.0.0+5/symbol-repair/`. This is a local recovery, not a
  claim that Apple has received additional symbols for the published build.
- Runner now runs **Preserve Native Asset Symbols** after Flutter embeds native
  assets in device Release/Profile builds. It generates `objective_c.framework.dSYM`
  in Xcode's dSYM output directory. It checks UUID/architecture equality, real
  DWARF compilation units and `dwarfdump --verify`; missing debug information fails
  the build rather than producing an empty placeholder. Debug/simulator builds
  are unaffected. No dependency versions or app functionality changed.
- MapboxCommon 24.26.0 (`8C1DD99F-AD89-32D1-A44D-21E61EC71F6C`) and
  MapboxCoreMaps 11.26.0 (`CBAE4646-A5F8-37A5-BE38-9ECA61AC554C`) are prebuilt,
  private frameworks without supplied dSYMs. [Mapbox confirms this policy](https://github.com/mapbox/mapbox-maps-ios/issues/2229).
  Their upload warnings remain expected unless Mapbox supplies matching symbols.
  Changing CocoaPods debug settings cannot reconstruct private debug information.
- Native-symbol regression checks:
  `python3 -m unittest discover -s mobile/ios/scripts -p 'test_*.py' -v`.
  Tests compile real Mach-O fixtures and check matching UUIDs, repeat runs,
  replacement of stale symbols, preservation of the binary and rejection of
  missing debug data without deleting valid prior symbols.
- Validation completed: all three regression checks passed, and a separate
  unsigned device Release archive succeeded with 43 dSYM bundles. The archived
  `objective_c` symbols matched the framework and passed DWARF verification;
  a scan of all embedded frameworks found only the two expected Mapbox omissions.
  Evidence: `build/releases/ios/1.0.0+5/symbol-repair/fresh-archive-validation.json`.
  No replacement TestFlight build was uploaded.
- Before uploading the next release, confirm `objective_c.framework.dSYM` is
  present in that exact archive and passes the generator's validation. Continue
  uploading all available symbols; do not disable symbol uploads to hide the
  two Mapbox warnings. [Apple's symbol guidance](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information).

## TestFlight candidate — 24 November 2026

- Payment-enabled candidate **1.0.0 (5)** for `com.eurotrex.e4`, team
  `5B7KGRSAGA`, built with Xcode/iOS SDK 27.2 and minimum iOS 15.
- App Store IPA exported with a valid distribution signature/profile,
  `get-task-allow=false`, production App Attest and the Firebase associated
  domain. 29 privacy manifests are packaged. Evidence is retained under
  `build/releases/ios/1.0.0+5/`.
- Apple validation succeeded and Xcode upload completed. Apple processing is
  complete; build 5 is **Testing** in **EuroTrex Internal**. The user accepted
  the scoped Developer invitation and is **Invited** as an internal tester.
  The user installed build 5 through TestFlight on the iPhone and confirmed
  that the home screen opens successfully. This verifies this launch only,
  not a full physical-device regression or permanent resolution of the old crash.
- Both validation/upload reported missing dSYMs for MapboxCommon,
  MapboxCoreMaps and objective_c. These are warnings, not upload failures;
  library crash symbolication may be incomplete.
- Created approved EuroTrex Internal group with automatic distribution off.
  Added only the user's approved personal Apple Account. Certificate access
  and app-creation permission remain disabled.
- Completed encryption declaration as standard encryption, with the user's
  explicit confirmation that this beta is for testing outside France. Revisit
  before any France or worldwide distribution; no public release was submitted.
- Commerce backend, passwordless-email settings and account support pages
  are live. RevenueCat dashboard webhook TEST returned HTTP 200. Sales remain
  paused pending a real-device store check.
- Latest disposable iOS native smoke test: RevenueCat connection/customer
  lookup passed; Apple product retrieval still failed with SDK error 23.
  No purchase, restore, price or entitlement delivery is validated against
  Apple. The disposable simulator was removed; normal simulators preserved.
- Confirmed payment blocker: Paid Apps Agreement is Pending User Info, banking
  is Processing, and two U.S. tax forms show Missing Tax Info. The Account Holder
  must complete those forms and await Active status before store retesting.

## TestFlight candidate — 22 November 2026

- Release archive: **1.0.0 (4)**, `com.eurotrex.e4`, team `5B7KGRSAGA`
  (Eurotrex Ltd). Build number 4 is provisional until store history is accessible.
- Built with Xcode 27.2 / iOS 27.2 SDK; arm64, minimum iOS 15.0.
- Production Mapbox definition is present; private simulator App Check values
  are absent. App Attest entitlement is `production`.
- Archive code signature verified. It currently uses the existing development
  identity/profile; App Store distribution re-signing is still required.
- Archive includes 26 privacy manifests, 38 dSYMs and location/camera/photo
  permission descriptions. Evidence and tester notes are retained under
  `build/releases/ios/1.0.0+4/`.
- QA: 290 shared tests and nine distinct native iOS GPS/map/report scenarios
  passed, including permission denial and subsequent recovery; analysis clean.
- **Not uploaded.** Apple export reported `PLA Update available`, unavailable
  distribution signing certificates and profiles. The Account Holder must
  accept the updated Apple Developer Program License Agreement.
- Xcode is signed in as the Eurotrex Ltd Admin, but Organizer could not access
  the existing App Store Connect app. Validation offered to create a new record;
  that step was cancelled. Confirm access to the existing app after agreement
  acceptance, verify the next build number, then validate/upload through Xcode.
- Direct device installation: **1.0.0 (4)** installed successfully on Andreas’s
  iPhone 17 Pro Max using the archive’s existing development provisioning.
  The user confirmed that the app opens and works on 22 November 2026.
  This is a direct installation, not a TestFlight upload or a full device QA pass.
- Retrieved the prior build 3 crash report dated 31 October 2026. It records
  a null-pointer `EXC_BAD_ACCESS` in Flutter's `VSyncClient` initialization,
  called from `FlutterViewController viewDidLoad`. The precise underlying
  cause is not yet established; build 4's successful device launch does not
  by itself prove that the historical crash cannot recur.

The August checklist below is historical; current evidence above supersedes
its version, signing, branding and tooling assumptions.

Status checked: 21 August 2026

The app successfully builds in unsigned iOS release mode. The current release
build is approximately 87.0 MB.

## Current technical state

- [x] The app compiles in iOS release mode.
- [x] Xcode 26.6 and the iOS 26.5 SDK satisfy Apple's current upload
      requirement.
- [x] The minimum supported version is iOS 15.
- [x] The bundle identifier and fresh Firebase iOS app both use
      `com.eurotrex.e4`.
- [x] The Mapbox access token is a public client token.
- [x] Required third-party SDK privacy manifests are packaged in the release
      build.
- [ ] Complete the release branding, signing, compliance, metadata, and
      physical-device testing below.

## Branding

- [x] Confirm the installed iOS application name is `EuroTrex`.
- [ ] Replace the default Flutter launcher icon with the final EUROTREX app
      icon.
- [ ] Generate every required iPhone and iPad icon size from the final artwork.
- [ ] Confirm that the 1024 x 1024 App Store icon has no transparency.
- [ ] Replace or redesign the current launch screen with finished EUROTREX
      branding.
- [ ] Verify the icon and launch screen in light and dark appearances.

## Apple account and signing

- [ ] Confirm that the intended publisher has an active Apple Developer Program
      membership.
- [ ] Decide whether the seller will be an individual or an organization.
- [ ] If publishing as an organization, confirm its legal-entity information
      and D-U-N-S number.
- [ ] Register `com.eurotrex.e4` in the Apple Developer account.
- [ ] Configure the Apple development team in the Xcode project.
- [ ] Create or confirm the Apple Distribution certificate.
- [ ] Create or confirm the App Store provisioning profile.
- [ ] Ensure the Account Holder has accepted Apple's current agreements.

## Supported devices and orientations

- [ ] Decide whether the first release supports both iPhone and iPad.
- [ ] If iPad support remains enabled, test and polish all iPad layouts and
      provide the required iPad screenshots.
- [ ] If iPad is not part of the first release, change the target to iPhone
      only.
- [ ] Decide whether landscape orientation is supported.
- [ ] If landscape remains enabled, test every major screen in both landscape
      orientations.
- [ ] Otherwise, restrict the supported orientations to portrait.

## Localization

- [x] The Flutter interface supports English, German, Spanish, Italian, and
      French.
- [ ] Add Italian localization for the iOS location-permission explanation.
- [ ] Add French localization for the iOS location-permission explanation.
- [ ] Register Italian and French as iOS project localizations.
- [ ] Confirm the installed app name in every supported localization.
- [ ] Proofread every supported language on a physical device.
- [ ] Decide which languages will have localized App Store metadata and
      screenshots.

## Privacy and compliance

- [ ] Publish a public EUROTREX privacy policy.
- [ ] Add its privacy-policy URL in App Store Connect.
- [ ] Document how GPS location, Firebase, Mapbox, offline storage, and external
      links are used.
- [ ] Generate and review Xcode's combined privacy report.
- [ ] Complete the App Store privacy questionnaire, including data practices of
      third-party SDKs.
- [ ] Confirm that the app does not perform cross-app tracking. If this changes,
      implement App Tracking Transparency before collecting tracking data.
- [ ] Complete Apple's encryption and export-compliance questionnaire.
- [ ] If the app only uses exempt standard encryption, add the appropriate
      `ITSAppUsesNonExemptEncryption` value after confirming the declaration.
- [ ] Declare and verify Digital Services Act trader status for EU
      distribution.
- [ ] Provide the required public trader contact information if publishing as a
      trader.
- [ ] Confirm that Mapbox's logo and attribution access remain visible and
      functional on every Mapbox map.
- [ ] Confirm the rights and licences for trail data, GPX files, Maki icons,
      accommodation data, photographs, logos, and funding statements.

## Production services

- [ ] Review production Firestore security rules.
- [ ] Confirm that public access is limited to the intended read-only data.
- [ ] Verify Firestore indexes, production collections, data quality, quotas,
      and billing alerts.
- [ ] Confirm production Mapbox token scopes and restrictions.
- [ ] Confirm that no secret Mapbox or Firebase credentials are bundled.
- [ ] Verify lodging booking URLs, phone numbers, email addresses, and
      coordinates.
- [ ] Define a process for updating trail and accommodation data after release.

## App Store Connect

- [ ] Create the EUROTREX App Store Connect record before uploading a build.
- [ ] Select the registered bundle ID `com.eurotrex.e4`.
- [ ] Choose a permanent internal SKU.
- [ ] Confirm the primary language.
- [ ] Set the App Store name and subtitle.
- [ ] Select the primary and secondary categories.
- [ ] Complete the current age-rating questionnaire.
- [ ] Add the app description and keywords.
- [ ] Add a support URL that contains real contact information.
- [ ] Add the EUROTREX marketing URL.
- [ ] Add the copyright owner and year.
- [ ] Select the countries and regions where the app will be distributed.
- [ ] Confirm that the initial price is free unless a different decision is
      made.
- [ ] Prepare localized metadata for each selected language.
- [ ] Capture the required iPhone screenshots.
- [ ] Capture iPad screenshots if iPad support remains enabled.
- [ ] Add App Review contact name, phone number, and email address.
- [ ] Add review notes explaining GPS, offline-map downloads, Firestore data,
      external booking links, and any simulator limitations.
- [ ] Confirm that no demo account is required because the app has no login.
- [ ] Choose manual, automatic, or scheduled release after approval.

## Physical-device quality assurance

- [ ] Test a fresh installation on a supported physical iPhone.
- [ ] Test on the oldest supported practical iPhone and a current iPhone.
- [ ] Test on a physical iPad if iPad support remains enabled.
- [ ] Verify GPS permission granted, denied, restricted, and later changed in
      Settings.
- [ ] Verify Find My Stage while on the trail and away from the trail.
- [ ] Verify every map, stage preview, elevation view, marker, selection, and
      reverse-direction flow.
- [ ] Verify online and offline trail/map behavior.
- [ ] Verify interrupted, resumed, deleted, and repeated offline downloads.
- [ ] Verify phone links open the system dialer with the complete `+357`
      number.
- [ ] Verify email links open the configured default email application.
- [ ] Verify accommodation booking and website links.
- [ ] Test with no connection, slow connection, and restored connectivity.
- [ ] Test low-storage and interrupted-download behavior.
- [ ] Test all supported languages and both measurement systems.
- [ ] Test large text, VoiceOver, button labels, contrast, and reduced motion.
- [ ] Review performance, memory, battery use, startup time, and map stability.
- [ ] Confirm there are no crashes, red screens, debug labels, placeholder
      assets, or implementation-detail messages.

## Build and TestFlight

- [x] Set the current shared Flutter marketing version and build number to
      `1.0.0+2` for testing.
- [ ] Confirm the final App Store marketing version and increment the build
      number again before each subsequent upload.
- [x] Run `flutter analyze` after the shared Android/iOS fixes.
- [x] Run all 166 Flutter tests for the shared `1.0.0+2` codebase.
- [x] Keep Mapbox Flutter 2.26.0 aligned with the installed iOS MapboxMaps
      11.26.0 pods; no Android-only dependency override is present.
- [ ] Rebuild and launch the current changes on an iOS simulator. The local
      source and pods are aligned, but this pass requires CoreSimulator access.
- [ ] Build the signed archive with the production Mapbox configuration.
- [ ] Validate the archive in Xcode Organizer.
- [ ] Review the archive's privacy report and upload warnings.
- [ ] Upload the build to App Store Connect.
- [ ] Complete export-compliance information for the uploaded build.
- [ ] Distribute first through internal TestFlight.
- [ ] Resolve every crash, warning, and tester issue.
- [ ] Complete external TestFlight review if external beta testing is required.
- [ ] Perform a final regression pass on the exact App Store candidate build.

## Submission

- [ ] Select the approved candidate build in App Store Connect.
- [ ] Recheck privacy labels, screenshots, metadata, URLs, age rating, trader
      status, export compliance, and review contact details.
- [ ] Add the version to an App Review submission.
- [ ] Submit for review.
- [ ] Monitor App Store Connect and respond promptly to review questions.
- [ ] After approval, release according to the selected release strategy.
- [ ] Verify the live App Store page and install the public build from the
      store.

## Official references

- [Apple upcoming submission requirements](https://developer.apple.com/news/upcoming-requirements/)
- [Apple Developer Program enrollment](https://developer.apple.com/help/account/membership/program-enrollment)
- [App privacy requirements](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/)
- [App encryption documentation](https://developer.apple.com/help/app-store-connect/manage-app-information/determine-and-upload-app-encryption-documentation/)
- [EU Digital Services Act trader requirements](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/)
- [App Store version information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information)
- [Screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
- [Mapbox attribution requirements](https://docs.mapbox.com/help/ja/dive-deeper/attribution/)
