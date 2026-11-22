import 'package:eurotrex/features/accommodation/domain/accommodation_filters.dart';
import 'package:eurotrex/features/accommodation/presentation/lodging_preferences.dart';
import 'package:eurotrex/core/localization/app_localizations.dart';
import 'package:eurotrex/features/accommodation/domain/lodging.dart';
import 'package:eurotrex/features/accommodation/presentation/accommodation_controller.dart';
import 'package:eurotrex/features/elevation/domain/route_point.dart';
import 'package:eurotrex/features/elevation/presentation/elevation_controller.dart';
import 'package:eurotrex/features/map/presentation/map_screen.dart';
import 'package:eurotrex/features/stages/domain/stage.dart';
import 'package:eurotrex/features/stages/presentation/stages_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' hide Size;

const _hotel = Lodging(
  id: 'simulator-platres-hotel',
  name: 'Platres accommodation',
  type: 'Hotel',
  village: 'Pano Platres',
  distanceFromTrailKm: 2.4,
  location: LodgingLocation(latitude: 34.8877, longitude: 32.8610),
);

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
      lat: 34.8895,
      lng: 32.867,
      altitudeM: 1050,
      distanceKm: 1,
      reverseDistanceKm: 1,
    ),
    RoutePoint(
      pointIndex: 2,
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
      id: 'platres',
      sequence: 1,
      name: 'Platres',
      services: {},
      accumulatedDistanceKm: 0,
    ),
    TrailStage(
      id: 'middle',
      sequence: 2,
      name: 'Selection test stage',
      services: {},
      accumulatedDistanceKm: 1,
    ),
    TrailStage(
      id: 'forest',
      sequence: 3,
      name: 'Forest',
      services: {},
      accumulatedDistanceKm: 2,
    ),
  ];
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('selected stage stays enlarged without a ring at every zoom', (
    tester,
  ) async {
    MapboxOptions.setAccessToken(mapboxAccessToken);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          elevationProvider.overrideWith(_Elevation.new),
          stagesProvider.overrideWith(_Stages.new),
          lodgingsForTrailProvider.overrideWith((ref) async => [_hotel]),
        ],
        child: const MaterialApp(
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: MapScreen(initialStageIndex: 1),
        ),
      ),
    );
    for (var i = 0; i < 160; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      if (find
          .byKey(const ValueKey('poi-directions-button'))
          .evaluate()
          .isNotEmpty) {
        break;
      }
    }
    expect(find.byKey(const ValueKey('poi-directions-button')), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    final dynamic native = tester.state(find.byType(MapWidget));
    final map = native.mapboxMap as MapboxMap;
    final selected = await map.getCameraState();
    expect(selected.center.coordinates.lat, closeTo(34.8895, .0001));
    expect(selected.center.coordinates.lng, closeTo(32.867, .0001));
    final size = tester.getSize(find.byType(MapWidget));
    Set<String>? selectedLayerIds;
    for (final zoom in [7.0, 12.0, 17.0]) {
      await map.setCamera(CameraOptions(zoom: zoom, pitch: 45));
      await tester.pump(const Duration(seconds: 2));
      final layers = await map.style.getStyleLayers();
      final ringLayers = <String>[];
      final symbolLayers = <String>[];
      for (final layer in layers) {
        if (layer == null) continue;
        if (layer.type == 'circle') {
          final scale = await map.style.getStyleLayerProperty(
            layer.id,
            'circle-pitch-scale',
          );
          if (scale.value == 'viewport') ringLayers.add(layer.id);
        }
        if (layer.type == 'symbol') symbolLayers.add(layer.id);
      }
      final box = RenderedQueryGeometry.fromScreenBox(
        ScreenBox(
          min: ScreenCoordinate(x: 0, y: 0),
          max: ScreenCoordinate(x: size.width, y: size.height),
        ),
      );
      if (ringLayers.isNotEmpty) {
        final rings = await map.queryRenderedFeatures(
          box,
          RenderedQueryOptions(layerIds: ringLayers),
        );
        expect(
          rings.whereType<QueriedRenderedFeature>().where((ring) {
            final properties = ring.queriedFeature.feature['properties'] as Map;
            final paint = properties['layerProperties'] ?? properties;
            return paint is Map &&
                paint['circle-radius'] == mapSelectedLodgingRingRadius;
          }),
          isEmpty,
          reason: 'Stage selection must not draw a ring',
        );
      }
      final pins = await map.queryRenderedFeatures(
        box,
        RenderedQueryOptions(layerIds: symbolLayers),
      );
      final selectedPins = pins
          .whereType<QueriedRenderedFeature>()
          .where(
            (pin) => jsonEncode(
              pin.queriedFeature.feature,
            ).contains('Selection test stage'),
          )
          .toList();
      expect(
        selectedPins,
        isNotEmpty,
        reason: 'Selected pin must stay visible at zoom $zoom',
      );
      final layerIds = selectedPins
          .expand((pin) => pin.layers)
          .whereType<String>()
          .toSet();
      expect(layerIds, isNotEmpty);
      selectedLayerIds ??= layerIds;
      expect(
        layerIds,
        selectedLayerIds,
        reason: 'Zoom changes must reuse the selected marker layer',
      );
      for (final pin in selectedPins) {
        final properties = pin.queriedFeature.feature['properties'] as Map;
        final layout = properties['layerProperties'] as Map? ?? properties;
        expect(layout['icon-size'], 1.25);
      }
    }
  });
  testWidgets(
    'lodging filters update native markers and clear without moving the camera',
    (tester) async {
      MapboxOptions.setAccessToken(mapboxAccessToken);
      const other = Lodging(
        id: 'other-stay',
        name: 'Other test stay',
        type: 'Guesthouse',
        distanceFromTrailKm: 3,
        location: LodgingLocation(latitude: 34.8905, longitude: 32.8665),
      );
      final container = ProviderContainer(
        overrides: [
          elevationProvider.overrideWith(_Elevation.new),
          stagesProvider.overrideWith(_Stages.new),
        ],
      );
      addTearDown(container.dispose);
      final preferences = container.read(lodgingPreferencesProvider.notifier);
      await preferences.ready;
      await preferences.setFilters(
        'cyprus-e4',
        const AccommodationFilters(maximumDistanceKm: 2.5),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: MapScreen(
              initialStageIndex: 1,
              lodgingFilterStageId: 'middle',
              initialLodgings: [_hotel, other],
            ),
          ),
        ),
      );
      Future<void> waitFor(Future<bool> Function() ready) async {
        for (var i = 0; i < 160; i++) {
          await tester.pump(const Duration(milliseconds: 250));
          if (await ready()) return;
        }
        fail('Filtered map did not reach expected state');
      }

      await waitFor(() async => find.byType(MapWidget).evaluate().isNotEmpty);
      final dynamic native = tester.state(find.byType(MapWidget));
      await waitFor(() async => native.mapboxMap != null);
      final map = native.mapboxMap as MapboxMap;
      await waitFor(() => map.style.isStyleLoaded());
      await tester.pump(const Duration(seconds: 3));
      final mapWidget = tester.widget<MapWidget>(find.byType(MapWidget));
      mapWidget.onZoomListener!(
        MapContentGestureContext(
          touchPosition: ScreenCoordinate(x: 100, y: 100),
          point: Point(coordinates: Position(32.866, 34.889)),
          gestureState: GestureState.ended,
        ),
      );
      await map.cancelCameraAnimation();
      await map.setCamera(
        CameraOptions(
          center: Point(coordinates: Position(32.866, 34.889)),
          zoom: 13,
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      final before = await map.getCameraState();
      Future<Set<String>> visibleStays() async {
        final size = tester.getSize(find.byType(MapWidget));
        final features = await map.queryRenderedFeatures(
          RenderedQueryGeometry.fromScreenBox(
            ScreenBox(
              min: ScreenCoordinate(x: 0, y: 0),
              max: ScreenCoordinate(x: size.width, y: size.height),
            ),
          ),
          RenderedQueryOptions(),
        );
        final encoded = features
            .whereType<QueriedRenderedFeature>()
            .map((f) => jsonEncode(f.queriedFeature.feature))
            .join();
        return {
          for (final name in [_hotel.name!, other.name!])
            if (encoded.contains(name)) name,
        };
      }

      await waitFor(() async => (await visibleStays()).contains(_hotel.name));
      expect(await visibleStays(), {_hotel.name});
      expect(find.text('Filtered stays · 1'), findsOneWidget);
      await preferences.setFilters(
        'cyprus-e4',
        const AccommodationFilters(maximumDistanceKm: 0.1),
      );
      await waitFor(() async => (await visibleStays()).isEmpty);
      expect(find.text('Filtered stays · 0'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear filters'));
      await waitFor(() async => (await visibleStays()).length == 2);
      expect(
        find.byKey(const ValueKey('map-lodging-filter-chip')),
        findsNothing,
      );
      final after = await map.getCameraState();
      expect(after.zoom, closeTo(before.zoom, .001));
      expect(
        after.center.coordinates.lat,
        closeTo(before.center.coordinates.lat, .000001),
      );
      expect(
        after.center.coordinates.lng,
        closeTo(before.center.coordinates.lng, .000001),
      );
      expect(
        container
            .read(lodgingPreferencesProvider)
            .forTrail('cyprus-e4')
            .filters
            .isActive,
        false,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
