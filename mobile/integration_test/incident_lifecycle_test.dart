import 'dart:async';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:eurotrex/firebase_options.dart';
import 'package:eurotrex/app.dart';
import 'package:eurotrex/features/trails/presentation/selected_trail.dart';
import 'package:eurotrex/features/reports/presentation/trail_issue_sheet.dart';
import 'package:eurotrex/features/reports/data/trail_issues.dart';
import 'package:eurotrex/features/elevation/domain/route_point.dart';
import 'package:eurotrex/features/elevation/presentation/elevation_controller.dart';
import 'package:eurotrex/features/stages/domain/stage.dart';
import 'package:eurotrex/features/stages/presentation/stages_controller.dart';
import 'package:eurotrex/features/map/presentation/map_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart'
    hide Size, Settings;

class _Elevation extends ElevationController {
  @override
  Future<List<RoutePoint>> build() async => const [
    RoutePoint(
      pointIndex: 0,
      lat: 34.884,
      lng: 32.864,
      altitudeM: 1000,
      distanceKm: 0,
      reverseDistanceKm: 2,
    ),
    RoutePoint(
      pointIndex: 1,
      lat: 34.895,
      lng: 32.87,
      altitudeM: 1100,
      distanceKm: 2,
      reverseDistanceKm: 0,
    ),
  ];
}

class _Stages extends StagesController {
  @override
  Future<List<TrailStage>> build() async => const [
    TrailStage(
      id: 'start',
      sequence: 3,
      name: 'Start',
      services: {},
      accumulatedDistanceKm: 0,
    ),
    TrailStage(
      id: 'middle',
      sequence: 2,
      name: 'Middle',
      services: {},
      accumulatedDistanceKm: 1,
    ),
    TrailStage(
      id: 'finish',
      sequence: 1,
      name: 'Finish',
      services: {},
      accumulatedDistanceKm: 2,
    ),
  ];
}

Future<void> waitFor(
  WidgetTester tester,
  FutureOr<bool> Function() ready,
) async {
  for (var i = 0; i < 160; i++) {
    await tester.pump(const Duration(milliseconds: 250));
    if (await ready()) return;
  }
  fail('Map did not reach the expected state');
}

// Uses only demo-eurotrex. See README.md for the isolated fixture setup.
late FirebaseApp fixtureApp;
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final native = DefaultFirebaseOptions.currentPlatform;
    await Firebase.initializeApp();
    fixtureApp = await Firebase.initializeApp(
      name: 'incident-lifecycle-demo',
      options: FirebaseOptions(
        apiKey: native.apiKey,
        appId: native.appId,
        messagingSenderId: native.messagingSenderId,
        projectId: 'demo-eurotrex',
        storageBucket: 'demo-eurotrex.appspot.com',
        iosBundleId: native.iosBundleId,
      ),
    );
    final host = Platform.isAndroid ? '10.0.2.2' : '127.0.0.1';
    FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
    FirebaseFirestore.instanceFor(
      app: fixtureApp,
    ).useFirestoreEmulator(host, 8080);
    FirebaseFirestore.instanceFor(app: fixtureApp).settings = const Settings(
      persistenceEnabled: false,
    );
    await FirebaseAuth.instanceFor(app: fixtureApp).useAuthEmulator(host, 9099);
    FirebaseFunctions.instanceFor(
      app: fixtureApp,
      region: 'europe-west1',
    ).useFunctionsEmulator(host, 5001);
    await FirebaseAuth.instanceFor(app: fixtureApp).signInWithEmailAndPassword(
      email: 'incident-qa@example.test',
      password: 'IncidentFixture123!',
    );
    MapboxOptions.setAccessToken(mapboxAccessToken);
  });
  for (final trailId in ['cyprus-e4', 'germany-e4']) {
    testWidgets('$trailId real Firestore incident lifecycle and native map', (
      tester,
    ) async {
      final db = FirebaseFirestore.instanceFor(app: fixtureApp);
      final functions = FirebaseFunctions.instanceFor(
        app: fixtureApp,
        region: 'europe-west1',
      );
      Future<void> call(String name, Map<String, dynamic> data) async {
        await functions.httpsCallable(name).call<dynamic>(data);
      }

      final id =
          'qa-native-${Platform.operatingSystem}-$trailId-${DateTime.now().microsecondsSinceEpoch}';
      final description = 'QA $trailId synthetic signpost';
      await call('createEraIncident', {
        'reportId': id,
        'trailId': trailId,
        'category': 'signpost',
        'description': description,
        'passability': 'difficult',
        'priority': 'high',
        'latitude': 34.89,
        'longitude': 32.867,
        'observedAtMs': DateTime.now().millisecondsSinceEpoch,
      });
      Future<void> review(
        String status,
        bool visible, {
        String? duplicate,
      }) async {
        final row = await db.doc('trailReports/$id').get();
        await call('reviewTrailReport', {
          'reportId': id,
          'updatedAtMs':
              (row.data()!['updatedAt'] as Timestamp).millisecondsSinceEpoch,
          'status': status,
          'priority': 'high',
          'publicWarning': visible,
          'note': 'QA lifecycle verification',
          'authority': 'QA team (not sent)',
          'duplicateOf': ?duplicate,
        });
      }

      final container = ProviderContainer(
        overrides: [
          firebaseReadyProvider.overrideWithValue(true),
          trailIssuesFirestoreProvider.overrideWithValue(db),
          elevationProvider.overrideWith(_Elevation.new),
          stagesProvider.overrideWith(_Stages.new),
        ],
      );
      container.read(selectedTrailIdProvider.notifier).select(trailId);
      addTearDown(container.dispose);
      final subscription = container.listen(
        trailIssuesProvider(trailId),
        (_, _) {},
      );
      addTearDown(subscription.close);
      final otherId = trailId == 'cyprus-e4' ? 'germany-e4' : 'cyprus-e4';
      final other = container.listen(trailIssuesProvider(otherId), (_, _) {});
      addTearDown(other.close);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: MapScreen()),
        ),
      );
      await waitFor(tester, () => find.byType(MapWidget).evaluate().isNotEmpty);
      final dynamic nativeMap = tester.state(find.byType(MapWidget));
      await waitFor(tester, () => nativeMap.mapboxMap != null);
      final map = nativeMap.mapboxMap as MapboxMap;
      await waitFor(tester, () => map.style.isStyleLoaded());
      final point = Point(coordinates: Position(32.867, 34.89));
      tester.widget<MapWidget>(find.byType(MapWidget)).onZoomListener!(
        MapContentGestureContext(
          touchPosition: ScreenCoordinate(x: 100, y: 100),
          point: point,
          gestureState: GestureState.ended,
        ),
      );
      await map.setCamera(CameraOptions(center: point, zoom: 14, bearing: 20));
      await tester.pump(const Duration(seconds: 1));
      final before = await map.getCameraState();
      Future<List<String>> layers() async => (await map.style.getStyleLayers())
          .where((l) => l?.id.contains('eurotrex-official-issues') == true)
          .map((l) => l!.id)
          .toList();
      Future<void> visible(bool expected) async {
        await waitFor(tester, () {
          final rows = container.read(trailIssuesProvider(trailId));
          return rows.hasValue &&
              rows.requireValue.any((i) => i.id == id) == expected;
        });
        await waitFor(
          tester,
          () async => (await layers()).isNotEmpty == expected,
        );
        expect(
          container
                  .read(trailIssuesProvider(otherId))
                  .value
                  ?.any((i) => i.id == id) ??
              false,
          false,
        );
        if (expected) {
          final size = tester.getSize(find.byType(MapWidget));
          await waitFor(
            tester,
            () async => (await map.queryRenderedFeatures(
              RenderedQueryGeometry.fromScreenBox(
                ScreenBox(
                  min: ScreenCoordinate(x: 0, y: 0),
                  max: ScreenCoordinate(x: size.width, y: size.height),
                ),
              ),
              RenderedQueryOptions(layerIds: await layers()),
            )).whereType<QueriedRenderedFeature>().isNotEmpty,
          );
        }
      }

      await visible(false); // Received is private.
      await review('reviewed', false);
      await visible(false);
      await review('reviewed', true);
      await visible(true);
      final public = (await db.doc('trailIssues/$id').get()).data()!;
      for (final key in [
        'contactEmail',
        'reporterUid',
        'photos',
        'authority',
        'note',
      ]) {
        expect(
          public.containsKey(key),
          false,
          reason: 'Private field $key leaked',
        );
      }
      final context = tester.element(find.byType(MapScreen));
      unawaited(
        showModalBottomSheet<void>(
          context: context,
          builder: (_) => TrailIssueSheet(trailId: trailId, issueId: id),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(description), findsOneWidget);
      await review('forwarded', true);
      await visible(true);
      await review('forwarded', false);
      await visible(false);
      await tester.pumpAndSettle();
      expect(find.text(description), findsNothing);
      await review('reviewed', true);
      await visible(true);
      await review('resolved', false);
      await visible(false);
      await review('reviewed', true);
      await visible(true);
      await review('dismissed', false);
      await visible(false);
      await review('reviewed', true);
      await visible(true);
      final target = '$id-original';
      await call('createEraIncident', {
        'reportId': target,
        'trailId': trailId,
        'category': 'signpost',
        'description': 'QA duplicate target',
        'passability': 'difficult',
        'priority': 'normal',
        'latitude': 34.89,
        'longitude': 32.867,
        'observedAtMs': DateTime.now().millisecondsSinceEpoch,
      });
      await review('duplicate', false, duplicate: target);
      await visible(false);
      final after = await map.getCameraState();
      expect(after.zoom, closeTo(before.zoom, 0.001));
      expect(after.bearing, closeTo(before.bearing, 0.001));
      expect(
        after.center.coordinates.lat,
        closeTo(before.center.coordinates.lat, 0.000001),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
}
