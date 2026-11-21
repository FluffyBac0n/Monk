import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eurotrex/core/localization/app_localizations.dart';
import 'package:eurotrex/core/location/device_location.dart';
import 'package:eurotrex/features/elevation/domain/route_point.dart';
import 'package:eurotrex/features/elevation/presentation/elevation_controller.dart';
import 'package:eurotrex/features/map/domain/offline_map_state.dart';
import 'package:eurotrex/features/map/presentation/map_screen.dart';
import 'package:eurotrex/features/map/presentation/offline_map_controller.dart';
import 'package:eurotrex/features/stages/domain/stage.dart';
import 'package:eurotrex/features/stages/presentation/stages_controller.dart';
import 'package:eurotrex/features/stages/presentation/stages_screen.dart';

void main() {
  testWidgets(
    'GPS highlights a distant on-trail stage and scrolls it into view',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final semanticsHandle = tester.ensureSemantics();
      var locationReadCount = 0;

      await tester.pumpWidget(
        _GpsTestApp(
          location: const DeviceLocation(
            latitude: _gpsRouteLatitude + _gpsLateralOffset,
            longitude:
                _gpsRouteStartLongitude +
                _forwardLocationDistanceKm * _gpsRoutePointStep,
            accuracyM: 5,
          ),
          onLocationRead: () => locationReadCount++,
        ),
      );
      await tester.pumpAndSettle();

      final gpsButton = find.byKey(const ValueKey('stage-bottom-gps'));
      expect(find.byKey(const ValueKey('stage-gps-locate')), findsNothing);
      final gpsTooltip = tester.widget<Tooltip>(
        find.descendant(of: gpsButton, matching: find.byType(Tooltip)),
      );
      expect(find.text('Find my stage point'), findsNothing);
      expect(gpsTooltip.message, 'Find my stage point');
      _expectGpsToggleState(tester, gpsButton, isToggled: false);

      final selectedCard = find.byKey(
        const ValueKey('stage-card-gps-stage-24'),
      );
      final scrollController = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      final offsetBeforeGps = scrollController.offset;
      expect(selectedCard, findsNothing);

      await tester.tap(gpsButton);
      await tester.pumpAndSettle();

      expect(locationReadCount, 1);
      expect(scrollController.offset, greaterThan(offsetBeforeGps));
      expect(selectedCard, findsOneWidget);
      expect(tester.getTopLeft(selectedCard).dy, greaterThanOrEqualTo(0));
      expect(tester.getBottomLeft(selectedCard).dy, lessThanOrEqualTo(900));
      expect(
        tester.widget<Material>(selectedCard).color,
        const Color(0xFFDDEBFA),
      );
      final selectedMarker = tester.widget<Container>(
        find.byKey(const ValueKey('stage-marker-gps-stage-24')),
      );
      expect(
        (selectedMarker.decoration! as BoxDecoration).color,
        const Color(0xFF277653),
      );
      final selectedRing = tester.widget<Container>(
        find.byKey(const ValueKey('stage-marker-selection-gps-stage-24')),
      );
      expect(
        ((selectedRing.decoration! as BoxDecoration).border! as Border)
            .top
            .color,
        const Color(0xFF1565C0),
      );
      expect(find.textContaining('Nearby stage'), findsNothing);

      await tester.tap(selectedCard);
      await tester.pumpAndSettle();

      final detail = tester.widget<StageDetailScreen>(
        find.byType(StageDetailScreen),
      );
      expect(detail.locationStageId, 'gps-stage-24');
      expect(detail.initialLocation?.latitude, closeTo(35.00002, 0.000001));
      expect(detail.initialLocation?.longitude, closeTo(33.0234, 0.000001));

      final preview = find.byKey(const Key('stage-map-preview'));
      await tester.scrollUntilVisible(
        preview,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('stage-map-user-location-enabled')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('stage-elevation-user-location-enabled')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('stage-map-open')));
      await tester.pumpAndSettle();

      final mapScreen = tester.widget<MapScreen>(find.byType(MapScreen));
      expect(mapScreen.initialStageIndex, 24);
      expect(mapScreen.locationStageId, 'gps-stage-24');

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(gpsButton, findsOneWidget);
      _expectGpsToggleState(tester, gpsButton, isToggled: true);
      await tester.tap(gpsButton);
      await tester.pumpAndSettle();

      expect(locationReadCount, 1);
      _expectGpsToggleState(tester, gpsButton, isToggled: false);
      expect(tester.widget<Material>(selectedCard).color, Colors.white);
      expect(
        (tester
                    .widget<Container>(
                      find.byKey(const ValueKey('stage-marker-gps-stage-24')),
                    )
                    .decoration!
                as BoxDecoration)
            .color,
        const Color(0xFF277653),
      );
      expect(
        find.byKey(const ValueKey('stage-marker-selection-gps-stage-24')),
        findsNothing,
      );
      semanticsHandle.dispose();
    },
  );

  testWidgets('Stages carries its GPS fix into the elevation profile', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _GpsTestApp(
        location: const DeviceLocation(
          latitude: _gpsRouteLatitude + _gpsLateralOffset,
          longitude:
              _gpsRouteStartLongitude +
              _forwardLocationDistanceKm * _gpsRoutePointStep,
          accuracyM: 5,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('stage-bottom-gps')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('stage-bottom-elevation')));
    await tester.pumpAndSettle();

    final elevationGps = find.byKey(
      const ValueKey('elevation-location-toggle'),
    );
    expect(elevationGps, findsOneWidget);
    expect(
      find.descendant(
        of: elevationGps,
        matching: find.byIcon(Icons.gps_fixed_rounded),
      ),
      findsOneWidget,
    );
    expect(find.text('Section distance'), findsOneWidget);

    await tester.tap(elevationGps);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: elevationGps,
        matching: find.byIcon(Icons.gps_not_fixed_rounded),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Stage Info GPS locates the stage and updates its map preview', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var locationReadCount = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceLocationReaderProvider.overrideWithValue(() async {
            locationReadCount++;
            return const DeviceLocation(
              latitude: _gpsRouteLatitude + _gpsLateralOffset,
              longitude:
                  _gpsRouteStartLongitude +
                  _forwardLocationDistanceKm * _gpsRoutePointStep,
              accuracyM: 5,
            );
          }),
          elevationProvider.overrideWith(_GpsElevationController.new),
        ],
        child: MaterialApp(
          home: StageDetailScreen(stages: _gpsStages, initialIndex: 0),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final gpsButton = find.byKey(const ValueKey('stage-detail-gps'));
    _expectGpsToggleState(tester, gpsButton, isToggled: false);

    await tester.tap(gpsButton);
    await tester.pumpAndSettle();

    expect(locationReadCount, 1);
    expect(find.text('GPS stage 24'), findsOneWidget);
    expect(
      find.byKey(const Key('stage-map-user-location-enabled')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('stage-elevation-user-location-enabled')),
      findsOneWidget,
    );
    var elevationPreviewChart = tester.widget<LineChart>(
      find.descendant(
        of: find.byKey(const Key('stage-elevation-preview')),
        matching: find.byType(LineChart),
      ),
    );
    expect(elevationPreviewChart.data.lineBarsData, hasLength(2));
    final gpsSpot = elevationPreviewChart.data.lineBarsData.last.spots.single;
    expect(gpsSpot.x, closeTo(4, 0.05));
    expect(gpsSpot.y, closeTo(2340, 0.5));
    expect(
      elevationPreviewChart.data.extraLinesData.verticalLines,
      hasLength(1),
    );
    expect(
      elevationPreviewChart.data.extraLinesData.verticalLines.single.x,
      closeTo(4, 0.05),
    );
    _expectGpsToggleState(tester, gpsButton, isToggled: true);

    await tester.tap(gpsButton);
    await tester.pumpAndSettle();

    expect(locationReadCount, 1);
    expect(
      find.byKey(const Key('stage-map-user-location-enabled')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('stage-elevation-user-location-enabled')),
      findsNothing,
    );
    elevationPreviewChart = tester.widget<LineChart>(
      find.descendant(
        of: find.byKey(const Key('stage-elevation-preview')),
        matching: find.byType(LineChart),
      ),
    );
    expect(elevationPreviewChart.data.lineBarsData, hasLength(1));
    expect(elevationPreviewChart.data.extraLinesData.verticalLines, isEmpty);
    _expectGpsToggleState(tester, gpsButton, isToggled: false);
  });

  testWidgets('GPS selects the destination of a mid-leg position in reverse', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _GpsTestApp(
        location: const DeviceLocation(
          latitude: _gpsRouteLatitude + _gpsLateralOffset,
          longitude:
              _gpsRouteStartLongitude +
              _reverseLocationDistanceKm * _gpsRoutePointStep,
          accuracyM: 5,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('trail-settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reverse-trail-direction')));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    final gpsButton = find.byKey(const ValueKey('stage-bottom-gps'));
    final selectedCard = find.byKey(const ValueKey('stage-card-gps-stage-3'));
    final adjacentCard = find.byKey(const ValueKey('stage-card-gps-stage-4'));
    final scrollController = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    final offsetBeforeGps = scrollController.offset;
    expect(selectedCard, findsNothing);

    await tester.tap(gpsButton);
    await tester.pumpAndSettle();

    expect(scrollController.offset, greaterThan(offsetBeforeGps));
    expect(selectedCard, findsOneWidget);
    expect(tester.getTopLeft(selectedCard).dy, greaterThanOrEqualTo(0));
    expect(tester.getBottomLeft(selectedCard).dy, lessThanOrEqualTo(900));
    expect(
      tester.widget<Material>(selectedCard).color,
      const Color(0xFFDDEBFA),
    );
    expect(tester.widget<Material>(adjacentCard).color, Colors.white);
    expect(
      (tester
                  .widget<Container>(
                    find.byKey(const ValueKey('stage-marker-gps-stage-3')),
                  )
                  .decoration!
              as BoxDecoration)
          .color,
      const Color(0xFFF2C94C),
    );
    expect(
      find.byKey(const ValueKey('stage-marker-selection-gps-stage-3')),
      findsOneWidget,
    );
  });

  testWidgets(
    'GPS reports an off-trail location without highlighting a stage',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _GpsTestApp(
          locale: const Locale('de'),
          location: const DeviceLocation(
            latitude: _gpsRouteLatitude + 0.01,
            longitude:
                _gpsRouteStartLongitude +
                _forwardLocationDistanceKm * _gpsRoutePointStep,
            accuracyM: 5,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gpsButton = find.byKey(const ValueKey('stage-bottom-gps'));
      await tester.tap(gpsButton);
      await tester.pumpAndSettle();

      expect(find.textContaining('Du bist ungefähr'), findsOneWidget);
      expect(find.textContaining('vom Weg entfernt.'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('stage-marker-selection-gps-stage-0')),
        findsNothing,
      );
      final visibleStageCards = find.byWidgetPredicate(
        (widget) =>
            widget is Material &&
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>).value.startsWith(
              'stage-card-gps-stage-',
            ),
      );
      expect(visibleStageCards, findsWidgets);
      for (final element in visibleStageCards.evaluate()) {
        expect((element.widget as Material).color, Colors.white);
      }
    },
  );
}

class _GpsTestApp extends StatelessWidget {
  const _GpsTestApp({
    required this.location,
    this.locale = const Locale('en'),
    this.onLocationRead,
  });

  final DeviceLocation location;
  final Locale locale;
  final VoidCallback? onLocationRead;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        deviceLocationReaderProvider.overrideWithValue(() async {
          onLocationRead?.call();
          return location;
        }),
        elevationProvider.overrideWith(_GpsElevationController.new),
        stagesProvider.overrideWith(_GpsStagesController.new),
        offlineMapProvider.overrideWith(_GpsOfflineMapController.new),
      ],
      child: MaterialApp(
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const StagesScreen(),
      ),
    );
  }
}

class _GpsElevationController extends ElevationController {
  @override
  Future<List<RoutePoint>> build() async => List.generate(
    _gpsRoutePointCount,
    (index) => RoutePoint(
      pointIndex: index,
      lat: _gpsRouteLatitude,
      lng: _gpsRouteStartLongitude + index * _gpsRoutePointStep,
      altitudeM: index * 10,
      distanceKm: index.toDouble(),
      reverseDistanceKm: (_gpsTotalDistanceKm - index).toDouble(),
    ),
  );
}

class _GpsStagesController extends StagesController {
  @override
  Future<List<TrailStage>> build() async => _gpsStages;
}

class _GpsOfflineMapController extends OfflineMapController {
  @override
  Future<OfflineMapState> build() async =>
      const OfflineMapState.notDownloaded();
}

void _expectGpsToggleState(
  WidgetTester tester,
  Finder gpsButton, {
  required bool isToggled,
}) {
  final toggleSemantics = tester
      .widgetList<Semantics>(
        find.descendant(of: gpsButton, matching: find.byType(Semantics)),
      )
      .where((semantics) => semantics.properties.toggled != null)
      .single;
  expect(
    toggleSemantics.properties.toggled,
    isToggled,
    reason: 'GPS button toggle state',
  );
}

const _gpsRouteLatitude = 35.0;
const _gpsRouteStartLongitude = 33.0;
const _gpsRoutePointStep = 0.0001;
const _gpsLateralOffset = 0.00002;
const _gpsStageCount = 28;
const _gpsStageSpacingKm = 10;
const _gpsTotalDistanceKm = (_gpsStageCount - 1) * _gpsStageSpacingKm;
const _gpsRoutePointCount = _gpsTotalDistanceKm + 1;
const _forwardLocationDistanceKm = 234.0;
const _reverseLocationDistanceKm = 36.0;

List<TrailStage> get _gpsStages => List.generate(
  _gpsStageCount,
  (index) => TrailStage(
    id: 'gps-stage-$index',
    sequence: _gpsStageCount - index,
    name: 'GPS stage $index',
    accumulatedDistanceKm: (index * _gpsStageSpacingKm).toDouble(),
    distanceFromPathKm: index == 24
        ? 0.2
        : index == 3
        ? 0.7
        : null,
    segmentLengthKm: index == 0 ? 0 : _gpsStageSpacingKm.toDouble(),
    altitudeM: index * 10,
    services: const {},
  ),
);
