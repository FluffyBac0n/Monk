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
Its `Map mode defaults` case checks that the main map opens in 2D, the button
switches between 3D and 2D, DEM terrain has real elevation, and the toggle keeps
the location, zoom and bearing. Reopening the map starts in 2D.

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
