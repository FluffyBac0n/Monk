import '../../accommodation/presentation/lodging_preferences.dart';
import '../../commerce/presentation/commerce_screens.dart';
import '../../accommodation/presentation/lodging_bookmark_button.dart';
import '../../accommodation/presentation/lodging_map_filter_chip.dart';
import '../../trails/presentation/selected_trail.dart';
import '../../reports/data/trail_issues.dart';
import '../../reports/presentation/trail_issue_sheet.dart';
import 'trail_issue_layer.dart';
import 'map_stage_pin.dart';
import '../../reports/presentation/report_screen.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' hide Size;

import '../../../core/links/external_url_launcher.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/settings/app_settings_controller.dart';
import '../../../core/settings/measurement_formatter.dart';
import '../../../core/theme/eurotrex_chrome_theme.dart';
import '../../../core/theme/eurotrex_palette.dart';
import '../../../core/theme/eurotrex_switch.dart';
import '../../accommodation/domain/lodging.dart';
import '../../accommodation/presentation/accommodation_controller.dart';
import '../../accommodation/presentation/lodging_type_icon.dart';
import '../../elevation/domain/route_point.dart';
import '../../elevation/presentation/elevation_controller.dart';
import '../../detours/domain/trail_detour.dart';
import '../../detours/presentation/detour_controller.dart';
import '../../excursions/domain/trail_excursion.dart';
import '../../excursions/presentation/excursion_controller.dart';
import '../../stages/domain/stage.dart';
import '../../stages/domain/trail_location_matcher.dart';
import '../../stages/presentation/stages_controller.dart';
import '../../stages/presentation/stages_screen.dart';
import '../../trail/domain/trail_direction.dart';
import '../../trail/presentation/trail_direction_controller.dart';
import '../data/poi_directions_service.dart';
import '../domain/poi_directions.dart';
import 'poi_directions_controller.dart';
import 'poi_directions_card.dart';
import '../domain/offline_map_state.dart';
import '../domain/map_camera_intent.dart';
import '../domain/map_location_context.dart';
import '../domain/map_location_worker.dart';
import 'map_flag_marker.dart';
import 'offline_map_controller.dart';
import 'map_background_sheet.dart';
import 'map_session.dart';

const mapboxAccessToken = String.fromEnvironment('MAPBOX_ACCESS_TOKEN');

const _ink = Color(0xFF17201B);
const _green = Color(0xFF277653);
const _red = Color(0xFFD14B45);
const _sand = Color(0xFFF4F2EC);
const _yellow = Color(0xFFF2C94C);
const _routeBlue = Color(0xFF1565C0);
const mapPoiDirectionsRouteColor = Color(0xFFE36A18);
const _accommodationBlue = Color(0xFF0288D1);
const _excursionLightBlue = Color(0xFF76C7E5);
const _excursionBlueTeal = Color(0xFF356F7A);
const _detourPurple = Color(0xFF75588A);
const _markerEntranceSteps = 10;
const _markerEntranceFrame = Duration(milliseconds: 24);
const _stageDropDistance = 20.0;
const _lodgingDropDistance = 28.0;
const _directionMarkerMinimumZoom = 9.75;
const _routeTapInteractionId = 'eurotrex-route-stage-discovery';

int mapStageVisibilityStride(double zoom) {
  if (zoom >= 11) return 1;
  if (zoom >= 9.75) return 2;
  if (zoom >= 8.75) return 4;
  return 8;
}

List<int> mapProgressiveStageIndexes({
  required List<int> stageIndexes,
  required double zoom,
  int? selectedStageIndex,
}) {
  final stride = mapStageVisibilityStride(zoom);
  if (stride == 1) return List.unmodifiable(stageIndexes);
  return [
    for (var offset = 0; offset < stageIndexes.length; offset++)
      if (stageIndexes[offset] == selectedStageIndex || offset % stride == 0)
        stageIndexes[offset],
  ];
}

double mapTrailTapToleranceM(double zoom) {
  if (zoom >= 13) return 180;
  if (zoom >= 11) return 350;
  if (zoom >= 9) return 900;
  return 2200;
}

Color mapLodgingMarkerOutlineColor({required bool isSelected}) =>
    isSelected ? EurotrexPalette.blue : Colors.white;

const mapSelectedLodgingRingRadius = 12.5;
const mapSelectedLodgingRingWidth = 2.5;

DirectionsCoordinate? mapStageDirectionsDestination(
  TrailStage stage,
  List<RoutePoint> points,
) {
  final distance = stage.accumulatedDistanceKm;
  if (points.isEmpty ||
      distance == null ||
      !distance.isFinite ||
      distance < 0) {
    return null;
  }
  final point = routePointNearestDistance(points, distance);
  return (latitude: point.lat, longitude: point.lng);
}

double mapLodgingSelectionZoom(double currentZoom) {
  if (!currentZoom.isFinite) return 12;
  return math.min(15, currentZoom + 0.75);
}

typedef MapRouteDirectionMarker = ({RoutePoint point, double bearingDegrees});

List<MapRouteDirectionMarker> mapRouteDirectionMarkers(
  List<RoutePoint> points,
  TrailDirection direction, {
  double spacingKm = 8,
}) {
  if (points.length < 3 || spacingKm <= 0) return const [];
  final markers = <MapRouteDirectionMarker>[];
  var nextDistanceKm = points.first.distanceKm + spacingKm;
  for (var index = 1; index < points.length - 1; index++) {
    final point = points[index];
    if (point.distanceKm < nextDistanceKm) continue;
    final previous = points[index - 1];
    final next = points[index + 1];
    var bearing = _mapBearingDegrees(previous, next);
    if (direction.isReversed) bearing = (bearing + 180) % 360;
    markers.add((point: point, bearingDegrees: bearing));
    nextDistanceKm = point.distanceKm + spacingKm;
  }
  return List.unmodifiable(markers);
}

double _mapBearingDegrees(RoutePoint from, RoutePoint to) {
  final fromLat = from.lat * math.pi / 180;
  final toLat = to.lat * math.pi / 180;
  final deltaLng = (to.lng - from.lng) * math.pi / 180;
  final y = math.sin(deltaLng) * math.cos(toLat);
  final x =
      math.cos(fromLat) * math.sin(toLat) -
      math.sin(fromLat) * math.cos(toLat) * math.cos(deltaLng);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

({int startIndex, int finishIndex}) mapStageEndpointIndexes(
  List<TrailStage> stages,
  TrailDirection direction,
) {
  var startIndex = -1;
  var finishIndex = -1;
  double? startDistance;
  double? finishDistance;
  for (var index = 0; index < stages.length; index++) {
    final distance = stages[index].accumulatedDistanceKm;
    if (distance == null) continue;
    final startsEarlier =
        startDistance == null ||
        (direction.isReversed
            ? distance > startDistance
            : distance < startDistance);
    if (startsEarlier) {
      startIndex = index;
      startDistance = distance;
    }
    final finishesLater =
        finishDistance == null ||
        (direction.isReversed
            ? distance < finishDistance
            : distance > finishDistance);
    if (finishesLater) {
      finishIndex = index;
      finishDistance = distance;
    }
  }
  return (startIndex: startIndex, finishIndex: finishIndex);
}

List<int> mapVisibleStageIndexes({
  required List<int> locatedStageIndexes,
  required ({int startIndex, int finishIndex}) endpointIndexes,
  required bool stagesVisible,
  required bool stagesExplicitlyHidden,
  int? initialStageIndex,
  int? selectedStageIndex,
}) {
  if (stagesVisible) return List.unmodifiable(locatedStageIndexes);
  return locatedStageIndexes
      .where(
        (index) =>
            index == endpointIndexes.startIndex ||
            index == endpointIndexes.finishIndex ||
            index == selectedStageIndex ||
            (!stagesExplicitlyHidden && index == initialStageIndex),
      )
      .toList(growable: false);
}

List<int> mapVisibleIntermediateStageIndexes({
  required List<int> locatedStageIndexes,
  required ({int startIndex, int finishIndex}) endpointIndexes,
  required bool stagesVisible,
  required bool stagesExplicitlyHidden,
  int? initialStageIndex,
  int? selectedStageIndex,
}) {
  return mapVisibleStageIndexes(
        locatedStageIndexes: locatedStageIndexes,
        endpointIndexes: endpointIndexes,
        stagesVisible: stagesVisible,
        stagesExplicitlyHidden: stagesExplicitlyHidden,
        initialStageIndex: initialStageIndex,
        selectedStageIndex: selectedStageIndex,
      )
      .where(
        (index) =>
            index != endpointIndexes.startIndex &&
            index != endpointIndexes.finishIndex,
      )
      .toList(growable: false);
}

class MapScreen extends ConsumerWidget {
  const MapScreen({
    this.lodgingFilterStageId,
    this.initialStageIndex,
    this.initialLodging,
    this.initialLodgings = const [],
    this.initialExcursions = const [],
    this.initialDetours = const [],
    this.locationStageId,
    this.plannedStartDistanceKm,
    this.plannedFinishDistanceKm,
    this.accessToken = mapboxAccessToken,
    super.key,
  }) : assert(initialStageIndex == null || initialLodging == null),
       assert(initialLodging == null || initialLodgings.length == 0);

  final String? lodgingFilterStageId;
  final int? initialStageIndex;
  final Lodging? initialLodging;
  final List<Lodging> initialLodgings;
  final List<TrailExcursionRoute> initialExcursions;
  final List<TrailDetourRoute> initialDetours;
  final String? locationStageId;
  final double? plannedStartDistanceKm;
  final double? plannedFinishDistanceKm;
  final String accessToken;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final elevation = ref.watch(elevationProvider);
    final stagesValue = ref.watch(stagesProvider);
    final direction = ref.watch(trailDirectionProvider);
    final formatter = MeasurementFormatter(
      ref.watch(appSettingsProvider).measurementSystem,
    );
    final l10n = context.l10n;
    final sourceStages = stagesValue.hasValue
        ? stagesValue.requireValue
        : const <TrailStage>[];
    final stages = direction.isReversed
        ? sourceStages.reversed.toList(growable: false)
        : sourceStages;
    final routePoints = elevation.hasValue
        ? elevation.requireValue
        : const <RoutePoint>[];
    final offlineMap = accessToken.isEmpty
        ? null
        : ref.watch(offlineMapProvider);

    return Scaffold(
      backgroundColor: _sand,
      appBar: EurotrexChromeTheme.appBar(
        toolbarHeight: 76,
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.t('Trail map'),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 2),
            Text(
              key: const ValueKey('map-route-direction'),
              '${l10n.t('Cyprus-E4').toUpperCase()} · ${l10n.routeDirection(direction.isReversed ? l10n.larnakaAirport : l10n.pafosAirport, direction.isReversed ? l10n.pafosAirport : l10n.larnakaAirport).toUpperCase()}',
              maxLines: 2,
              softWrap: true,
              overflow: TextOverflow.visible,
              style: const TextStyle(
                color: Colors.white60,
                fontSize: 9,
                height: 1.2,
                letterSpacing: 0.8,
              ),
            ),
          ],
        ),
        actions: [
          ReportMenu(trailId: ref.watch(selectedTrailIdProvider)),
          if (offlineMap != null)
            _OfflineMapAppBarButton(
              state: offlineMap,
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                isScrollControlled: true,
                builder: (_) => _OfflineMapSheet(points: routePoints),
              ),
            ),
          const SizedBox(width: 6),
        ],
      ),
      body: accessToken.isEmpty
          ? const _MapboxSetupState()
          : elevation.when(
              skipLoadingOnRefresh: true,
              data: (points) => points.isEmpty
                  ? _EmptyRouteState(
                      onRetry: () =>
                          ref.read(elevationProvider.notifier).refresh(),
                    )
                  : _RouteMap(
                      accessToken: accessToken,
                      points: points,
                      stages: stages,
                      direction: direction,
                      formatter: formatter,
                      lodgingFilterStageId: lodgingFilterStageId,
                      initialStageIndex: initialStageIndex,
                      initialLodging: initialLodging,
                      initialLodgings: initialLodgings,
                      initialExcursions: initialExcursions,
                      initialDetours: initialDetours,
                      locationStageId: locationStageId,
                      plannedStartDistanceKm: plannedStartDistanceKm,
                      plannedFinishDistanceKm: plannedFinishDistanceKm,
                    ),
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => _EmptyRouteState(
                onRetry: () => ref.read(elevationProvider.notifier).refresh(),
              ),
            ),
    );
  }
}

class _OfflineMapAppBarButton extends StatelessWidget {
  const _OfflineMapAppBarButton({required this.state, required this.onPressed});

  final AsyncValue<OfflineMapState> state;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final value = state.value;
    final tooltip = switch (value?.phase) {
      OfflineMapPhase.ready => l10n.t('Offline map downloaded'),
      OfflineMapPhase.downloading => l10n.t('Downloading offline map'),
      OfflineMapPhase.failed when value?.failure == OfflineMapFailure.removal =>
        l10n.t('Offline map removal failed'),
      OfflineMapPhase.failed => l10n.t('Offline map download failed'),
      _ when state.isLoading => l10n.t('Checking offline map…'),
      _ => l10n.t('Offline map not downloaded'),
    };
    final icon = switch (value?.phase) {
      OfflineMapPhase.ready => const Icon(Icons.offline_pin_rounded),
      OfflineMapPhase.downloading => SizedBox.square(
        dimension: 21,
        child: CircularProgressIndicator(
          value: value?.progress,
          color: Colors.white,
          strokeWidth: 2.5,
        ),
      ),
      OfflineMapPhase.failed => const Icon(Icons.cloud_off_rounded),
      _ when state.isLoading => const SizedBox.square(
        dimension: 21,
        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
      ),
      _ => const Icon(Icons.download_for_offline_outlined),
    };
    return IconButton(
      key: const ValueKey('offline-map-button'),
      tooltip: tooltip,
      onPressed: onPressed,
      icon: icon,
    );
  }
}

class _OfflineMapSheet extends ConsumerWidget {
  const _OfflineMapSheet({required this.points});

  final List<RoutePoint> points;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncState = ref.watch(offlineMapProvider);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          4,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: asyncState.when(
          loading: () => const SizedBox(
            height: 210,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, _) => _OfflineMapSheetError(
            message: context.l10n.t('Offline map status could not be read.'),
            onRetry: () => ref.read(offlineMapProvider.notifier).refresh(),
          ),
          data: (state) => _OfflineMapSheetContent(
            state: state,
            canDownload: points.isNotEmpty,
            onDownload: () => downloadMapWithPurchase(context, ref, points),
            onRefresh: () => ref.read(offlineMapProvider.notifier).refresh(),
            onDelete: () => _confirmOfflineMapDelete(context, ref),
          ),
        ),
      ),
    );
  }
}

class _OfflineMapSheetContent extends StatelessWidget {
  const _OfflineMapSheetContent({
    required this.state,
    required this.canDownload,
    required this.onDownload,
    required this.onRefresh,
    required this.onDelete,
  });

  final OfflineMapState state;
  final bool canDownload;
  final VoidCallback onDownload;
  final VoidCallback onRefresh;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ready = state.phase == OfflineMapPhase.ready;
    final downloading = state.phase == OfflineMapPhase.downloading;
    final failed = state.phase == OfflineMapPhase.failed;
    final removalFailed = failed && state.failure == OfflineMapFailure.removal;
    final title = ready
        ? l10n.t('Offline map available')
        : downloading
        ? l10n.t('Downloading offline map')
        : removalFailed
        ? l10n.t('Offline map removal failed')
        : failed
        ? l10n.t('Offline map download failed')
        : l10n.t('Download offline map');
    final icon = ready
        ? Icons.offline_pin_rounded
        : downloading
        ? Icons.downloading_rounded
        : failed
        ? Icons.cloud_off_rounded
        : Icons.download_for_offline_outlined;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 44, color: ready ? _green : _ink),
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(
          ready
              ? l10n.t('The detailed Cyprus-E4 map is stored on this device.')
              : failed
              ? l10n.t(state.message ?? 'Please try the download again.')
              : l10n.t(
                  'Downloads a detailed corridor around the complete Cyprus-E4 for use without a connection.',
                ),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (downloading) ...[
          const SizedBox(height: 20),
          LinearProgressIndicator(value: state.progress),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('${(state.progress * 100).round()}%'),
              Text(formatOfflineBytes(state.completedBytes)),
            ],
          ),
        ] else if (ready && state.completedBytes > 0) ...[
          const SizedBox(height: 12),
          Text(
            formatOfflineBytes(state.completedBytes),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ],
        const SizedBox(height: 22),
        if (ready)
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('delete-offline-map'),
              style: FilledButton.styleFrom(
                backgroundColor: _red,
                foregroundColor: Colors.white,
              ),
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline_rounded),
              label: Text(l10n.t('Remove offline map')),
            ),
          )
        else if (removalFailed)
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('refresh-offline-map'),
              onPressed: onRefresh,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(l10n.t('Check again')),
            ),
          )
        else
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('download-offline-map'),
              onPressed: downloading || !canDownload ? null : onDownload,
              icon: downloading
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.download_rounded),
              label: Text(
                l10n.t(failed ? 'Try again' : 'Download offline map'),
              ),
            ),
          ),
        if (!canDownload && !ready) ...[
          const SizedBox(height: 10),
          Text(
            l10n.t('Download the route data first.'),
            style: const TextStyle(color: Colors.black54, fontSize: 12),
          ),
        ],
      ],
    );
  }
}

class _OfflineMapSheetError extends StatelessWidget {
  const _OfflineMapSheetError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 220,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.cloud_off_rounded, size: 42, color: _ink),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: onRetry,
            child: Text(context.l10n.t('Try again')),
          ),
        ],
      ),
    );
  }
}

Future<void> _confirmOfflineMapDelete(
  BuildContext context,
  WidgetRef ref,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(context.l10n.t('Remove offline map?')),
      content: Text(
        context.l10n.t(
          'The route, stages and elevation will remain offline. Only the offline map will be removed.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(context.l10n.t('Cancel')),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: _red,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(context.l10n.t('Remove')),
        ),
      ],
    ),
  );
  if (confirmed == true) {
    await ref.read(offlineMapProvider.notifier).delete();
  }
}

class _RouteMap extends ConsumerStatefulWidget {
  const _RouteMap({
    required this.accessToken,
    required this.points,
    required this.stages,
    required this.direction,
    required this.formatter,
    required this.lodgingFilterStageId,
    required this.initialStageIndex,
    required this.initialLodging,
    required this.initialLodgings,
    required this.initialExcursions,
    required this.initialDetours,
    required this.locationStageId,
    required this.plannedStartDistanceKm,
    required this.plannedFinishDistanceKm,
  });

  final String accessToken;
  final List<RoutePoint> points;
  final List<TrailStage> stages;
  final TrailDirection direction;
  final MeasurementFormatter formatter;
  final String? lodgingFilterStageId;
  final int? initialStageIndex;
  final Lodging? initialLodging;
  final List<Lodging> initialLodgings;
  final List<TrailExcursionRoute> initialExcursions;
  final List<TrailDetourRoute> initialDetours;
  final String? locationStageId;
  final double? plannedStartDistanceKm;
  final double? plannedFinishDistanceKm;

  @override
  ConsumerState<_RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends ConsumerState<_RouteMap> {
  late final CameraOptions _initialCamera;
  late final MapSession _session;
  late final bool _restoringCamera;
  late final bool _openAtLocation;
  late final bool _restoreGps;
  late final bool _restoreLodgings;
  late final bool _restoreExcursions;
  late final bool _restoreDetours;
  MapboxMap? _map;
  PolylineAnnotationManager? _routeManager;
  PolylineAnnotationManager? _directionsManager;
  late final PoiDirectionsController _directions;
  Future<void> _directionsRender = Future.value();
  TrailIssueLayer? _issueLayer;
  PointAnnotationManager? _directionMarkerManager;
  PointAnnotationManager? _endpointManager;
  PointAnnotationManager? _endpointLabelManager;
  Cancelable? _endpointTapListener;
  final Map<String, int> _endpointIndexByAnnotation = {};
  PointAnnotationManager? _stageManager;
  final _stageAnnotations = <int, PointAnnotation>{};
  PointAnnotation? _selectedStageAnnotation;
  Future<void> _stageRender = Future.value();
  Future<void> _lodgingRender = Future.value();
  final _lodgingAnnotations = <int, PointAnnotation>{};
  List<Lodging>? _renderedLodgings;
  CircleAnnotation? _lodgingSelectionAnnotation;
  int? _renderedLodgingSelection;
  PointAnnotationManager? _selectedStageManager;
  Cancelable? _selectedStageTapListener;
  Cancelable? _stageTapListener;
  final Map<String, int> _stageIndexByAnnotation = {};
  CircleAnnotationManager? _lodgingSelectionManager;
  PointAnnotationManager? _lodgingManager;
  Cancelable? _lodgingTapListener;
  final Map<String, int> _lodgingIndexByAnnotation = {};
  List<Lodging> _mappedLodgings = const [];
  PolylineAnnotationManager? _excursionRouteManager;
  Cancelable? _excursionTapListener;
  final Map<String, int> _excursionIndexByAnnotation = {};
  List<TrailExcursionRoute> _mappedExcursions = const [];
  PolylineAnnotationManager? _detourRouteManager;
  Cancelable? _detourTapListener;
  final Map<String, int> _detourIndexByAnnotation = {};
  List<TrailDetourRoute> _mappedDetours = const [];
  int? _selectedStageIndex;
  int? _selectedLodgingIndex;
  int? _selectedExcursionIndex;
  int? _selectedDetourIndex;
  bool _locating = false;
  bool _locationTrackingActive = false;
  final _cameraIntent = MapCameraIntent();
  int _gpsRequestGeneration = 0;
  StreamSubscription<geo.Position>? _positionSubscription;
  MapLocationWorker? _locationWorker;
  int? _gpsNearestStageIndex;
  double? _gpsDistanceFromTrailM;
  bool _stagesVisible = false;
  bool _stagesExplicitlyHidden = false;
  bool _changingStageVisibility = false;
  bool _lodgingsVisible = false;
  bool _changingLodgingVisibility = false;
  bool _lodgingsLoaded = false;
  bool _excursionsVisible = false;
  bool _changingExcursionVisibility = false;
  bool _excursionsLoaded = false;
  bool _detoursVisible = false;
  bool _changingDetourVisibility = false;
  bool _detoursLoaded = false;
  bool _openingLodgingBooking = false;
  bool _initialCameraApplied = false;
  MapBackground _background = MapBackground.terrain;
  bool _changingBackground = false;
  bool _threeD = false;
  bool _changingView = false;
  Size? _lastMapSize;
  int _stageSheetGeneration = 0;
  int _stageAnimationGeneration = 0;
  bool _stageEntranceActive = false;
  int _lodgingAnimationGeneration = 0;
  double _currentZoom = 7;
  int _currentStageVisibilityStride = mapStageVisibilityStride(7);
  bool _updatingZoomLayers = false;
  DateTime? _lastAnnotationTapAt;
  int _mapTapGeneration = 0;

  @override
  void initState() {
    super.initState();
    _directions = PoiDirectionsController(
      ref.read(poiDirectionsServiceProvider(widget.accessToken)),
    )..addListener(_directionsChanged);
    _session = ref.read(mapSessionProvider(ref.read(selectedTrailIdProvider)));
    _background = _session.background;
    _stagesVisible = _session.stagesVisible;
    _stagesExplicitlyHidden = _session.stagesExplicitlyHidden;
    _restoreGps = _session.gpsEnabled;
    _restoreLodgings = _session.lodgingsVisible;
    _restoreExcursions = _session.excursionsVisible;
    _restoreDetours = _session.detoursVisible;
    final savedCamera = _session.camera;
    _openAtLocation =
        widget.lodgingFilterStageId == null &&
        widget.initialStageIndex == null &&
        widget.initialLodging == null &&
        widget.initialLodgings.isEmpty &&
        widget.initialExcursions.isEmpty &&
        widget.initialDetours.isEmpty &&
        widget.plannedStartDistanceKm == null &&
        widget.plannedFinishDistanceKm == null;
    _restoringCamera = savedCamera != null && _openAtLocation;
    final first = widget.points.first;
    final last = widget.points.last;
    _initialCamera = _restoringCamera
        ? CameraOptions(
            center: savedCamera!.center,
            zoom: savedCamera.zoom,
            bearing: savedCamera.bearing,
            pitch: 0,
            padding: savedCamera.padding,
          )
        : CameraOptions(
            center: Point(
              coordinates: Position(
                (first.lng + last.lng) / 2,
                (first.lat + last.lat) / 2,
              ),
            ),
            zoom: 7,
            pitch: 0,
          );
  }

  @override
  void dispose() {
    _issueLayer?.dispose();
    _directions.dispose();
    _gpsRequestGeneration++;
    _stageAnimationGeneration++;
    _lodgingAnimationGeneration++;
    _endpointTapListener?.cancel();
    _stageTapListener?.cancel();
    _selectedStageTapListener?.cancel();
    _lodgingTapListener?.cancel();
    _excursionTapListener?.cancel();
    _detourTapListener?.cancel();
    _positionSubscription?.cancel();
    _locationWorker?.dispose();
    _map?.removeInteraction(_routeTapInteractionId);
    super.dispose();
  }

  Future<void> _onMapCreated(MapboxMap map) async {
    _map = map;
    await map.setCamera(_initialCamera);
    await map.gestures.updateSettings(
      GesturesSettings(
        simultaneousRotateAndPinchToZoomEnabled: false,
        increaseRotateThresholdWhenPinchingToZoom: true,
        rotateDecelerationEnabled: false,
      ),
    );
    // Use the same native compass as the 3D preview, including at north-up.
    await map.compass.updateSettings(
      CompassSettings(
        enabled: true,
        visibility: true,
        fadeWhenFacingNorth: false,
        clickable: true,
        position: OrnamentPosition.TOP_RIGHT,
        marginTop: 12,
        marginRight: 12,
      ),
    );
    final usesMetricUnits = widget.formatter.system == MeasurementSystem.metric;
    await map.scaleBar.updateSettings(
      ScaleBarSettings(
        isMetricUnits: usesMetricUnits,
        distanceUnits: usesMetricUnits
            ? DistanceUnits.METRIC
            : DistanceUnits.IMPERIAL,
      ),
    );
    map.addInteraction(
      TapInteraction.onMap(_handleMapTap, stopPropagation: false),
      interactionID: _routeTapInteractionId,
    );
    await _drawRoute(map);
    _directionsManager = await map.annotations.createPolylineAnnotationManager(
      id: 'eurotrex-poi-directions',
    );
    await _directionsManager!.setLineCap(LineCap.ROUND);
    await _directionsManager!.setLineJoin(LineJoin.ROUND);
  }

  Future<void> _onMapLoaded(MapLoadedEventData _) async {
    if (_initialCameraApplied || !mounted) return;
    final map = _map;
    if (map == null) return;
    _initialCameraApplied = true;
    _issueLayer = TrailIssueLayer(map, (issue) {
      if (!mounted) return;
      _recordAnnotationTap();
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: false,
        isScrollControlled: true,
        useSafeArea: true,
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.6,
        ),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        clipBehavior: Clip.antiAlias,
        backgroundColor: _sand,
        builder: (_) =>
            TrailIssueSheet(trailId: issue.trailId, issueId: issue.id),
      );
    });
    await _issueLayer!.update(
      ref.read(trailIssuesProvider(ref.read(selectedTrailIdProvider))).value ??
          const [],
    );
    await _drawEndpoints(map);
    await _drawStages(map, animate: true);
    if (!_openAtLocation && (_restoreGps || widget.locationStageId != null)) {
      try {
        unawaited(
          _startLocationTracking(focus: false, requestPermission: !_restoreGps),
        );
      } catch (_) {
        // Keep the selected stage usable if location rendering is unavailable.
      }
    }
    if (_restoreLodgings &&
        widget.initialLodging == null &&
        widget.initialLodgings.isEmpty) {
      await _toggleLodgings();
    }
    if (!mounted) return;
    if (_restoreExcursions && widget.initialExcursions.isEmpty) {
      await _toggleExcursions();
    }
    if (!mounted) return;
    if (_restoreDetours && widget.initialDetours.isEmpty) {
      await _toggleDetours();
    }
    if (!mounted) return;
    final initialExcursions = widget.initialExcursions
        .where((route) => route.points.length >= 2)
        .toList(growable: false);
    if (initialExcursions.isNotEmpty) {
      await _showInitialExcursions(initialExcursions);
    }
    final initialDetours = widget.initialDetours
        .where((route) => route.points.length >= 2)
        .toList(growable: false);
    if (initialDetours.isNotEmpty) {
      await _showInitialDetours(initialDetours);
    }
    final initialLodging = widget.initialLodging;
    if (initialLodging?.location != null) {
      await _showInitialLodging(initialLodging!);
      return;
    }
    final initialLodgings = _scopedLodgings(widget.initialLodgings);
    if (initialLodgings.isNotEmpty || widget.lodgingFilterStageId != null) {
      await _showInitialLodgings(initialLodgings);
    }
    final initialIndex = widget.initialStageIndex;
    if (initialIndex != null &&
        initialIndex >= 0 &&
        initialIndex < widget.stages.length) {
      if (initialLodgings.isEmpty &&
          initialExcursions.isEmpty &&
          initialDetours.isEmpty) {
        await _focusStage(initialIndex);
      } else {
        await _focusStageWithNearbyContent(
          initialIndex,
          lodgings: initialLodgings,
          excursions: initialExcursions,
          detours: initialDetours,
        );
      }
      // A pan/zoom while annotations load takes priority over initial focus.
      if (_cameraIntent.initialRequest != null) {
        await _selectStage(initialIndex);
      }
    } else {
      if (!_restoringCamera) await _fitRoute();
      // Explicit stage/lodging/planned-route views keep their intended target.
      // A gesture made while the map loads wins over automatic positioning.
      if (_openAtLocation && mounted && _cameraIntent.initialRequest != null) {
        await _startLocationTracking(initialZoom: 15, silent: true);
      }
    }
  }

  Future<void> _showInitialLodgings(List<Lodging> lodgings) async {
    final map = _map;
    if (map == null) return;
    setState(() {
      _mappedLodgings = _scopedLodgings(lodgings);
      _lodgingsVisible = true;
      _session.lodgingsVisible = true;
      _lodgingsLoaded = false;
      _selectedLodgingIndex = null;
    });
    await _drawLodgings(map, animate: true);
  }

  Future<void> _showInitialExcursions(
    List<TrailExcursionRoute> excursions,
  ) async {
    final map = _map;
    if (map == null || excursions.isEmpty) return;
    setState(() {
      _mappedExcursions = excursions;
      _excursionsVisible = true;
      _session.excursionsVisible = true;
      _excursionsLoaded = false;
    });
    await _drawExcursions(map);
  }

  Future<void> _showInitialDetours(List<TrailDetourRoute> detours) async {
    final map = _map;
    if (map == null || detours.isEmpty) return;
    setState(() {
      _mappedDetours = detours;
      _detoursVisible = true;
      _session.detoursVisible = true;
      _detoursLoaded = false;
    });
    await _drawDetours(map);
  }

  Future<void> _showInitialLodging(Lodging lodging) async {
    final map = _map;
    final location = lodging.location;
    if (map == null || location == null) return;
    final point = Point(
      coordinates: Position(location.longitude, location.latitude),
    );
    setState(() {
      _mappedLodgings = [lodging];
      _lodgingsVisible = true;
      _session.lodgingsVisible = true;
      _selectedLodgingIndex = 0;
      _selectedStageIndex = null;
    });
    await _drawLodgings(map, animate: true);
    if (mounted && _cameraIntent.initialRequest != null) {
      await map.flyTo(
        CameraOptions(center: point, zoom: 15, bearing: 0),
        MapAnimationOptions(duration: 700, startDelay: 0),
      );
    }
    await _hydrateInitialLodgingLayer(lodging);
  }

  Future<void> _hydrateInitialLodgingLayer(Lodging initialLodging) async {
    List<Lodging> lodgings;
    try {
      lodgings = await ref.read(lodgingsForTrailProvider.future);
    } catch (_) {
      if (mounted) ref.invalidate(lodgingsForTrailProvider);
      return;
    }
    if (!mounted) return;

    final lodgingsById = <String, Lodging>{
      for (final lodging in lodgings)
        if (lodging.location != null) lodging.id: lodging,
    };
    lodgingsById.putIfAbsent(initialLodging.id, () => initialLodging);
    final mappedLodgings = lodgingsById.values.toList(growable: false);
    final selectedId = switch (_selectedLodgingIndex) {
      final index? when index >= 0 && index < _mappedLodgings.length =>
        _mappedLodgings[index].id,
      _ => null,
    };
    final selectedIndex = selectedId == null
        ? -1
        : mappedLodgings.indexWhere((lodging) => lodging.id == selectedId);
    setState(() {
      _mappedLodgings = mappedLodgings;
      _lodgingsLoaded = true;
      _selectedLodgingIndex = selectedIndex < 0 ? null : selectedIndex;
    });
    final map = _map;
    if (_lodgingsVisible && map != null) {
      await _drawLodgings(map);
    }
  }

  Future<void> _drawRoute(MapboxMap map) async {
    final previousManager = _routeManager;
    if (previousManager != null) {
      await map.annotations.removeAnnotationManager(previousManager);
    }
    final manager = await map.annotations.createPolylineAnnotationManager();
    _routeManager = manager;
    await manager.setLineCap(LineCap.ROUND);
    await manager.setLineJoin(LineJoin.ROUND);
    await manager.create(
      PolylineAnnotationOptions(
        geometry: LineString(
          coordinates: [
            for (final point in widget.points) Position(point.lng, point.lat),
          ],
        ),
        lineColor: _routeBlue.toARGB32(),
        lineWidth: 5,
        lineBorderColor: Colors.white.toARGB32(),
        lineBorderWidth: 1.5,
        lineOpacity: 0.95,
      ),
    );
    final plannedStart = widget.plannedStartDistanceKm;
    final plannedFinish = widget.plannedFinishDistanceKm;
    if (plannedStart != null && plannedFinish != null) {
      final minimumDistance = math.min(plannedStart, plannedFinish);
      final maximumDistance = math.max(plannedStart, plannedFinish);
      final highlightedPoints = widget.points
          .where(
            (point) =>
                point.distanceKm >= minimumDistance - 0.01 &&
                point.distanceKm <= maximumDistance + 0.01,
          )
          .toList(growable: false);
      if (highlightedPoints.length >= 2) {
        await manager.create(
          PolylineAnnotationOptions(
            geometry: LineString(
              coordinates: [
                for (final point in highlightedPoints)
                  Position(point.lng, point.lat),
              ],
            ),
            lineColor: _yellow.toARGB32(),
            lineWidth: 8,
            lineBorderColor: Colors.white.toARGB32(),
            lineBorderWidth: 2,
            lineOpacity: 1,
          ),
        );
      }
    }
  }

  Future<void> _drawDirectionMarkers(MapboxMap map) async {
    final previousManager = _directionMarkerManager;
    _directionMarkerManager = null;
    if (previousManager != null) {
      await map.annotations.removeAnnotationManager(previousManager);
    }
    if (_currentZoom < _directionMarkerMinimumZoom) return;

    final markers = mapRouteDirectionMarkers(widget.points, widget.direction);
    if (markers.isEmpty) return;
    final manager = await map.annotations.createPointAnnotationManager(
      below: _endpointManager?.id,
    );
    _directionMarkerManager = manager;
    await manager.setTextAllowOverlap(false);
    await manager.setTextIgnorePlacement(false);
    await manager.setTextRotationAlignment(TextRotationAlignment.MAP);
    await manager.createMulti([
      for (final marker in markers)
        PointAnnotationOptions(
          geometry: Point(
            coordinates: Position(marker.point.lng, marker.point.lat),
          ),
          textField: '➤',
          textRotate: marker.bearingDegrees - 90,
          textSize: 13,
          textColor: _routeBlue.withValues(alpha: 0.72).toARGB32(),
          textHaloColor: Colors.white.withValues(alpha: 0.88).toARGB32(),
          textHaloWidth: 1.5,
          symbolSortKey: 0,
        ),
    ]);
  }

  Future<void> _removeExcursionRoutes(MapboxMap map) async {
    _excursionTapListener?.cancel();
    _excursionTapListener = null;
    _excursionIndexByAnnotation.clear();
    final manager = _excursionRouteManager;
    _excursionRouteManager = null;
    if (manager != null) {
      await map.annotations.removeAnnotationManager(manager);
    }
  }

  Future<void> _drawExcursions(MapboxMap map) async {
    await _removeExcursionRoutes(map);
    if (!_excursionsVisible) return;

    final routes = _mappedExcursions
        .where((route) => route.points.length >= 2)
        .toList(growable: false);
    if (routes.isEmpty) return;
    final manager = await map.annotations.createPolylineAnnotationManager(
      below: _endpointManager?.id,
    );
    _excursionRouteManager = manager;
    for (var index = 0; index < routes.length; index++) {
      final route = routes[index];
      final annotation = await manager.create(
        PolylineAnnotationOptions(
          geometry: LineString(
            coordinates: [
              for (final point in route.points) Position(point.lng, point.lat),
            ],
          ),
          lineColor: _excursionLightBlue.toARGB32(),
          lineWidth: 5,
          lineBorderColor: Colors.white.toARGB32(),
          lineBorderWidth: 1.5,
          lineOpacity: 0.95,
        ),
      );
      _excursionIndexByAnnotation[annotation.id] = index;
    }
    _excursionTapListener = manager.tapEvents(
      onTap: (annotation) {
        final routeIndex = _excursionIndexByAnnotation[annotation.id];
        if (routeIndex == null || !mounted) return;
        _recordAnnotationTap();
        _selectExcursion(routeIndex);
      },
    );
  }

  Future<void> _removeDetourRoutes(MapboxMap map) async {
    _detourTapListener?.cancel();
    _detourTapListener = null;
    _detourIndexByAnnotation.clear();
    final manager = _detourRouteManager;
    _detourRouteManager = null;
    if (manager != null) {
      await map.annotations.removeAnnotationManager(manager);
    }
  }

  Future<void> _drawDetours(MapboxMap map) async {
    await _removeDetourRoutes(map);
    if (!_detoursVisible) return;

    final routes = _mappedDetours
        .where((route) => route.points.length >= 2)
        .toList(growable: false);
    if (routes.isEmpty) return;
    final manager = await map.annotations.createPolylineAnnotationManager(
      below: _endpointManager?.id,
    );
    _detourRouteManager = manager;
    for (var index = 0; index < routes.length; index++) {
      final route = routes[index];
      final annotation = await manager.create(
        PolylineAnnotationOptions(
          geometry: LineString(
            coordinates: [
              for (final point in route.points) Position(point.lng, point.lat),
            ],
          ),
          lineColor: _detourPurple.toARGB32(),
          lineWidth: 5,
          lineBorderColor: Colors.white.toARGB32(),
          lineBorderWidth: 1.5,
          lineOpacity: 0.95,
        ),
      );
      _detourIndexByAnnotation[annotation.id] = index;
    }
    _detourTapListener = manager.tapEvents(
      onTap: (annotation) {
        final routeIndex = _detourIndexByAnnotation[annotation.id];
        if (routeIndex == null || !mounted) return;
        _recordAnnotationTap();
        _selectDetour(routeIndex);
      },
    );
  }

  List<({int index, TrailStage stage, RoutePoint point})> _locatedStages() {
    final locatedStages = <({int index, TrailStage stage, RoutePoint point})>[];
    for (var index = 0; index < widget.stages.length; index++) {
      final stage = widget.stages[index];
      final distance = stage.accumulatedDistanceKm;
      if (distance == null) continue;
      locatedStages.add((
        index: index,
        stage: stage,
        point: routePointNearestDistance(widget.points, distance),
      ));
    }
    return locatedStages;
  }

  Future<void> _drawEndpoints(MapboxMap map) async {
    final l10n = context.l10n;
    _endpointTapListener?.cancel();
    _endpointTapListener = null;
    final previousManager = _endpointManager;
    if (previousManager != null) {
      await map.annotations.removeAnnotationManager(previousManager);
    }
    final previousLabelManager = _endpointLabelManager;
    if (previousLabelManager != null) {
      await map.annotations.removeAnnotationManager(previousLabelManager);
    }
    _endpointManager = null;
    _endpointLabelManager = null;
    _endpointIndexByAnnotation.clear();

    final locatedStages = _locatedStages();
    if (locatedStages.isEmpty) return;
    final endpointIndexes = mapStageEndpointIndexes(
      widget.stages,
      widget.direction,
    );
    final startStage = locatedStages.firstWhere(
      (item) => item.index == endpointIndexes.startIndex,
    );
    final endStage = locatedStages.firstWhere(
      (item) => item.index == endpointIndexes.finishIndex,
    );
    final endpointStages = startStage.index == endStage.index
        ? [startStage]
        : [startStage, endStage];
    final endpointFlags = await Future.wait([
      mapFlagMarkerImage(_green),
      mapFlagMarkerImage(_red),
    ]);
    final manager = await map.annotations.createPointAnnotationManager();
    _endpointManager = manager;
    await manager.setIconAllowOverlap(true);
    await manager.setIconIgnorePlacement(true);
    final annotations = await manager.createMulti([
      for (final item in endpointStages)
        PointAnnotationOptions(
          geometry: Point(
            coordinates: Position(item.point.lng, item.point.lat),
          ),
          image: item.index == startStage.index
              ? endpointFlags[0]
              : endpointFlags[1],
          iconAnchor: IconAnchor.BOTTOM,
          iconSize: 1.75,
          symbolSortKey: 3,
          customData: {'stageIndex': item.index, 'name': item.stage.name},
        ),
    ]);
    for (var index = 0; index < annotations.length; index++) {
      final annotation = annotations[index];
      if (annotation != null) {
        _endpointIndexByAnnotation[annotation.id] = endpointStages[index].index;
      }
    }
    _endpointTapListener = manager.tapEvents(
      onTap: (annotation) {
        final stageIndex = _endpointIndexByAnnotation[annotation.id];
        if (stageIndex == null || !mounted) return;
        _recordAnnotationTap();
        _selectStage(stageIndex);
      },
    );

    final labelManager = await map.annotations.createPointAnnotationManager();
    _endpointLabelManager = labelManager;
    await labelManager.setTextAllowOverlap(true);
    await labelManager.setTextIgnorePlacement(true);
    await labelManager.createMulti([
      for (final item in endpointStages)
        PointAnnotationOptions(
          geometry: Point(
            coordinates: Position(item.point.lng, item.point.lat),
          ),
          textField: item.index == startStage.index
              ? l10n.t('Start').toUpperCase()
              : l10n.t('Finish').toUpperCase(),
          textAnchor: TextAnchor.TOP,
          textOffset: [0, 1.2],
          textSize: 11,
          textColor: _ink.toARGB32(),
          textHaloColor: Colors.white.toARGB32(),
          textHaloWidth: 1.5,
        ),
    ]);
  }

  Future<void> _drawStages(
    MapboxMap map, {
    bool animate = false,
    bool reset = false,
  }) {
    final generation = ++_stageAnimationGeneration;
    final work = _stageRender.then((_) async {
      if (!mounted) return;
      if (reset) {
        _stageTapListener?.cancel();
        _selectedStageTapListener?.cancel();
        _stageTapListener = null;
        _selectedStageTapListener = null;
        if (_stageManager case final manager?) {
          await map.annotations.removeAnnotationManager(manager);
        }
        if (_selectedStageManager case final manager?) {
          await map.annotations.removeAnnotationManager(manager);
        }
        _stageManager = null;
        _selectedStageManager = null;
        _selectedStageAnnotation = null;
        _stageAnnotations.clear();
        _stageIndexByAnnotation.clear();
      }
      await _updateStages(
        map,
        animate: animate,
        animationGeneration: generation,
      );
    });
    _stageRender = work.catchError((Object _) {});
    return work;
  }

  Future<void> _updateStages(
    MapboxMap map, {
    required bool animate,
    required int animationGeneration,
  }) async {
    final shouldAnimate = animate && !MediaQuery.disableAnimationsOf(context);
    final locatedStages = _locatedStages();
    if (locatedStages.isEmpty) return;
    final endpointIndexes = mapStageEndpointIndexes(
      widget.stages,
      widget.direction,
    );
    final selected = locatedStages
        .where((item) => item.index == _selectedStageIndex)
        .firstOrNull;
    final visibleStageIndexes = mapVisibleIntermediateStageIndexes(
      locatedStageIndexes: [
        for (final locatedStage in locatedStages) locatedStage.index,
      ],
      endpointIndexes: endpointIndexes,
      stagesVisible: _stagesVisible,
      stagesExplicitlyHidden: _stagesExplicitlyHidden,
      initialStageIndex: widget.initialStageIndex,
      selectedStageIndex: _selectedStageIndex,
    );
    final progressiveStageIndexes = _stagesVisible
        ? mapProgressiveStageIndexes(
            stageIndexes: visibleStageIndexes,
            zoom: _currentZoom,
            selectedStageIndex: _selectedStageIndex,
          )
        : visibleStageIndexes;
    final displayedStageIndexes = progressiveStageIndexes.toSet();
    final displayedStages = locatedStages
        .where(
          (item) =>
              displayedStageIndexes.contains(item.index) &&
              item.index != _selectedStageIndex,
        )
        .toList(growable: false);

    final stageIcon = await mapStagePinImage();
    var manager = _stageManager;
    if (manager == null) {
      manager = await map.annotations.createPointAnnotationManager();
      _stageManager = manager;
      await manager.setIconAllowOverlap(false);
      await manager.setIconIgnorePlacement(false);
      await manager.setTextAllowOverlap(false);
      await manager.setTextIgnorePlacement(false);
      _stageTapListener = manager.tapEvents(
        onTap: (annotation) {
          final index = _stageIndexByAnnotation[annotation.id];
          if (index == null || !mounted) return;
          _recordAnnotationTap();
          _selectStage(index);
        },
      );
    }
    final wanted = displayedStages.map((item) => item.index).toSet();
    final removed = _stageAnnotations.keys
        .where((index) => !wanted.contains(index))
        .toList();
    if (removed.isNotEmpty) {
      await manager.deleteMulti([
        for (final index in removed) _stageAnnotations[index]!,
      ]);
      for (final index in removed) {
        _stageIndexByAnnotation.remove(_stageAnnotations.remove(index)!.id);
      }
    }
    final added = displayedStages
        .where((item) => !_stageAnnotations.containsKey(item.index))
        .toList();
    if (!shouldAnimate && _stageEntranceActive) {
      await Future.wait([
        manager.setIconTranslate([0, 0]),
        manager.setIconOpacity(1),
        manager.setTextTranslate([0, 0]),
        manager.setTextOpacity(1),
      ]);
      _stageEntranceActive = false;
    }
    if (shouldAnimate) {
      _stageEntranceActive = true;
      await Future.wait([
        manager.setIconTranslateAnchor(IconTranslateAnchor.VIEWPORT),
        manager.setIconTranslate([0, -_stageDropDistance]),
        manager.setIconOpacity(0),
        manager.setTextTranslateAnchor(TextTranslateAnchor.VIEWPORT),
        manager.setTextTranslate([0, -_stageDropDistance]),
        manager.setTextOpacity(0),
      ]);
    }
    if (added.isNotEmpty) {
      final annotations = await manager.createMulti([
        for (final item in added)
          PointAnnotationOptions(
            geometry: Point(
              coordinates: Position(item.point.lng, item.point.lat),
            ),
            image: stageIcon,
            iconAnchor: IconAnchor.BOTTOM,
            iconSize: 1.0,
            symbolSortKey: 1,
            customData: {'stageIndex': item.index, 'name': item.stage.name},
          ),
      ]);
      for (var i = 0; i < annotations.length; i++) {
        if (annotations[i] case final annotation?) {
          _stageAnnotations[added[i].index] = annotation;
          _stageIndexByAnnotation[annotation.id] = added[i].index;
        }
      }
    }
    // Selection has its own always-visible layer; only this pin changes.
    if (selected != null && displayedStageIndexes.contains(selected.index)) {
      var selectedManager = _selectedStageManager;
      if (selectedManager == null) {
        selectedManager = await map.annotations.createPointAnnotationManager();
        _selectedStageManager = selectedManager;
        await selectedManager.setIconAllowOverlap(true);
        await selectedManager.setIconIgnorePlacement(true);
        _selectedStageTapListener = selectedManager.tapEvents(
          onTap: (_) {
            final index = _selectedStageIndex;
            if (!mounted || index == null) return;
            _recordAnnotationTap();
            _selectStage(index);
          },
        );
      }
      final geometry = Point(
        coordinates: Position(selected.point.lng, selected.point.lat),
      );
      final annotation = _selectedStageAnnotation;
      if (annotation == null) {
        _selectedStageAnnotation = await selectedManager.create(
          PointAnnotationOptions(
            geometry: geometry,
            image: stageIcon,
            iconAnchor: IconAnchor.BOTTOM,
            iconSize: 1.25,
            customData: {
              'stageIndex': selected.index,
              'name': selected.stage.name,
            },
          ),
        );
      } else if (annotation.geometry.coordinates != geometry.coordinates) {
        annotation.geometry = geometry;
        annotation.customData = {
          'stageIndex': selected.index,
          'name': selected.stage.name,
        };
        await selectedManager.update(annotation);
      }
    } else if (_selectedStageAnnotation case final annotation?) {
      await _selectedStageManager?.delete(annotation);
      _selectedStageAnnotation = null;
    }
    if (shouldAnimate) {
      await _animateStageEntrance(manager, animationGeneration);
      if (animationGeneration == _stageAnimationGeneration) {
        _stageEntranceActive = false;
      }
    }
  }

  Future<void> _removeLodgingAnnotations(MapboxMap map) {
    _lodgingAnimationGeneration++;
    final work = _lodgingRender.then((_) => _clearLodgingAnnotations(map));
    _lodgingRender = work.catchError((Object _) {});
    return work;
  }

  Future<void> _clearLodgingAnnotations(MapboxMap map) async {
    _lodgingAnimationGeneration++;
    _lodgingTapListener?.cancel();
    _lodgingTapListener = null;
    final previousManager = _lodgingManager;
    final previousSelectionManager = _lodgingSelectionManager;
    _lodgingManager = null;
    _lodgingSelectionManager = null;
    _lodgingIndexByAnnotation.clear();
    _lodgingAnnotations.clear();
    _renderedLodgings = null;
    _lodgingSelectionAnnotation = null;
    _renderedLodgingSelection = null;
    if (previousManager != null) {
      await map.annotations.removeAnnotationManager(previousManager);
    }
    if (previousSelectionManager != null) {
      await map.annotations.removeAnnotationManager(previousSelectionManager);
    }
  }

  Future<void> _drawLodgings(
    MapboxMap map, {
    bool animate = false,
    bool reset = false,
  }) {
    final work = _lodgingRender.then((_) async {
      if (!mounted) return;
      await _updateLodgings(map, animate: animate, reset: reset);
    });
    _lodgingRender = work.catchError((Object _) {});
    return work;
  }

  Future<void> _updateLodgings(
    MapboxMap map, {
    required bool animate,
    required bool reset,
  }) async {
    if (!reset &&
        _lodgingManager != null &&
        identical(_renderedLodgings, _mappedLodgings) &&
        _lodgingsVisible) {
      for (final index in {
        _renderedLodgingSelection,
        _selectedLodgingIndex,
      }.whereType<int>()) {
        final annotation = _lodgingAnnotations[index];
        if (annotation == null) continue;
        final size = index == _selectedLodgingIndex ? 1.55 : 1.4;
        if (annotation.iconSize != size) {
          annotation.iconSize = size;
          annotation.symbolSortKey = index == _selectedLodgingIndex ? 2 : 1;
          await _lodgingManager!.update(annotation);
        }
      }
      await _updateLodgingSelection(map);
      _renderedLodgingSelection = _selectedLodgingIndex;
      return;
    }
    final animationsDisabled = MediaQuery.disableAnimationsOf(context);
    await _clearLodgingAnnotations(map);
    if (!_lodgingsVisible || _mappedLodgings.isEmpty) return;
    final animationGeneration = _lodgingAnimationGeneration;
    final shouldAnimate = animate && !animationsDisabled;
    await _updateLodgingSelection(map);
    final markerImages = {
      for (final lodging in _mappedLodgings)
        lodgingMakiIconName(lodging.type): await lodgingMarkerImage(
          lodging.type,
        ),
    };

    final manager = await map.annotations.createPointAnnotationManager();
    _lodgingManager = manager;
    await manager.setIconAllowOverlap(true);
    await manager.setIconIgnorePlacement(true);
    await manager.setTextAllowOverlap(true);
    await manager.setTextIgnorePlacement(true);
    if (shouldAnimate) {
      await Future.wait([
        manager.setIconTranslateAnchor(IconTranslateAnchor.VIEWPORT),
        manager.setIconTranslate([0, -_lodgingDropDistance]),
        manager.setIconOpacity(0),
        manager.setTextTranslateAnchor(TextTranslateAnchor.VIEWPORT),
        manager.setTextTranslate([0, -_lodgingDropDistance]),
        manager.setTextOpacity(0),
      ]);
    }
    final annotations = await manager.createMulti([
      for (var index = 0; index < _mappedLodgings.length; index++) ...[
        PointAnnotationOptions(
          geometry: Point(
            coordinates: Position(
              _mappedLodgings[index].location!.longitude,
              _mappedLodgings[index].location!.latitude,
            ),
          ),
          image: markerImages[lodgingMakiIconName(_mappedLodgings[index].type)],
          iconSize: index == _selectedLodgingIndex ? 1.55 : 1.4,
          symbolSortKey: index == _selectedLodgingIndex ? 2 : 1,
          customData: {
            'lodgingIndex': index,
            'name': _mappedLodgings[index].name ?? '',
            'maki': lodgingMakiIconName(_mappedLodgings[index].type),
          },
        ),
      ],
    ]);

    for (var index = 0; index < annotations.length; index++) {
      final annotation = annotations[index];
      if (annotation != null) {
        _lodgingIndexByAnnotation[annotation.id] = index;
        _lodgingAnnotations[index] = annotation;
      }
    }
    _renderedLodgings = _mappedLodgings;
    _renderedLodgingSelection = _selectedLodgingIndex;
    _lodgingTapListener = manager.tapEvents(
      onTap: (annotation) {
        final lodgingIndex = _lodgingIndexByAnnotation[annotation.id];
        if (lodgingIndex == null || !mounted) return;
        _recordAnnotationTap();
        if (lodgingIndex == _selectedLodgingIndex) {
          _openSelectedLodgingBooking();
          return;
        }
        _selectLodging(lodgingIndex);
      },
    );
    if (shouldAnimate) {
      await _animateLodgingEntrance(manager, animationGeneration);
    }
  }

  Future<void> _updateLodgingSelection(MapboxMap map) async {
    final index = _selectedLodgingIndex;
    final location =
        index == null || index < 0 || index >= _mappedLodgings.length
        ? null
        : _mappedLodgings[index].location;
    var manager = _lodgingSelectionManager;
    if (manager == null) {
      manager = await map.annotations.createCircleAnnotationManager();
      _lodgingSelectionManager = manager;
      await manager.setCirclePitchAlignment(CirclePitchAlignment.VIEWPORT);
      await manager.setCirclePitchScale(CirclePitchScale.VIEWPORT);
    }
    if (location == null) {
      if (_lodgingSelectionAnnotation case final annotation?) {
        await _lodgingSelectionManager?.delete(annotation);
      }
      _lodgingSelectionAnnotation = null;
      return;
    }
    final geometry = Point(
      coordinates: Position(location.longitude, location.latitude),
    );
    final annotation = _lodgingSelectionAnnotation;
    if (annotation != null) {
      annotation.geometry = geometry;
      await manager.update(annotation);
    } else {
      _lodgingSelectionAnnotation = await manager.create(
        CircleAnnotationOptions(
          geometry: geometry,
          circleRadius: mapSelectedLodgingRingRadius,
          circleColor: Colors.transparent.toARGB32(),
          circleOpacity: 0,
          circleStrokeColor: EurotrexPalette.blue.toARGB32(),
          circleStrokeWidth: mapSelectedLodgingRingWidth,
          circleStrokeOpacity: 1,
          circleSortKey: 0,
        ),
      );
    }
  }

  Future<void> _animateStageEntrance(
    PointAnnotationManager manager,
    int generation,
  ) async {
    for (var step = 1; step <= _markerEntranceSteps; step++) {
      if (!mounted ||
          generation != _stageAnimationGeneration ||
          _stageManager != manager) {
        return;
      }
      final progress = step / _markerEntranceSteps;
      final opacity = Curves.easeOut.transform(progress);
      final drop = Curves.easeOutBack.transform(progress);
      final offset = -_stageDropDistance * (1 - drop);
      try {
        await Future.wait([
          manager.setIconTranslate([0, offset]),
          manager.setIconOpacity(opacity),
          manager.setTextTranslate([0, offset]),
          manager.setTextOpacity(opacity),
        ]);
      } catch (_) {
        return;
      }
      if (step < _markerEntranceSteps) {
        await Future<void>.delayed(_markerEntranceFrame);
      }
    }
  }

  Future<void> _animateLodgingEntrance(
    PointAnnotationManager manager,
    int generation,
  ) async {
    for (var step = 1; step <= _markerEntranceSteps; step++) {
      if (!mounted ||
          generation != _lodgingAnimationGeneration ||
          _lodgingManager != manager) {
        return;
      }
      final progress = step / _markerEntranceSteps;
      final opacity = Curves.easeOut.transform(progress);
      final drop = Curves.easeOutBack.transform(progress);
      final offset = -_lodgingDropDistance * (1 - drop);
      try {
        await Future.wait([
          manager.setIconTranslate([0, offset]),
          manager.setIconOpacity(opacity),
          manager.setTextTranslate([0, offset]),
          manager.setTextOpacity(opacity),
        ]);
      } catch (_) {
        return;
      }
      if (step < _markerEntranceSteps) {
        await Future<void>.delayed(_markerEntranceFrame);
      }
    }
  }

  Future<void> _toggleLodgings() async {
    final map = _map;
    if (map == null || _changingLodgingVisibility) return;
    setState(() => _changingLodgingVisibility = true);
    try {
      if (_lodgingsVisible) {
        setState(() {
          _lodgingsVisible = false;
          _selectedLodgingIndex = null;
        });
        await _removeLodgingAnnotations(map);
        return;
      }

      if (!_lodgingsLoaded) {
        final lodgings = widget.lodgingFilterStageId == null
            ? await ref.read(lodgingsForTrailProvider.future)
            : widget.initialLodgings;
        if (!mounted) return;
        _mappedLodgings = _scopedLodgings(lodgings);
        _lodgingsLoaded = true;
      }
      if (_mappedLodgings.isEmpty && widget.lodgingFilterStageId == null) {
        _showMessage('No accommodation locations are available on the map.');
        return;
      }

      setState(() => _lodgingsVisible = true);
      await _drawLodgings(map, animate: true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _lodgingsVisible = false;
          _selectedLodgingIndex = null;
        });
        ref.invalidate(lodgingsForTrailProvider);
        try {
          await _removeLodgingAnnotations(map);
        } catch (_) {
          // The map layer may already have been removed by the native SDK.
        }
        _showMessage('Accommodation locations are currently unavailable.');
      }
    } finally {
      if (mounted) {
        setState(() => _changingLodgingVisibility = false);
        _session.lodgingsVisible = _lodgingsVisible;
      }
    }
  }

  Future<void> _toggleExcursions() async {
    final map = _map;
    if (map == null || _changingExcursionVisibility) return;
    setState(() => _changingExcursionVisibility = true);
    try {
      if (_excursionsVisible) {
        setState(() {
          _excursionsVisible = false;
          _selectedExcursionIndex = null;
        });
        await _removeExcursionRoutes(map);
        return;
      }

      if (!_excursionsLoaded) {
        final routes = await ref.read(excursionRoutesForTrailProvider.future);
        if (!mounted) return;
        _mappedExcursions = routes
            .where((route) => route.points.length >= 2)
            .toList(growable: false);
        _excursionsLoaded = true;
      }
      if (_mappedExcursions.isEmpty) {
        _showMessage('No excursion routes are available on the map.');
        return;
      }

      setState(() => _excursionsVisible = true);
      await _drawExcursions(map);
    } catch (_) {
      if (mounted) {
        setState(() => _excursionsVisible = false);
        ref.invalidate(excursionRoutesForTrailProvider);
        try {
          await _removeExcursionRoutes(map);
        } catch (_) {
          // The map layer may already have been removed by the native SDK.
        }
        _showMessage('Excursion routes are currently unavailable.');
      }
    } finally {
      if (mounted) {
        setState(() => _changingExcursionVisibility = false);
        _session.excursionsVisible = _excursionsVisible;
      }
    }
  }

  Future<void> _toggleDetours() async {
    final map = _map;
    if (map == null || _changingDetourVisibility) return;
    setState(() => _changingDetourVisibility = true);
    try {
      if (_detoursVisible) {
        setState(() {
          _detoursVisible = false;
          _selectedDetourIndex = null;
        });
        await _removeDetourRoutes(map);
        return;
      }

      if (!_detoursLoaded) {
        final routes = await ref.read(detourRoutesForTrailProvider.future);
        if (!mounted) return;
        _mappedDetours = routes
            .where((route) => route.points.length >= 2)
            .toList(growable: false);
        _detoursLoaded = true;
      }
      if (_mappedDetours.isEmpty) {
        _showMessage('No detour routes are available on the map.');
        return;
      }

      setState(() => _detoursVisible = true);
      await _drawDetours(map);
    } catch (_) {
      if (mounted) {
        setState(() => _detoursVisible = false);
        ref.invalidate(detourRoutesForTrailProvider);
        try {
          await _removeDetourRoutes(map);
        } catch (_) {
          // The map layer may already have been removed by the native SDK.
        }
        _showMessage('Detour routes are currently unavailable.');
      }
    } finally {
      if (mounted) {
        setState(() => _changingDetourVisibility = false);
        _session.detoursVisible = _detoursVisible;
      }
    }
  }

  Future<void> _toggleStages() async {
    final map = _map;
    if (map == null || _changingStageVisibility) return;
    if (_stagesVisible &&
        _selectedStageIndex != null &&
        !_isEndpointStageIndex(_selectedStageIndex)) {
      _directions.clear();
    }
    setState(() => _changingStageVisibility = true);
    try {
      setState(() {
        _stagesVisible = !_stagesVisible;
        _stagesExplicitlyHidden = !_stagesVisible;
        _session.stagesVisible = _stagesVisible;
        _session.stagesExplicitlyHidden = _stagesExplicitlyHidden;
        if (!_stagesVisible && !_isEndpointStageIndex(_selectedStageIndex)) {
          _selectedStageIndex = null;
        }
      });
      await _drawStages(map, animate: _stagesVisible);
    } finally {
      if (mounted) {
        setState(() => _changingStageVisibility = false);
        _session.stagesVisible = _stagesVisible;
        _session.stagesExplicitlyHidden = _stagesExplicitlyHidden;
      }
    }
  }

  Future<void> _selectStage(
    int stageIndex, {
    bool centerOnSelection = true,
  }) async {
    final cameraRequest = _cameraIntent.requestFocus();
    _directions.clear();
    final map = _map;
    final selected = _locatedStages()
        .where((item) => item.index == stageIndex)
        .firstOrNull;
    if (map == null || selected == null) return;
    final lodgingWasSelected = _selectedLodgingIndex != null;
    setState(() {
      _selectedStageIndex = stageIndex;
      _stageSheetGeneration++;
      _selectedLodgingIndex = null;
      _selectedExcursionIndex = null;
      _selectedDetourIndex = null;
    });
    await _drawStages(map);
    if (lodgingWasSelected && _lodgingsVisible) {
      await _drawLodgings(map);
    }
    if (!mounted ||
        _selectedStageIndex != stageIndex ||
        !centerOnSelection ||
        !_cameraIntent.isCurrent(cameraRequest)) {
      return;
    }
    final camera = await map.getCameraState();
    if (!mounted ||
        _selectedStageIndex != stageIndex ||
        !_cameraIntent.isCurrent(cameraRequest)) {
      return;
    }
    await map.easeTo(
      CameraOptions(
        center: Point(
          coordinates: Position(selected.point.lng, selected.point.lat),
        ),
        zoom: mapLodgingSelectionZoom(camera.zoom),
        bearing: camera.bearing,
      ),
      MapAnimationOptions(duration: 520, startDelay: 0),
    );
  }

  Future<void> _clearSelectedStage() async {
    _directions.clear();
    setState(() => _selectedStageIndex = null);
    final map = _map;
    if (map != null) await _drawStages(map);
  }

  bool _isEndpointStageIndex(int? stageIndex) {
    if (stageIndex == null || widget.stages.isEmpty) return false;
    final endpointIndexes = mapStageEndpointIndexes(
      widget.stages,
      widget.direction,
    );
    return stageIndex == endpointIndexes.startIndex ||
        stageIndex == endpointIndexes.finishIndex;
  }

  Future<void> _selectLodging(int lodgingIndex) async {
    _directions.clear();
    final map = _map;
    if (map == null ||
        lodgingIndex < 0 ||
        lodgingIndex >= _mappedLodgings.length) {
      return;
    }
    final location = _mappedLodgings[lodgingIndex].location;
    if (location == null) return;
    final stageWasSelected = _selectedStageIndex != null;
    setState(() {
      _selectedLodgingIndex = lodgingIndex;
      _selectedStageIndex = null;
      _selectedExcursionIndex = null;
      _selectedDetourIndex = null;
    });
    if (stageWasSelected) {
      await _drawStages(map);
    }
    await _drawLodgings(map);
    if (!mounted || _selectedLodgingIndex != lodgingIndex) return;
    final camera = await map.getCameraState();
    if (!mounted || _selectedLodgingIndex != lodgingIndex) return;
    await map.easeTo(
      CameraOptions(
        center: Point(
          coordinates: Position(location.longitude, location.latitude),
        ),
        zoom: mapLodgingSelectionZoom(camera.zoom),
        bearing: camera.bearing,
      ),
      MapAnimationOptions(duration: 520, startDelay: 0),
    );
  }

  Future<void> _clearSelectedLodging() async {
    _directions.clear();
    setState(() {
      _selectedLodgingIndex = null;
    });
    final map = _map;
    if (map != null && _lodgingsVisible) {
      await _drawLodgings(map);
    }
  }

  Future<void> _selectExcursion(int routeIndex) async {
    _directions.clear();
    if (routeIndex < 0 || routeIndex >= _mappedExcursions.length) return;
    final map = _map;
    final stageWasSelected = _selectedStageIndex != null;
    final lodgingWasSelected = _selectedLodgingIndex != null;
    setState(() {
      _selectedExcursionIndex = routeIndex;
      _selectedDetourIndex = null;
      _selectedStageIndex = null;
      _selectedLodgingIndex = null;
    });
    if (map != null) {
      if (stageWasSelected) await _drawStages(map);
      if (lodgingWasSelected && _lodgingsVisible) await _drawLodgings(map);
    }
  }

  void _clearSelectedExcursion() {
    if (!mounted) return;
    setState(() => _selectedExcursionIndex = null);
  }

  Future<void> _selectDetour(int routeIndex) async {
    _directions.clear();
    if (routeIndex < 0 || routeIndex >= _mappedDetours.length) return;
    final map = _map;
    final stageWasSelected = _selectedStageIndex != null;
    final lodgingWasSelected = _selectedLodgingIndex != null;
    setState(() {
      _selectedDetourIndex = routeIndex;
      _selectedExcursionIndex = null;
      _selectedStageIndex = null;
      _selectedLodgingIndex = null;
    });
    if (map != null) {
      if (stageWasSelected) await _drawStages(map);
      if (lodgingWasSelected && _lodgingsVisible) await _drawLodgings(map);
    }
  }

  void _clearSelectedDetour() {
    if (!mounted) return;
    setState(() => _selectedDetourIndex = null);
  }

  void _directionsChanged() {
    if (!mounted) return;
    setState(() {});
    // Serialize native annotation mutations so an older request cannot leave
    // its line behind after a newer request or a clear action.
    _directionsRender = _directionsRender
        .then((_) async {
          final manager = _directionsManager;
          if (!mounted || manager == null) return;
          await manager.deleteAll();
          if (!mounted) return;
          final route = _directions.route;
          if (route == null) return;
          await manager.create(
            PolylineAnnotationOptions(
              geometry: LineString(
                coordinates: [
                  for (final point in route.coordinates)
                    Position(point.longitude, point.latitude),
                ],
              ),
              lineColor: mapPoiDirectionsRouteColor.toARGB32(),
              lineWidth: 6,
              lineBorderColor: Colors.white.toARGB32(),
              lineBorderWidth: 2,
            ),
          );
        })
        .catchError((Object _) {
          if (mounted && _directions.route != null) {
            _directions.mapUnavailable();
          }
        });
  }

  Future<void> _getPoiDirections(DirectionsMode mode) async {
    DirectionsCoordinate? destination;
    if (_selectedLodgingIndex case final index?) {
      final location = _mappedLodgings[index].location;
      if (location != null) {
        destination = (
          latitude: location.latitude,
          longitude: location.longitude,
        );
      }
    } else if (_selectedStageIndex case final index?) {
      destination = mapStageDirectionsDestination(
        widget.stages[index],
        widget.points,
      );
    }
    if (destination == null) return;
    _cameraIntent.onGesture();
    final cameraRequest = _cameraIntent.revision;
    await _directions.load(
      destination: destination,
      mode: mode,
      language: context.l10n.locale.languageCode,
    );
    await _directionsRender;
    if (!mounted) return;
    if (_directions.route != null) {
      try {
        await _enableLocationPuck();
      } catch (_) {
        // Routing remains available if the native location marker cannot render.
      }
    }
    final route = _directions.route;
    final map = _map;
    if (!mounted ||
        map == null ||
        route == null ||
        !_cameraIntent.isCurrent(cameraRequest)) {
      return;
    }
    try {
      final coordinates = route.coordinates;
      final size = _lastMapSize ?? MediaQuery.sizeOf(context);
      final camera = await map.cameraForCoordinateBounds(
        CoordinateBounds(
          southwest: Point(
            coordinates: Position(
              coordinates.map((p) => p.longitude).reduce(math.min),
              coordinates.map((p) => p.latitude).reduce(math.min),
            ),
          ),
          northeast: Point(
            coordinates: Position(
              coordinates.map((p) => p.longitude).reduce(math.max),
              coordinates.map((p) => p.latitude).reduce(math.max),
            ),
          ),
          infiniteBounds: false,
        ),
        MbxEdgeInsets(
          top: 70,
          left: 36,
          bottom: size.height * 0.3 + 20,
          right: 60,
        ),
        0,
        _threeD ? 55 : 0,
        16,
        null,
      );
      if (!mounted ||
          !_cameraIntent.isCurrent(cameraRequest) ||
          _directions.route != route) {
        return;
      }
      await map.flyTo(camera, MapAnimationOptions(duration: 700));
    } catch (_) {
      // The calculated route remains usable even if camera fitting fails.
    }
  }

  Future<void> _openSelectedLodgingBooking() async {
    final lodgingIndex = _selectedLodgingIndex;
    if (lodgingIndex == null ||
        lodgingIndex < 0 ||
        lodgingIndex >= _mappedLodgings.length ||
        _openingLodgingBooking) {
      return;
    }
    final bookingUri = _mappedLodgings[lodgingIndex].bookingUri;
    if (bookingUri == null) {
      _showMessage('Booking link unavailable');
      return;
    }

    setState(() => _openingLodgingBooking = true);
    var launched = false;
    try {
      launched = await ref.read(externalUrlLauncherProvider)(bookingUri);
    } catch (_) {
      launched = false;
    } finally {
      if (mounted) setState(() => _openingLodgingBooking = false);
    }
    if (!launched) {
      _showMessage('Could not open this link.');
    }
  }

  Future<void> _openLodgingExternal(Uri uri) async {
    var launched = false;
    try {
      launched = await ref.read(externalUrlLauncherProvider)(uri);
    } catch (_) {
      launched = false;
    }
    if (!launched) _showMessage('Could not open this link.');
  }

  void _openSelectedStage() {
    final stageIndex = _selectedStageIndex;
    if (stageIndex == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StageDetailScreen(
          stages: widget.stages,
          initialIndex: stageIndex,
          direction: widget.direction,
          locationStageId:
              widget.stages[stageIndex].id == widget.locationStageId
              ? widget.locationStageId
              : null,
        ),
      ),
    );
  }

  Future<void> _handleMapTap(MapContentGestureContext gesture) async {
    final generation = ++_mapTapGeneration;
    // Native annotation callbacks can arrive after the generic map tap.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (!mounted || generation != _mapTapGeneration) return;
    final lastAnnotationTapAt = _lastAnnotationTapAt;
    if (lastAnnotationTapAt != null &&
        DateTime.now().difference(lastAnnotationTapAt) <
            const Duration(milliseconds: 250)) {
      return;
    }
    final coordinates = gesture.point.coordinates;
    final match = findNearbyTrailStage(
      latitude: coordinates.lat.toDouble(),
      longitude: coordinates.lng.toDouble(),
      locationAccuracyM: 0,
      routePoints: widget.points,
      stages: widget.direction.isReversed
          ? widget.stages.reversed.toList(growable: false)
          : widget.stages,
      direction: widget.direction,
      proximityThresholdM: mapTrailTapToleranceM(_currentZoom),
    );
    if (match == null || !mounted) return;
    final stageIndex = widget.stages.indexWhere(
      (stage) => stage.id == match.stageId,
    );
    if (stageIndex >= 0) {
      await _selectStage(stageIndex, centerOnSelection: false);
    }
  }

  void _recordAnnotationTap() {
    _mapTapGeneration++;
    _lastAnnotationTapAt = DateTime.now();
  }

  void _handleCameraGesture(MapContentGestureContext gesture) {
    _cameraIntent.onGesture();
    if (gesture.gestureState == GestureState.started) {
      unawaited(_map?.cancelCameraAnimation().catchError((_) {}));
    }
  }

  Future<void> _handleMapIdle() async {
    if (_updatingZoomLayers || _changingBackground) return;
    final map = _map;
    if (map == null) return;
    _updatingZoomLayers = true;
    try {
      final camera = await map.getCameraState();
      if (!mounted) return;
      final previousZoom = _currentZoom;
      final nextZoom = camera.zoom;
      final nextStride = mapStageVisibilityStride(nextZoom);
      _currentZoom = nextZoom;
      if (_stagesVisible && nextStride != _currentStageVisibilityStride) {
        _currentStageVisibilityStride = nextStride;
        await _drawStages(map);
      } else {
        _currentStageVisibilityStride = nextStride;
      }
      final crossedDirectionThreshold =
          (previousZoom < _directionMarkerMinimumZoom) !=
          (nextZoom < _directionMarkerMinimumZoom);
      if (crossedDirectionThreshold) await _drawDirectionMarkers(map);
    } catch (_) {
      // Camera-dependent decoration should never interrupt map interaction.
    } finally {
      _updatingZoomLayers = false;
    }
  }

  Future<void> _applyTerrain(MapboxMap map, bool threeD) async {
    const sourceId = 'trail-map-dem';
    final hasSource = await map.style.styleSourceExists(sourceId);
    if (!threeD && !hasSource) return;
    if (!hasSource) {
      await map.style.addSource(
        RasterDemSource(
          id: sourceId,
          url: 'mapbox://mapbox.mapbox-terrain-dem-v1',
          tileSize: 512,
          maxzoom: 14,
        ),
      );
    }
    await map.style.setStyleTerrain(
      jsonEncode({'source': sourceId, 'exaggeration': threeD ? 1.0 : 0.0}),
    );
  }

  Future<void> _toggleViewMode() async {
    final map = _map;
    if (map == null ||
        !_initialCameraApplied ||
        _changingView ||
        _changingBackground) {
      return;
    }
    final next = !_threeD;
    setState(() => _changingView = true);
    try {
      _cameraIntent.requestFocus();
      await map.cancelCameraAnimation();
      await _applyTerrain(map, next);
      if (!mounted) return;
      await map.easeTo(
        CameraOptions(pitch: next ? 55 : 0),
        MapAnimationOptions(duration: 650),
      );
      if (mounted) setState(() => _threeD = next);
    } catch (_) {
      // Leave the current mode usable if terrain or the native camera fails.
      try {
        await _applyTerrain(map, _threeD);
      } catch (_) {}
      if (mounted) {
        _showMessage(
          'Could not load this map layer. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _changingView = false);
    }
  }

  Future<void> _openBackgroundSheet() async {
    if (!mounted ||
        _map == null ||
        !_initialCameraApplied ||
        _changingBackground ||
        _changingView ||
        _updatingZoomLayers ||
        _changingStageVisibility ||
        _changingLodgingVisibility) {
      return;
    }
    final next = await showModalBottomSheet<MapBackground>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      backgroundColor: Colors.transparent,
      builder: (context) => MapBackgroundSheet(
        selected: _background,
        onSelect: (background) => Navigator.pop(context, background),
      ),
    );
    if (next == null || next == _background || !mounted) return;
    final map = _map;
    if (map == null) return;
    final previous = _background;
    setState(() => _changingBackground = true);
    try {
      // Keep the existing native map, camera, GPS and annotation managers.
      // Mapbox retains annotations across styles; sprite names need resolving again.
      await map
          .loadStyleURI(next.styleUri)
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      setState(() => _background = next);
      _session.background = next;
      await _refreshStyleMarkers(map);
    } catch (_) {
      if (!mounted) return;
      try {
        await map
            .loadStyleURI(previous.styleUri)
            .timeout(const Duration(seconds: 20));
        if (!mounted) return;
        setState(() => _background = previous);
        _session.background = previous;
        await _refreshStyleMarkers(map);
      } catch (_) {
        // Keep the picker available so the user can return to downloaded Terrain.
      }
      _showMessage(
        'Could not load this map layer. Check your connection and try again.',
      );
    } finally {
      if (mounted) setState(() => _changingBackground = false);
    }
  }

  Future<void> _refreshStyleMarkers(MapboxMap map) async {
    await _applyTerrain(map, _threeD);
    await _issueLayer?.update(
      ref.read(trailIssuesProvider(ref.read(selectedTrailIdProvider))).value ??
          const [],
    );
    await _drawStages(map, reset: true);
    if (!mounted) return;
    await _drawLodgings(map, reset: true);
  }

  Future<void> _openPoiSheet() async {
    if (!mounted || _changingBackground) return;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            Future<void> toggle(Future<void> Function() action) async {
              await action();
              if (sheetContext.mounted) setSheetState(() {});
            }

            return _MapPoiSheet(
              stagesVisible: _stagesVisible,
              lodgingsVisible: _lodgingsVisible,
              excursionsVisible: _excursionsVisible,
              detoursVisible: _detoursVisible,
              stagesBusy: _changingStageVisibility,
              lodgingsBusy: _changingLodgingVisibility,
              excursionsBusy: _changingExcursionVisibility,
              detoursBusy: _changingDetourVisibility,
              onToggleStages: () => toggle(_toggleStages),
              onToggleLodgings: () => toggle(_toggleLodgings),
              onToggleExcursions: () => toggle(_toggleExcursions),
              onToggleDetours: () => toggle(_toggleDetours),
            );
          },
        );
      },
    );
  }

  PoiDirectionsCard? _selectedDirectionsCard() {
    final stageIndex = _selectedStageIndex;
    if (_selectedLodgingIndex == null &&
        (stageIndex == null ||
            mapStageDirectionsDestination(
                  widget.stages[stageIndex],
                  widget.points,
                ) ==
                null)) {
      return null;
    }
    return PoiDirectionsCard(
      controller: _directions,
      formatter: widget.formatter,
      onDirections: _getPoiDirections,
      onClear: _directions.clear,
    );
  }

  Future<void> _fitRoute({bool userInitiated = false}) async {
    final map = _map;
    final request = userInitiated
        ? _cameraIntent.requestFocus()
        : _cameraIntent.initialRequest;
    if (map == null || widget.points.isEmpty || request == null) return;

    var minLat = widget.points.first.lat;
    var maxLat = minLat;
    var minLng = widget.points.first.lng;
    var maxLng = minLng;
    for (final point in widget.points.skip(1)) {
      if (point.lat < minLat) minLat = point.lat;
      if (point.lat > maxLat) maxLat = point.lat;
      if (point.lng < minLng) minLng = point.lng;
      if (point.lng > maxLng) maxLng = point.lng;
    }

    final mapSize = _lastMapSize ?? MediaQuery.sizeOf(context);
    final portrait = mapSize.height > mapSize.width;
    final bearing = routeFitBearing(widget.points, mapSize);
    final directions = _selectedDirectionsCard();
    final bottomPadding = directions == null
        ? (portrait ? 78.0 : 60.0)
        : _directionsSheetCompactSize(
                    context,
                    BoxConstraints.tight(mapSize),
                    directions,
                  ) *
                  mapSize.height +
              24;
    final camera = await map.cameraForCoordinateBounds(
      CoordinateBounds(
        southwest: Point(coordinates: Position(minLng, minLat)),
        northeast: Point(coordinates: Position(maxLng, maxLat)),
        infiniteBounds: false,
      ),
      portrait
          ? MbxEdgeInsets(top: 56, left: 24, bottom: bottomPadding, right: 48)
          : MbxEdgeInsets(top: 38, left: 30, bottom: bottomPadding, right: 48),
      bearing,
      _threeD ? 55 : 0,
      null,
      null,
    );
    if (!mounted || !_cameraIntent.isCurrent(request)) return;
    await map.flyTo(camera, MapAnimationOptions(duration: 700, startDelay: 0));
  }

  Future<void> _focusStage(int stageIndex) async {
    final map = _map;
    final distance = widget.stages[stageIndex].accumulatedDistanceKm;
    if (map == null ||
        distance == null ||
        _cameraIntent.initialRequest == null) {
      return;
    }
    final point = routePointNearestDistance(widget.points, distance);
    await map.flyTo(
      CameraOptions(
        center: Point(coordinates: Position(point.lng, point.lat)),
        zoom: 13,
        bearing: 0,
      ),
      MapAnimationOptions(duration: 700, startDelay: 0),
    );
  }

  Future<void> _focusStageWithNearbyContent(
    int stageIndex, {
    required List<Lodging> lodgings,
    required List<TrailExcursionRoute> excursions,
    required List<TrailDetourRoute> detours,
  }) async {
    final map = _map;
    final distance = widget.stages[stageIndex].accumulatedDistanceKm;
    final request = _cameraIntent.initialRequest;
    if (map == null || distance == null || request == null) return;
    final stagePoint = routePointNearestDistance(widget.points, distance);
    final coordinates = <Position>[
      Position(stagePoint.lng, stagePoint.lat),
      for (final lodging in lodgings)
        if (lodging.location case final location?)
          Position(location.longitude, location.latitude),
      for (final route in excursions)
        for (final point in route.points) Position(point.lng, point.lat),
      for (final route in detours)
        for (final point in route.points) Position(point.lng, point.lat),
    ];
    var minLng = coordinates.first.lng.toDouble();
    var maxLng = minLng;
    var minLat = coordinates.first.lat.toDouble();
    var maxLat = minLat;
    for (final coordinate in coordinates.skip(1)) {
      final lng = coordinate.lng.toDouble();
      final lat = coordinate.lat.toDouble();
      if (lng < minLng) minLng = lng;
      if (lng > maxLng) maxLng = lng;
      if (lat < minLat) minLat = lat;
      if (lat > maxLat) maxLat = lat;
    }
    if ((maxLng - minLng).abs() < 0.00001 &&
        (maxLat - minLat).abs() < 0.00001) {
      await _focusStage(stageIndex);
      return;
    }
    final camera = await map.cameraForCoordinateBounds(
      CoordinateBounds(
        southwest: Point(coordinates: Position(minLng, minLat)),
        northeast: Point(coordinates: Position(maxLng, maxLat)),
        infiniteBounds: false,
      ),
      MbxEdgeInsets(top: 96, left: 64, bottom: 130, right: 80),
      0,
      _threeD ? 55 : 0,
      14,
      null,
    );
    if (!mounted || !_cameraIntent.isCurrent(request)) return;
    await map.flyTo(camera, MapAnimationOptions(duration: 700, startDelay: 0));
  }

  Future<void> _findCurrentLocation() async {
    if (_locating) return;
    await _startLocationTracking();
  }

  Future<void> _startLocationTracking({
    bool focus = true,
    bool requestPermission = true,
    double? initialZoom,
    bool silent = false,
  }) async {
    if (_locating) return;
    _cameraIntent.startLocation(focus: focus);
    final cameraRequest = _cameraIntent.revision;
    setState(() => _locating = true);
    try {
      if (!await geo.Geolocator.isLocationServiceEnabled()) {
        if (!silent) {
          _showMessage('Turn on Location Services to show your position.');
        }
        return;
      }

      var permission = await geo.Geolocator.checkPermission();
      if (permission == geo.LocationPermission.denied && requestPermission) {
        permission = await geo.Geolocator.requestPermission();
      }
      if (permission == geo.LocationPermission.denied ||
          permission == geo.LocationPermission.deniedForever) {
        if (!silent) {
          _showMessage('Location permission is needed to show your position.');
        }
        return;
      }

      // A previous stream fix must not supersede this explicit recenter while
      // the nearest-stage calculation is running.
      await _positionSubscription?.cancel();
      _positionSubscription = null;
      _gpsRequestGeneration++;
      final position = await geo.Geolocator.getCurrentPosition(
        locationSettings: const geo.LocationSettings(
          accuracy: geo.LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      final map = _map;
      if (map == null || !mounted) return;
      await _enableLocationPuck();
      if (!mounted) return;
      setState(() => _locationTrackingActive = true);
      _session.gpsEnabled = true;
      await _handleGpsPosition(
        position,
        focus: focus,
        cameraRequest: cameraRequest,
        initialZoom: initialZoom,
      );
      if (!mounted) return;
      await _positionSubscription?.cancel();
      if (!mounted) return;
      _positionSubscription =
          geo.Geolocator.getPositionStream(
            locationSettings: const geo.LocationSettings(
              accuracy: geo.LocationAccuracy.high,
              distanceFilter: 10,
            ),
          ).listen(
            (nextPosition) => _handleGpsPosition(nextPosition),
            onError: (_) {
              if (mounted) {
                _showMessage('Your location could not be read right now.');
              }
            },
          );
    } catch (_) {
      _cameraIntent.stopLocation();
      if (!silent) _showMessage('Your location could not be read right now.');
      if (mounted) setState(() => _locationTrackingActive = false);
    } finally {
      if (!_locationTrackingActive) _cameraIntent.stopLocation();
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _handleGpsPosition(
    geo.Position position, {
    bool focus = false,
    int? cameraRequest,
    double? initialZoom,
  }) async {
    if (!mounted || !_locationTrackingActive) return;
    final generation = ++_gpsRequestGeneration;
    final request = cameraRequest ?? _cameraIntent.revision;
    final points = widget.points;
    final stages = widget.stages;
    final direction = widget.direction;
    if (_locationWorker?.matches(points, stages, direction) != true) {
      _locationWorker?.dispose();
      _locationWorker = MapLocationWorker(
        points: points,
        stages: stages,
        direction: direction,
      );
    }
    final MapLocationContext location;
    try {
      location = await _locationWorker!.calculate(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracyM: position.accuracy,
      );
    } catch (_) {
      // Navigation/disposal may close the worker while a fix is in flight.
      return;
    }
    if (!mounted ||
        !_locationTrackingActive ||
        generation != _gpsRequestGeneration ||
        !identical(points, widget.points) ||
        !listEquals(stages, widget.stages) ||
        direction != widget.direction) {
      return;
    }
    if (_gpsNearestStageIndex != location.stageIndex ||
        _gpsDistanceFromTrailM != location.distanceM) {
      setState(() {
        _gpsNearestStageIndex = location.stageIndex;
        _gpsDistanceFromTrailM = location.distanceM;
      });
    }
    final map = _map;
    if (map == null || !_cameraIntent.shouldFollowLocation(request)) return;
    final camera = mapGpsCameraUpdate(
      explicitFocus: focus,
      latitude: position.latitude,
      longitude: position.longitude,
    );
    if (camera == null) return;
    if (initialZoom != null) camera.zoom = initialZoom;
    await map.easeTo(camera, MapAnimationOptions(duration: 650, startDelay: 0));
  }

  Future<void> _enableLocationPuck() async {
    final map = _map;
    if (map == null) return;
    await map.location.updateSettings(
      LocationComponentSettings(
        enabled: true,
        puckBearingEnabled: true,
        pulsingEnabled: true,
        showAccuracyRing: true,
      ),
    );
  }

  List<Lodging> _scopedLodgings(List<Lodging> source) {
    final preferences = ref
        .read(lodgingPreferencesProvider)
        .forTrail(ref.read(selectedTrailIdProvider));
    final candidates = widget.lodgingFilterStageId == null
        ? source
        : preferences.matching(source);
    return candidates
        .where((item) => item.location != null)
        .toList(growable: false);
  }

  Future<void> _refreshFilteredLodgings() async {
    final map = _map;
    if (!mounted || map == null || widget.lodgingFilterStageId == null) return;
    // Initial loading reads the latest preferences when the style is ready.
    if (!await map.style.isStyleLoaded() || !mounted) return;
    final selected = _selectedLodgingIndex == null
        ? null
        : _mappedLodgings[_selectedLodgingIndex!].id;
    final next = _scopedLodgings(widget.initialLodgings);
    final index = selected == null
        ? -1
        : next.indexWhere((item) => item.id == selected);
    setState(() {
      _mappedLodgings = next;
      _selectedLodgingIndex = index < 0 ? null : index;
      _lodgingsLoaded = true;
    });
    if (selected != null && index < 0) _directions.clear();
    await _drawLodgings(map);
  }

  String _gpsStatusText(BuildContext context) {
    final distanceM = _gpsDistanceFromTrailM;
    final stageIndex = _gpsNearestStageIndex;
    if (stageIndex != null &&
        stageIndex >= 0 &&
        stageIndex < widget.stages.length) {
      final distance = distanceM == null
          ? null
          : widget.formatter.proximityDistance(distanceM);
      if (distance != null) {
        return context.l10n.nearStageDistance(
          widget.stages[stageIndex].name,
          distance,
        );
      }
      return widget.stages[stageIndex].name;
    }
    if (distanceM != null) {
      return context.l10n.offTrailDistance(
        widget.formatter.proximityDistance(distanceM),
      );
    }
    return context.l10n.t('My location');
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.l10n.t(message))));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(lodgingPreferencesProvider, (previous, next) {
      if (widget.lodgingFilterStageId == null) return;
      final trail = ref.read(selectedTrailIdProvider);
      final before = previous?.forTrail(trail);
      final after = next.forTrail(trail);
      if (before?.filters != after.filters ||
          before?.savedIds != after.savedIds) {
        unawaited(
          _refreshFilteredLodgings().catchError((Object _) {
            if (mounted) {
              _showMessage(
                'Accommodation locations are currently unavailable.',
              );
            }
          }),
        );
      }
    });

    ref.listen(trailIssuesProvider(ref.read(selectedTrailIdProvider)), (
      _,
      next,
    ) {
      if (next.hasValue) unawaited(_issueLayer?.update(next.requireValue));
    });
    ref.watch(trailIssuesProvider(ref.read(selectedTrailIdProvider)));

    return LayoutBuilder(
      builder: (context, constraints) {
        final hasSelection =
            _selectedStageIndex != null ||
            _selectedLodgingIndex != null ||
            _selectedExcursionIndex != null ||
            _selectedDetourIndex != null;
        final hasActiveLayers =
            _stagesVisible ||
            _lodgingsVisible ||
            _excursionsVisible ||
            _detoursVisible;
        final directions = _selectedDirectionsCard();
        final controlsBottom = !hasSelection
            ? 90.0
            : directions == null
            ? 116.0
            : math.max(
                116.0,
                _directionsSheetCompactSize(context, constraints, directions) *
                        constraints.maxHeight +
                    12,
              );
        _lastMapSize = constraints.biggest;
        return Stack(
          children: [
            MapWidget(
              key: const ValueKey('cyprus-e4-map'),
              styleUri: _background.styleUri,
              // All camera moves are explicit native commands. An idle viewport
              // cannot reapply the startup camera when GPS rebuilds the UI.
              viewport: const IdleViewportState(),
              onCameraChangeListener: (event) {
                if (mounted) {
                  _session.camera = event.cameraState;
                }
              },
              onMapCreated: _onMapCreated,
              onMapLoadedListener: _onMapLoaded,
              onMapIdleListener: (_) => _handleMapIdle(),
              onScrollListener: _handleCameraGesture,
              onZoomListener: _handleCameraGesture,
            ),
            if (widget.lodgingFilterStageId != null && _lodgingsVisible)
              Positioned(
                left: 12,
                right: 64,
                top: 8,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: LodgingMapFilterChip(lodgings: widget.initialLodgings),
                ),
              ),
            if (!hasSelection)
              Positioned(
                left: 20,
                right: 20,
                bottom: 18,
                child: Center(
                  child: Container(
                    key: const ValueKey('map-trail-summary'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: _ink.withValues(alpha: 0.88),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _locationTrackingActive
                              ? Icons.my_location_rounded
                              : Icons.hiking_rounded,
                          size: 15,
                          color: _locationTrackingActive
                              ? Colors.lightBlueAccent
                              : _routeBlue,
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            _locationTrackingActive
                                ? _gpsStatusText(context)
                                : '${context.l10n.t('Cyprus-E4')} · ${widget.formatter.distance(widget.points.last.distanceKm, decimals: 0)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Positioned(
              right: 12,
              bottom: controlsBottom,
              child: Column(
                children: [
                  _MapControl(
                    key: const ValueKey('map-location-control'),
                    tooltip: context.l10n.t('My location'),
                    icon: _locating ? null : Icons.my_location_rounded,
                    onPressed: _findCurrentLocation,
                  ),
                  const SizedBox(height: 10),
                  _MapControl(
                    key: const ValueKey('map-poi-control'),
                    tooltip: context.l10n.t('Points of Interest'),
                    icon: Icons.pin_drop_outlined,
                    isSelected: hasActiveLayers,
                    selectedColor: EurotrexPalette.navy,
                    onPressed: _openPoiSheet,
                  ),
                  const SizedBox(height: 10),
                  _MapControl(
                    key: const ValueKey('map-layers-control'),
                    tooltip: context.l10n.t('Map layers'),
                    icon: _changingBackground ? null : Icons.layers_outlined,
                    isSelected: _background != MapBackground.terrain,
                    selectedColor: EurotrexPalette.navy,
                    onPressed: _openBackgroundSheet,
                  ),
                  const SizedBox(height: 10),
                  _MapControl(
                    key: const ValueKey('map-view-mode-control'),
                    tooltip: _threeD ? '2D' : '3D',
                    icon: null,
                    label: _changingView ? null : (_threeD ? '2D' : '3D'),
                    isSelected: _threeD,
                    selectedColor: EurotrexPalette.navy,
                    onPressed: _toggleViewMode,
                  ),
                ],
              ),
            ),
            if (_selectedStageIndex case final stageIndex?)
              MapStageInfoSheet(
                key: ValueKey(
                  'map-stage-info-sheet-${widget.stages[stageIndex].id}-'
                  '$_stageSheetGeneration',
                ),
                stage: widget.stages[stageIndex],
                stageIndex: stageIndex,
                stages: widget.stages,
                direction: widget.direction,
                formatter: widget.formatter,
                excursions: [
                  for (final route in _mappedExcursions)
                    if (route.excursion.anchorStageId ==
                        widget.stages[stageIndex].id)
                      route.excursion,
                ],
                detours: [
                  for (final route in _mappedDetours)
                    if (route.detour.affectedStageIds.contains(
                      widget.stages[stageIndex].id,
                    ))
                      route.detour,
                ],
                directions: directions,
                route: _directions.route,
                onOpenDetails: _openSelectedStage,
                onClose: _clearSelectedStage,
              ),
            if (_selectedLodgingIndex case final lodgingIndex?)
              MapLodgingInfoSheet(
                lodging: _mappedLodgings[lodgingIndex],
                formatter: widget.formatter,
                directions: directions,
                route: _directions.route,
                onBook: _openSelectedLodgingBooking,
                onOpenExternal: _openLodgingExternal,
                onClose: _clearSelectedLodging,
              ),
            if (_selectedExcursionIndex case final excursionIndex?)
              MapAlternativeRouteInfoSheet.excursion(
                route: _mappedExcursions[excursionIndex],
                formatter: widget.formatter,
                onClose: _clearSelectedExcursion,
              ),
            if (_selectedDetourIndex case final detourIndex?)
              MapAlternativeRouteInfoSheet.detour(
                route: _mappedDetours[detourIndex],
                formatter: widget.formatter,
                onClose: _clearSelectedDetour,
              ),
          ],
        );
      },
    );
  }
}

class _MapPoiSheet extends StatelessWidget {
  const _MapPoiSheet({
    required this.stagesVisible,
    required this.lodgingsVisible,
    required this.excursionsVisible,
    required this.detoursVisible,
    required this.stagesBusy,
    required this.lodgingsBusy,
    required this.excursionsBusy,
    required this.detoursBusy,
    required this.onToggleStages,
    required this.onToggleLodgings,
    required this.onToggleExcursions,
    required this.onToggleDetours,
  });

  final bool stagesVisible;
  final bool lodgingsVisible;
  final bool excursionsVisible;
  final bool detoursVisible;
  final bool stagesBusy;
  final bool lodgingsBusy;
  final bool excursionsBusy;
  final bool detoursBusy;
  final VoidCallback onToggleStages;
  final VoidCallback onToggleLodgings;
  final VoidCallback onToggleExcursions;
  final VoidCallback onToggleDetours;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Material(
      key: const ValueKey('map-poi-sheet'),
      color: _sand,
      elevation: 14,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          12 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(
                  Icons.pin_drop_outlined,
                  color: EurotrexPalette.navy,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.t('Points of Interest'),
                    style: const TextStyle(
                      color: EurotrexPalette.navy,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.t('Close'),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 4),
            _MapLayerRow(
              key: const ValueKey('map-layer-stages'),
              label: l10n.t('Stages'),
              icon: Icons.location_on_outlined,
              color: _green,
              selected: stagesVisible,
              busy: stagesBusy,
              onTap: onToggleStages,
            ),
            _MapLayerRow(
              key: const ValueKey('map-layer-accommodation'),
              label: l10n.t('Lodgings'),
              icon: Icons.hotel_outlined,
              color: _accommodationBlue,
              selected: lodgingsVisible,
              busy: lodgingsBusy,
              onTap: onToggleLodgings,
            ),
            _MapLayerRow(
              key: const ValueKey('map-layer-excursions'),
              label: l10n.t('Excursions'),
              icon: Icons.alt_route_rounded,
              color: _excursionBlueTeal,
              selected: excursionsVisible,
              busy: excursionsBusy,
              onTap: onToggleExcursions,
            ),
            _MapLayerRow(
              key: const ValueKey('map-layer-detours'),
              label: l10n.t('Detours'),
              icon: Icons.fork_right_rounded,
              color: _detourPurple,
              selected: detoursVisible,
              busy: detoursBusy,
              onTap: onToggleDetours,
            ),
          ],
        ),
      ),
    );
  }
}

class _MapLayerRow extends StatelessWidget {
  const _MapLayerRow({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.selected,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: busy ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 7, 8, 7),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: selected ? 0.18 : 0.09),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: color, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: _ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (busy)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else
                  EurotrexSwitch(
                    value: selected,
                    activeColor: color,
                    onChanged: (_) => onTap(),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class MapLodgingInfoSheet extends StatelessWidget {
  const MapLodgingInfoSheet({
    required this.lodging,
    required this.formatter,
    required this.onBook,
    this.onOpenExternal,
    this.directions,
    this.route,
    required this.onClose,
    super.key,
  });

  final Widget? directions;
  final PoiDirections? route;
  final Lodging lodging;
  final MeasurementFormatter formatter;
  final VoidCallback onBook;
  final ValueChanged<Uri>? onOpenExternal;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final name = lodging.name?.trim();
    final type = lodging.type?.trim();
    final village = lodging.village?.trim();
    final address = lodging.address?.trim();
    final phoneUri = lodging.phoneUri;
    final emailUri = lodging.emailUri;
    final phone = lodging.dialingPhoneNumber;
    final email = lodging.email?.trim();
    final details = [
      if (type != null && type.isNotEmpty) l10n.t(type),
      if (village != null && village.isNotEmpty) l10n.t(village),
      if (lodging.distanceFromTrailKm case final distance?)
        '${formatter.distance(distance)} ${l10n.t('from trail')}',
    ];
    final facts = <_MapLodgingFactData>[
      if (_formatMapLodgingPrice(lodging, l10n) case final price?)
        _MapLodgingFactData(
          icon: Icons.euro_rounded,
          label: l10n.t('Price'),
          value: price,
        ),
      if (_mapNonEmpty(lodging.monthsOpen) case final season?)
        _MapLodgingFactData(
          icon: Icons.calendar_month_rounded,
          label: l10n.t('Season'),
          value: l10n.t(season),
        ),
      if (_mapLodgingOpeningHours(lodging) case final hours?)
        _MapLodgingFactData(
          icon: Icons.schedule_rounded,
          label: l10n.t('Opening hours'),
          value: hours,
        ),
      if (lodging.capacityPeople case final capacity?)
        _MapLodgingFactData(
          icon: Icons.groups_rounded,
          label: l10n.t('Capacity'),
          value: '$capacity ${l10n.t(capacity == 1 ? 'person' : 'people')}',
        ),
      if (_mapMeaningfulTime(lodging.checkInTime) case final checkIn?)
        _MapLodgingFactData(
          icon: Icons.login_rounded,
          label: l10n.t('Check-in'),
          value: checkIn,
        ),
      if (_mapMeaningfulTime(lodging.checkOutTime) case final checkOut?)
        _MapLodgingFactData(
          icon: Icons.logout_rounded,
          label: l10n.t('Check-out'),
          value: checkOut,
        ),
    ];
    return _MapSelectionSheet(
      key: ValueKey('map-lodging-info-sheet-${lodging.id}'),
      title: name == null || name.isEmpty
          ? l10n.t('Accommodation')
          : l10n.t(name),
      headerAction: LodgingBookmarkButton(
        lodgingId: lodging.id,
        color: Colors.white,
      ),
      subtitle: details.join(' · '),
      icon: Icons.hotel_rounded,
      accentColor: _accommodationBlue,
      leading: LodgingTypeIcon(
        type: lodging.type,
        color: lodgingMakiMarkerColor(lodging.type),
        size: 24,
      ),
      onClose: onClose,
      headerFooter: directions,
      minimalCompact: directions != null,
      children: [
        Row(
          key: ValueKey('map-lodging-contact-actions-${lodging.id}'),
          children: [
            _MapContactActionButton(
              key: ValueKey('map-call-lodging-${lodging.id}'),
              tooltip: phoneUri == null
                  ? l10n.t('Phone')
                  : '${l10n.t('Phone')}: ${_formatMapPhoneForDisplay(phone!)}',
              icon: Icons.phone_outlined,
              onTap: phoneUri == null || onOpenExternal == null
                  ? null
                  : () => onOpenExternal!(phoneUri),
            ),
            const SizedBox(width: 8),
            _MapContactActionButton(
              key: ValueKey('map-email-lodging-${lodging.id}'),
              tooltip: emailUri == null
                  ? l10n.t('Email')
                  : '${l10n.t('Email')}: $email',
              icon: Icons.email_outlined,
              onTap: emailUri == null || onOpenExternal == null
                  ? null
                  : () => onOpenExternal!(emailUri),
            ),
          ],
        ),
        if (facts.isNotEmpty) ...[
          const SizedBox(height: 12),
          _MapLodgingFactsRow(facts: facts),
        ],
        if (address != null && address.isNotEmpty) ...[
          const SizedBox(height: 12),
          _MapSelectionDetail(icon: Icons.location_on_outlined, value: address),
        ],
        if (lodging.bookingUri != null) ...[
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const ValueKey('map-lodging-book'),
            onPressed: onBook,
            style: FilledButton.styleFrom(
              backgroundColor: EurotrexPalette.blue,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(46),
            ),
            icon: const Icon(Icons.open_in_new_rounded),
            label: Text(l10n.t('Book')),
          ),
        ],
      ],
    );
  }
}

class _MapContactActionButton extends StatelessWidget {
  const _MapContactActionButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: enabled
            ? EurotrexPalette.paleBlue.withValues(alpha: 0.55)
            : Colors.black.withValues(alpha: 0.035),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox.square(
            dimension: 42,
            child: Icon(
              icon,
              size: 20,
              color: enabled ? EurotrexPalette.blue : Colors.black26,
            ),
          ),
        ),
      ),
    );
  }
}

class _MapLodgingFactData {
  const _MapLodgingFactData({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;
}

class _MapLodgingFactsRow extends StatelessWidget {
  const _MapLodgingFactsRow({required this.facts});

  final List<_MapLodgingFactData> facts;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border.symmetric(
          horizontal: BorderSide(
            color: EurotrexPalette.paleBlue.withValues(alpha: 0.9),
          ),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var index = 0; index < facts.length; index++) ...[
              _MapLodgingFact(data: facts[index]),
              if (index < facts.length - 1)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  child: Text(
                    '|',
                    style: TextStyle(
                      color: EurotrexPalette.navy.withValues(alpha: 0.24),
                      fontSize: 20,
                      fontWeight: FontWeight.w300,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MapLodgingFact extends StatelessWidget {
  const _MapLodgingFact({required this.data});

  final _MapLodgingFactData data;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: data.label,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(data.icon, size: 15, color: EurotrexPalette.blue),
          const SizedBox(width: 5),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                data.label,
                style: TextStyle(
                  fontSize: 8.5,
                  color: EurotrexPalette.navy.withValues(alpha: 0.62),
                ),
              ),
              Text(
                data.value,
                style: const TextStyle(
                  color: EurotrexPalette.navy,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String? _mapNonEmpty(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

String? _mapMeaningfulTime(String? value) {
  final time = _mapNonEmpty(value);
  return time == '00:00' || time == '0:00' ? null : time;
}

String? _mapLodgingOpeningHours(Lodging lodging) {
  final opening = _mapMeaningfulTime(lodging.openingTime);
  final closing = _mapMeaningfulTime(lodging.closingTime);
  if (opening == null) return closing;
  if (closing == null) return opening;
  return '$opening–$closing';
}

String? _formatMapLodgingPrice(Lodging lodging, AppLocalizations l10n) {
  final minimum = lodging.priceMinEur;
  final maximum = lodging.priceMaxEur;
  if (minimum != null || maximum != null) {
    final low = minimum ?? maximum!;
    final high = maximum ?? minimum!;
    if (low == 0 && high == 0) return l10n.t('Free');
    return _formatMapEuro(low, high > low ? high : null, l10n);
  }
  return _mapNonEmpty(lodging.minPriceText);
}

String _formatMapEuro(double minimum, double? maximum, AppLocalizations l10n) {
  final low = _formatMapNumber(minimum, l10n);
  final high = maximum == null ? null : _formatMapNumber(maximum, l10n);
  if (const {'de', 'es', 'it', 'fr'}.contains(l10n.locale.languageCode)) {
    return '${high == null ? low : '$low–$high'}\u00a0€';
  }
  return high == null ? '€$low' : '€$low–€$high';
}

String _formatMapNumber(double value, AppLocalizations l10n) {
  final amount = value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2);
  return const {'de', 'es', 'it', 'fr'}.contains(l10n.locale.languageCode)
      ? amount.replaceFirst('.', ',')
      : amount;
}

String _formatMapPhoneForDisplay(String number) {
  if (!number.startsWith('+357')) return number;
  final national = number.substring(4);
  if (national.length != 8) return '+357 $national';
  return '+357 ${national.substring(0, 2)} '
      '${national.substring(2, 5)} ${national.substring(5)}';
}

class MapAlternativeRouteInfoSheet extends StatelessWidget {
  const MapAlternativeRouteInfoSheet.excursion({
    required TrailExcursionRoute route,
    required this.formatter,
    required this.onClose,
    super.key,
  }) : excursionRoute = route,
       detourRoute = null;

  const MapAlternativeRouteInfoSheet.detour({
    required TrailDetourRoute route,
    required this.formatter,
    required this.onClose,
    super.key,
  }) : detourRoute = route,
       excursionRoute = null;

  final TrailExcursionRoute? excursionRoute;
  final TrailDetourRoute? detourRoute;
  final MeasurementFormatter formatter;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final excursion = excursionRoute?.excursion;
    final detour = detourRoute?.detour;
    final isExcursion = excursion != null;
    final title = excursion?.displayName ?? detour!.name;
    final distanceKm = excursion?.routeDistanceKm ?? detour!.routeDistanceKm;
    final walkingMinutes =
        excursion?.estimatedWalkingTimeMinutes ??
        detour!.estimatedWalkingTimeMinutes;
    final ascentM = excursion?.elevationUpM ?? detour!.elevationUpM;
    final descentM = excursion?.elevationDownM ?? detour!.elevationDownM;
    return _MapSelectionSheet(
      key: ValueKey(
        'map-alternative-route-sheet-${excursion?.id ?? detour?.id}',
      ),
      title: title,
      subtitle: l10n.t(isExcursion ? 'Excursion' : 'Detour'),
      icon: isExcursion ? Icons.alt_route_rounded : Icons.fork_right_rounded,
      accentColor: isExcursion ? _excursionBlueTeal : _detourPurple,
      onClose: onClose,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _MapMetricChip(
              icon: Icons.route_outlined,
              value: formatter.distance(distanceKm),
            ),
            _MapMetricChip(
              icon: Icons.schedule_rounded,
              value: _formatMapWalkingTime(walkingMinutes, l10n),
            ),
            _MapMetricChip(
              icon: Icons.arrow_upward_rounded,
              value: formatter.altitude(ascentM),
            ),
            _MapMetricChip(
              icon: Icons.arrow_downward_rounded,
              value: formatter.altitude(descentM),
            ),
          ],
        ),
      ],
    );
  }
}

String _formatMapWalkingTime(int minutes, AppLocalizations l10n) {
  final hours = minutes ~/ 60;
  final remaining = minutes % 60;
  if (hours == 0) return '$remaining ${l10n.t('min')}';
  if (remaining == 0) return '$hours ${l10n.t('h')}';
  return '$hours ${l10n.t('h')} $remaining ${l10n.t('min')}';
}

double _directionsSheetCompactSize(
  BuildContext context,
  BoxConstraints constraints,
  PoiDirectionsCard directions,
) =>
    ((104 +
                directions.compactHeight(context, constraints.maxWidth - 32) +
                MediaQuery.paddingOf(context).bottom) /
            constraints.maxHeight)
        .clamp(0.11, 0.7)
        .toDouble();

class _MapSelectionSheet extends StatefulWidget {
  const _MapSelectionSheet({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accentColor,
    required this.onClose,
    required this.children,
    this.headerFooter,
    this.headerAction,
    this.leading,
    this.minimalCompact = false,
  });

  final Widget? headerFooter;
  final Widget? headerAction;
  final Widget? leading;
  final double compactSize = 0.14;
  final bool minimalCompact;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accentColor;
  final VoidCallback onClose;
  final List<Widget> children;

  @override
  State<_MapSelectionSheet> createState() => _MapSelectionSheetState();
}

class _MapSelectionSheetState extends State<_MapSelectionSheet> {
  double _compactSize = 0.14;
  bool _expanded = false;
  bool _directionsExpanded = false;
  double? _sizeBeforeDirections;
  double get _maximumSize => widget.minimalCompact ? 0.85 : 0.62;
  double get _expandedSize =>
      math.min(_maximumSize, math.max(0.44, _compactSize + 0.15));

  @override
  void initState() {
    super.initState();
    _compactSize = widget.compactSize;
    _controller.addListener(_extentChanged);
  }

  void _extentChanged() {
    if (!_controller.isAttached) return;
    final expanded = _controller.size > _compactSize + 0.035;
    if (expanded == _expanded) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _controller.isAttached) {
        final next = _controller.size > _compactSize + 0.035;
        if (next != _expanded) setState(() => _expanded = next);
      }
    });
  }

  final DraggableScrollableController _controller =
      DraggableScrollableController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _toggleExpanded() async {
    if (!_controller.isAttached) return;
    await _controller.animateTo(
      _controller.size <= _compactSize + 0.035 ? _expandedSize : _compactSize,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final footer = widget.headerFooter;
        if (footer is PoiDirectionsCard && footer.controller.route == null) {
          _directionsExpanded = false;
          _sizeBeforeDirections = null;
        }
        final nextCompact = widget.minimalCompact && footer is PoiDirectionsCard
            ? _directionsSheetCompactSize(context, constraints, footer)
            : widget.compactSize;
        if ((nextCompact - _compactSize).abs() > 0.001) {
          final previousCompact = _compactSize;
          final previousSize = _controller.isAttached
              ? _controller.size
              : previousCompact;
          final wasCompact = (previousSize - previousCompact).abs() < 0.001;
          _compactSize = nextCompact;
          if (wasCompact) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted &&
                  _controller.isAttached &&
                  (_controller.size - previousSize).abs() < 0.001) {
                _controller.jumpTo(_compactSize);
              }
            });
          }
        }
        return Align(
          alignment: Alignment.bottomCenter,
          child: DraggableScrollableSheet(
            controller: _controller,
            initialChildSize: _compactSize,
            minChildSize: widget.minimalCompact ? _compactSize : 0.11,
            maxChildSize: _maximumSize,
            // Directions cards retain the height chosen by the user. Updating
            // details during a drag must not launch a snap back to compact.
            snap: !widget.minimalCompact,
            snapSizes: widget.minimalCompact ? null : const [0.14, 0.44, 0.62],
            expand: false,
            builder: (context, scrollController) {
              return Material(
                color: _sand,
                elevation: 12,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
                ),
                clipBehavior: Clip.antiAlias,
                child: ListView(
                  controller: scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.only(
                    bottom: 16 + MediaQuery.paddingOf(context).bottom,
                  ),
                  children: [
                    InkWell(
                      onTap: _toggleExpanded,
                      child: Ink(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              EurotrexPalette.navy,
                              EurotrexPalette.blue,
                            ],
                          ),
                        ),
                        padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
                        child: Column(
                          children: [
                            Container(
                              width: 40,
                              height: 4,
                              decoration: BoxDecoration(
                                color: Colors.white54,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                widget.leading ??
                                    Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: widget.accentColor,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        widget.icon,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                    ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    widget.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                if (footer is PoiDirectionsCard)
                                  footer.headerActions(context),
                                if (widget.headerAction != null)
                                  widget.headerAction!,
                                IconButton(
                                  tooltip: context.l10n.t('Close'),
                                  color: Colors.white,
                                  onPressed: widget.onClose,
                                  icon: const Icon(Icons.close_rounded),
                                ),
                              ],
                            ),
                            if (widget.subtitle.isNotEmpty &&
                                (!widget.minimalCompact || _expanded))
                              Padding(
                                padding: EdgeInsets.only(
                                  left: widget.leading != null ? 34 : 44,
                                ),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    widget.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (footer != null &&
                        (footer is! PoiDirectionsCard || footer.hasStatus))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: footer is PoiDirectionsCard
                            ? footer.summary(
                                context,
                                expanded: _directionsExpanded,
                                onToggle: () {
                                  final opening = !_directionsExpanded;
                                  if (opening) {
                                    _sizeBeforeDirections =
                                        _controller.isAttached
                                        ? _controller.size
                                        : _compactSize;
                                  }
                                  final target = opening
                                      ? math.max(
                                          _sizeBeforeDirections!,
                                          _expandedSize,
                                        )
                                      : (_sizeBeforeDirections ?? _compactSize)
                                            .clamp(_compactSize, _maximumSize)
                                            .toDouble();
                                  setState(() => _directionsExpanded = opening);
                                  if (!opening) _sizeBeforeDirections = null;
                                  if (_controller.isAttached) {
                                    _controller.animateTo(
                                      target,
                                      duration: const Duration(
                                        milliseconds: 260,
                                      ),
                                      curve: Curves.easeOutCubic,
                                    );
                                  }
                                },
                              )
                            : footer,
                      ),
                    if (!widget.minimalCompact || _expanded)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: widget.children,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _MapSelectionDetail extends StatelessWidget {
  const _MapSelectionDetail({required this.icon, required this.value});

  final IconData icon;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: EurotrexPalette.blue),
        const SizedBox(width: 8),
        Expanded(
          child: Text(value, style: const TextStyle(color: _ink, fontSize: 13)),
        ),
      ],
    );
  }
}

class _MapMetricChip extends StatelessWidget {
  const _MapMetricChip({required this.icon, required this.value});

  final IconData icon;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.black12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: EurotrexPalette.blue),
          const SizedBox(width: 5),
          Text(
            value,
            style: const TextStyle(
              color: _ink,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class MapStageInfoSheet extends StatefulWidget {
  const MapStageInfoSheet({
    required this.stage,
    required this.stageIndex,
    required this.stages,
    required this.direction,
    required this.formatter,
    required this.onOpenDetails,
    required this.onClose,
    this.excursions = const [],
    this.detours = const [],
    this.directions,
    this.route,
    super.key,
  });

  final Widget? directions;
  final PoiDirections? route;
  final TrailStage stage;
  final int stageIndex;
  final List<TrailStage> stages;
  final TrailDirection direction;
  final MeasurementFormatter formatter;
  final VoidCallback onOpenDetails;
  final VoidCallback onClose;
  final List<TrailExcursion> excursions;
  final List<TrailDetour> detours;

  @override
  State<MapStageInfoSheet> createState() => _MapStageInfoSheetState();
}

class _MapStageInfoSheetState extends State<MapStageInfoSheet> {
  static const _compactSize = 0.14;
  static const _minimumSize = 0.11;
  static const _expandedSize = 0.86;
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();

  @override
  void dispose() {
    _sheetController.dispose();
    super.dispose();
  }

  Future<void> _toggleExpanded() async {
    if (!_sheetController.isAttached) return;
    await _sheetController.animateTo(
      _sheetController.size < 0.4 ? 0.62 : _compactSize,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final stage = widget.stage;
    final l10n = context.l10n;
    final endpointLabel = widget.stageIndex == 0
        ? l10n.t('Start')
        : widget.stageIndex == widget.stages.length - 1
        ? l10n.t('Finish')
        : null;

    if (widget.directions != null) {
      return _MapSelectionSheet(
        key: const ValueKey('map-stage-info-sheet'),
        title: stage.name,
        subtitle:
            '${l10n.t('Cyprus-E4').toUpperCase()} · ${(endpointLabel ?? l10n.stage(stage.sequence)).toUpperCase()} · ${widget.stageIndex + 1}/${widget.stages.length}',
        icon: Icons.place_rounded,
        accentColor: EurotrexPalette.blue,
        leading: const StagePinIcon(),
        onClose: widget.onClose,
        headerFooter: widget.directions,
        minimalCompact: true,
        children: [
          StageInfoCards(
            stage: stage,
            stages: widget.stages,
            index: widget.stageIndex,
            direction: widget.direction,
            formatter: widget.formatter,
            excursions: widget.excursions,
            detours: widget.detours,
          ),
          const SizedBox(height: 24),
          FilledButton(
            key: const ValueKey('map-open-stage-info'),
            onPressed: widget.onOpenDetails,
            child: Text(l10n.t('Open Stage')),
          ),
        ],
      );
    }

    return Align(
      alignment: Alignment.bottomCenter,
      child: DraggableScrollableSheet(
        controller: _sheetController,
        initialChildSize: _compactSize,
        minChildSize: _minimumSize,
        maxChildSize: _expandedSize,
        snap: true,
        snapSizes: const [_compactSize, 0.5, _expandedSize],
        expand: false,
        builder: (context, scrollController) {
          return Material(
            key: const ValueKey('map-stage-info-sheet'),
            color: _sand,
            elevation: 12,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListView(
              key: const ValueKey('map-stage-info-sheet-scroll'),
              controller: scrollController,
              padding: EdgeInsets.only(
                bottom: 16 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                InkWell(
                  key: const ValueKey('map-stage-info-sheet-header'),
                  onTap: _toggleExpanded,
                  child: Ink(
                    key: const ValueKey('map-stage-info-sheet-header-surface'),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [EurotrexPalette.navy, EurotrexPalette.blue],
                      ),
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
                    child: Column(
                      children: [
                        Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.white54,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const StagePinIcon(),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    stage.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${l10n.t('Cyprus-E4').toUpperCase()} · ${(endpointLabel ?? l10n.stage(stage.sequence)).toUpperCase()} · ${widget.stageIndex + 1}/${widget.stages.length}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white60,
                                      fontSize: 9,
                                      letterSpacing: 1,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: l10n.t('Close stage summary'),
                              color: Colors.white,
                              onPressed: widget.onClose,
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: StageInfoCards(
                    stage: stage,
                    stages: widget.stages,
                    index: widget.stageIndex,
                    direction: widget.direction,
                    formatter: widget.formatter,
                    excursions: widget.excursions,
                    detours: widget.detours,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
                  child: FilledButton(
                    key: const ValueKey('map-open-stage-info'),
                    onPressed: widget.onOpenDetails,
                    style: FilledButton.styleFrom(
                      backgroundColor: EurotrexPalette.blue,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: Text(l10n.t('Open Stage')),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class LodgingMapSummaryCard extends StatelessWidget {
  const LodgingMapSummaryCard({
    required this.lodging,
    required this.formatter,
    required this.onTap,
    required this.onClose,
    super.key,
  });

  final Lodging lodging;
  final MeasurementFormatter formatter;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final name = lodging.name?.trim();
    final type = lodging.type?.trim();
    final village = lodging.village?.trim();
    final bookingAvailable = lodging.bookingUri != null;
    final details = <String>[
      if (type != null && type.isNotEmpty) l10n.t(type),
      if (village != null && village.isNotEmpty) l10n.t(village),
      if (lodging.distanceFromTrailKm case final distance?)
        '${formatter.distance(distance)} ${l10n.t('from trail')}',
      if (!bookingAvailable) l10n.t('Booking link unavailable'),
    ].join(' · ');

    return Material(
      color: Colors.white,
      elevation: 5,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('lodging-map-summary-${lodging.id}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(11, 7, 3, 7),
          child: Row(
            children: [
              const Icon(
                Icons.hotel_rounded,
                size: 19,
                color: _accommodationBlue,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name == null || name.isEmpty
                          ? l10n.t('Accommodation')
                          : l10n.t(name),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: _ink,
                      ),
                    ),
                    if (details.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        details,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                bookingAvailable
                    ? Icons.open_in_new_rounded
                    : Icons.link_off_rounded,
                size: 16,
                color: bookingAvailable ? _accommodationBlue : Colors.black38,
              ),
              IconButton(
                key: ValueKey('lodging-map-summary-close-${lodging.id}'),
                tooltip: l10n.t('Close accommodation summary'),
                visualDensity: VisualDensity.compact,
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded, size: 17),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MapControl extends StatelessWidget {
  const _MapControl({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.isSelected = false,
    this.label,
    this.selectedColor = _accommodationBlue,
  });

  final String tooltip;
  final IconData? icon;
  final VoidCallback onPressed;
  final bool isSelected;
  final Color selectedColor;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isSelected ? selectedColor : Colors.white,
      elevation: 3,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: label != null
            ? Text(
                label!,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: isSelected ? Colors.white : _ink,
                ),
              )
            : (icon == null
                  ? SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: isSelected ? Colors.white : _ink,
                      ),
                    )
                  : Icon(icon, color: isSelected ? Colors.white : _ink)),
      ),
    );
  }
}

class _MapboxSetupState extends StatelessWidget {
  const _MapboxSetupState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.map_outlined, size: 62, color: _green),
            const SizedBox(height: 18),
            Text(
              context.l10n.t('Map unavailable'),
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            Text(
              context.l10n.t(
                'The map service is not configured for this build.',
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyRouteState extends StatelessWidget {
  const _EmptyRouteState({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.route_outlined, size: 58, color: _green),
            const SizedBox(height: 16),
            Text(
              context.l10n.t('Route data is not on this device yet.'),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.download_rounded),
              label: Text(context.l10n.t('Download route')),
            ),
          ],
        ),
      ),
    );
  }
}

Color mapStagePointColor(TrailStage stage, {bool isSelected = false}) {
  if (isSelected) return _routeBlue;
  return switch (stageIsOnTrail(stage)) {
    true => _green,
    false => _yellow,
    null => _ink,
  };
}

RoutePoint routePointNearestDistance(
  List<RoutePoint> points,
  double distanceKm,
) {
  if (points.length == 1 || distanceKm <= points.first.distanceKm) {
    return points.first;
  }
  if (distanceKm >= points.last.distanceKm) return points.last;

  var low = 0;
  var high = points.length - 1;
  while (low < high) {
    final middle = (low + high) ~/ 2;
    if (points[middle].distanceKm < distanceKm) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  final after = points[low];
  final before = points[low - 1];
  return (after.distanceKm - distanceKm).abs() <
          (distanceKm - before.distanceKm).abs()
      ? after
      : before;
}

/// Keeps the full-route view north-up while Mapbox fits the route bounds.
double routeFitBearing(List<RoutePoint> points, Size viewportSize) => 0;
