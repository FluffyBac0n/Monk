For an opt-in **real RevenueCat/store catalogue** check, use a disposable iOS
simulator and the ignored local commerce configuration:

```sh
flutter test integration_test/commerce_store_smoke_test.dart -d <disposable-simulator-id> --dart-define-from-file=env.local.json --dart-define-from-file=commerce.local.json --dart-define=COMMERCE_STORE_SMOKE=true
```

This checks the public SDK key, customer lookup, and the configured Cyprus E4
offering/package/product and store price. It does not purchase, restore, enable
sales, or access Firebase. A successful catalogue check does not prove checkout,
restoration, entitlement delivery, or cross-platform access. Without the explicit
opt-in, this test is skipped. Actual sandbox purchases still require store setup
and a sandbox tester.

## Germany / Cyprus live-data smoke test

`multi_trail_smoke_test.dart` reads the imported public trails from the live
Firebase project and caches them on a disposable simulator. It makes no Firebase
writes and does not purchase anything. It verifies both datasets, stage ordering,
Germany's card and native map, then switches back to Cyprus. The expected counts
refer to the November 2026 workbook imports; update them after deliberate data
replacements.

```sh
flutter test integration_test/multi_trail_smoke_test.dart -d <disposable-device-id> \
  --dart-define-from-file=env.local.json \
  --dart-define-from-file=firebase-debug.local.json \
  --dart-define=MULTI_TRAIL_LIVE_SMOKE=true
```

Without the explicit opt-in, this test is skipped. Use a disposable device because
the integration runner can uninstall the app and changes its local cache.

Run POI directions checks from `mobile/`, with the local environment file:

```sh
flutter test integration_test/poi_directions_test.dart -d <simulator-id> --dart-define-from-file=env.local.json
```

Use a disposable simulator: Flutter integration tests uninstall their test app
when finished. Install the test APK/app and grant foreground location permission
before running; installing an update preserves that permission. Reapply it after
an uninstall/reinstall. On iOS use `xcrun simctl privacy <id> grant location com.eurotrex.e4`
for foreground access; a pending native permission dialog can stall map tests.
Seed GPS near
Pano Platres (latitude 34.8900, longitude 32.8700). Android may need repeated GPS
fixes while the test runs; iOS's static simulated location stays active.

The test uses native Geolocator and Mapbox maps, plus live Directions API calls
for walking and driving on both stage and accommodation cards. Trail and accommodation fixtures keep it independent
of Firebase data. It checks rendered native route features, route clearing,
distance/ETA/instructions, and controlled offline and permission-denied states.
It also drags stage/accommodation cards and checks that they retain their chosen
height. The lower map controls are checked for clearance above the sheets;
WidgetTester pointer events cannot pan the native iOS map view.
For the compass/card regressions without simulator GPS or a Directions API
request, add `--plain-name 'Map controls'` to the test command. These cases use a
fixed location and a controlled offline response while exercising the real map
camera and Flutter sheet gestures.
The unit tests cover stage destinations in both trail directions, expanded stage information, no-route responses, malformed data and cancellation races.

`map_session_test.dart` checks automatic GPS centering at zoom 15 when entering
the map, repeated Find Me taps preserving zoom/bearing/pitch, and map-layer
selections surviving navigation. Passive GPS updates must not move the camera.
Its `Map compass` case checks that the map stays flat, has no 3D toggle, and
keeps the always-visible native compass in the lower-right control stack,
including after reopening the map.

To restore the normal app afterward, run it from `mobile/` with:

```sh
flutter run -d <simulator-id> --dart-define-from-file=env.local.json
```

Never print or commit `env.local.json` or expose the token in test output.

Trail reporting is covered by `trail_reports_test.dart`. Start the isolated
`demo-eurotrex` Firebase emulators with `firebase.reports.json` and seed
`trails/cyprus-e4` first. From `mobile/`, run:

```sh
flutter test integration_test/trail_reports_test.dart -d <simulator-id> --dart-define-from-file=env.local.json
```

This checks validation, native persistent images/SQLite drafts, offline queueing,
Firebase upload/finalization and the receipt. It uses a separate Firebase app
connected only to emulator endpoints. Android debug builds permit HTTP only to
localhost and the emulator host; release network settings are unchanged. Real
camera/GPS and signed device attestation need a separate physical-device check.

## Incident publication lifecycle

`incident_lifecycle_test.dart` exercises the real Firestore listener, review
callables and native Mapbox warning layer for Cyprus E4 and Germany E4. It checks
private reviews, explicit publication, sending, withdrawal, resolution,
reopening, dismissal and duplicates. It also checks cross-trail isolation,
private-field exclusion, detail-sheet closure and camera preservation.

Start the isolated `demo-eurotrex` emulators described above. From the repository
root, seed the synthetic account and small route fixtures:

```sh
node mobile/integration_test/fixtures/seed_incident_lifecycle.cjs
```

Then, from `mobile/`, run on a disposable device:

```sh
flutter test integration_test/incident_lifecycle_test.dart -d <disposable-device-id> \
  --dart-define-from-file=env.local.json
```

Run the platforms sequentially against a shared emulator stack: each test
temporarily publishes warnings on its fixture trail. The named Firebase app
targets only `demo-eurotrex`; default-app reads are redirected to the emulator
too. The synthetic administrator is only an emulator fixture. Do not copy it
into a deployed project. Stop the non-exported emulators after testing to discard
their reports, photos and accounts. Use backend rules tests for role/access
denial coverage. Native camera capture and device attestation need physical
devices; this test does not claim either.

## Native GPS regression

`gps_regression_test.dart` exercises the native Geolocator plugin with
12 cycles of report GPS reads, directions origin reads, and map-style
stream start/cancel. Each cycle waits for a newer GPS timestamp and checks a
native UI-thread platform call with a three-second deadline. It also refreshes
GPS in the report form, edits, saves and reopens a native SQLite draft three
times. Android runs concurrent one-shot reads; iOS runs consecutive one-shot
reads alongside continuous tracking because its plugin has one native one-shot
completion callback. Report synchronization is disabled; these tests do not submit reports.

Use a disposable Android emulator with foreground location permission granted.
Feed a GPS fix near latitude `34.8900`, longitude `32.8700` every two seconds
throughout the test (ADB's `emu geo fix` takes longitude first). From `mobile/`:

```sh
flutter test integration_test/gps_regression_test.dart \
  -d <disposable-android-id> --dart-define-from-file=env.local.json
```

For the disabled-location case, turn location services off on the disposable
emulator, then run the same command with
`--dart-define=GPS_SERVICES_DISABLED=true`. This verifies error handling in the
report and directions readers, that the report stays editable, and that GPS
retry and manual location controls remain available. Restore location services
and rerun the normal case to verify recovery. Reinstall/grant permission if the
integration runner removed its test app between runs.

The Android plugin has an explicit minimum of `5.2.1` for upstream issue #1795:
older versions registered NMEA/GNSS listeners even without MSL altitude requests,
and synchronously unregistering them could block Android's UI thread. Do not
lower this dependency or enable `useMSLAltitude` without revisiting that behavior.
EuroTrex uses latitude/longitude/accuracy for live GPS and trail data for its
elevation profiles; it does not require the optional NMEA altitude listener.

For iOS, use the same test on a temporary iPhone simulator after preinstalling
the app and granting foreground location permission. Supply periodic simulator
locations near `34.8900,32.8700` so each cycle receives a newer fix:

```sh
flutter test integration_test/gps_regression_test.dart \
  -d <temporary-ios-id> --dart-define-from-file=env.local.json
```

Run `map_session_test.dart` and `poi_directions_test.dart` on the same temporary
simulator to cover camera/layer behavior, terrain and native walking/driving
directions after location plugin changes.

On a disposable iOS simulator, revoke the app's location permission with
`simctl privacy <id> revoke location com.eurotrex.e4`, then run the GPS test with
`--dart-define=GPS_PERMISSION_DENIED=true` to check the native denied-permission
path, editable report form and retry/manual-location controls. Grant foreground
location again and rerun the report case to verify recovery. Do not change
permissions on the user's regular simulator for this fixture.
