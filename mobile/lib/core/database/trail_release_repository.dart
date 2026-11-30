import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app.dart';
import '../../features/trails/presentation/selected_trail.dart';
import 'database_provider.dart';

import '../../features/elevation/domain/route_point.dart';
import '../../features/stages/domain/stage.dart';
import 'app_database.dart';

final trailReleaseRepositoryProvider = Provider<TrailReleaseRepository>(
  (ref) => TrailReleaseRepository(
    ref.watch(appDatabaseProvider),
    FirebaseFirestore.instance,
  ),
);

// One cached/updated snapshot feeds both geometry and stages.
final publishedTrailReleaseProvider =
    AsyncNotifierProvider<PublishedTrailReleaseController, TrailReleaseData?>(
      PublishedTrailReleaseController.new,
    );

class PublishedTrailReleaseController extends AsyncNotifier<TrailReleaseData?> {
  int _generation = 0;

  @override
  Future<TrailReleaseData?> build() async {
    final generation = ++_generation;
    final id = ref.watch(selectedTrailIdProvider);
    if (!ref.watch(firebaseReadyProvider)) return null;
    final repository = ref.watch(trailReleaseRepositoryProvider);
    TrailReleaseData? cached;
    try {
      cached = await repository.loadCached(id);
    } catch (_) {
      /* Fetch a complete release if cache is unusable. */
    }
    if (cached != null) {
      // Event-queue scheduling allows AsyncNotifier to publish the cache first.
      unawaited(
        Future<void>(() async {
          if (!ref.mounted || generation != _generation) return;
          await _refresh(repository, id, generation);
        }),
      );
      return cached;
    }
    try {
      final release = await repository.sync(id);
      return generation == _generation ? release : null;
    } catch (_) {
      return null;
    }
  }

  void cancelPending() {
    _generation++;
    if (ref.read(firebaseReadyProvider)) {
      ref
          .read(trailReleaseRepositoryProvider)
          .cancelPending(ref.read(selectedTrailIdProvider));
    }
  }

  Future<TrailReleaseData?> refresh() async {
    if (!ref.read(firebaseReadyProvider)) return null;
    return _refresh(
      ref.read(trailReleaseRepositoryProvider),
      ref.read(selectedTrailIdProvider),
      _generation,
    );
  }

  Future<TrailReleaseData?> _refresh(
    TrailReleaseRepository repository,
    String id,
    int generation,
  ) async {
    try {
      final next = await repository.sync(id);
      if (!ref.mounted || generation != _generation) return null;
      // A transient missing release must not replace a usable cached release.
      if (next != null && next.releaseId != state.value?.releaseId) {
        state = AsyncData(next);
      }
      return next ?? state.value;
    } catch (_) {
      if (!ref.mounted || generation != _generation) return null;
      return state.value;
    }
  }
}

class TrailReleaseData {
  const TrailReleaseData(this.releaseId, this.points, this.stages);
  final String releaseId;
  final List<RoutePoint> points;
  final List<TrailStage> stages;
}

/// Geometry and stage distances are validated and activated in one SQLite commit.
class TrailReleaseRepository {
  TrailReleaseRepository(this.database, this.firestore);
  final AppDatabase database;
  final FirebaseFirestore firestore;
  static final _pending = <String, Future<TrailReleaseData?>>{};
  static final _cancelled = <String, int>{};
  String _key(String trailId) =>
      '${identityHashCode(database)}:${identityHashCode(firestore)}:$trailId';
  void cancelPending(String trailId) {
    final key = _key(trailId);
    if (_pending.containsKey(key)) _cancelled[key] = (_cancelled[key] ?? 0) + 1;
  }

  Future<TrailReleaseData?> sync(String trailId) {
    final key = _key(trailId);
    final generation = _cancelled[key] ?? 0;
    return _pending.putIfAbsent(
      key,
      () => _sync(trailId, () => (_cancelled[key] ?? 0) == generation)
          .whenComplete(() {
            _pending.remove(key);
            _cancelled.remove(key);
          }),
    );
  }

  Future<TrailReleaseData?> loadCached(String trailId) async {
    final snapshot = await database.readTrailSnapshot(trailId);
    final releaseId = snapshot.settings['trailRelease:$trailId'];
    final metadata = jsonDecode(
      snapshot.settings['trailReleaseMeta:$trailId'] ?? '{}',
    );
    if (releaseId == null ||
        metadata is! Map ||
        metadata['verificationSchema'] != 1 ||
        snapshot.points.length < 2 ||
        snapshot.stages.length < 2) {
      return null;
    }
    return TrailReleaseData(releaseId, snapshot.points, snapshot.stages);
  }

  Future<TrailReleaseData?> _sync(
    String trailId,
    bool Function() isCurrent,
  ) async {
    final trail = firestore.collection('trails').doc(trailId);
    final root = await trail.get(const GetOptions(source: Source.server));
    final releaseId = root.data()?['publishedReleaseId'] as String?;
    if (releaseId == null) {
      return null; // Legacy trails keep their existing readers.
    }
    final cached = await loadCached(trailId);
    if (cached?.releaseId == releaseId) return cached;
    final release = trail.collection('releases').doc(releaseId);
    final manifest = (await release.get(
      const GetOptions(source: Source.server),
    )).data();
    if (manifest == null || manifest['published'] != true) {
      throw const FormatException('Trail release is not published.');
    }
    final snapshots = await Future.wait([
      release
          .collection('routeChunks')
          .orderBy('chunkIndex')
          .get(const GetOptions(source: Source.server)),
      release
          .collection('stages')
          .orderBy('sequence', descending: true)
          .get(const GetOptions(source: Source.server)),
    ]);
    final chunks = snapshots[0].docs.map((d) => d.data()).toList();
    final stageRows = snapshots[1].docs;
    if (chunks.length != manifest['chunkCount'] ||
        stageRows.length != manifest['stageCount']) {
      throw const FormatException('Incomplete trail release.');
    }
    // Pass only plain route metadata/data to the worker, not Firebase objects.
    final points = await compute(_decodeRelease, (
      manifest: <String, dynamic>{
        'pointStride': manifest['pointStride'],
        'chunkCount': manifest['chunkCount'],
        'pointCount': manifest['pointCount'],
      },
      chunks: chunks,
    ));
    final stages = stagesInRouteOrder(
      stageRows.map((d) => TrailStage.fromFirestore(d.id, d.data())),
    );
    if (stages.length < 2 ||
        stages.any(
          (s) =>
              s.accumulatedDistanceKm == null ||
              !s.accumulatedDistanceKm!.isFinite ||
              s.accumulatedDistanceKm! < 0 ||
              s.accumulatedDistanceKm! > points.last.distanceKm + 0.01,
        )) {
      throw const FormatException('Invalid release stages.');
    }
    if (!isCurrent()) return null;
    await database.replaceTrailRelease(
      trailId,
      releaseId,
      points,
      stages,
      metadata: releaseProvenance(manifest),
      shouldWrite: isCurrent,
    );
    return isCurrent() ? TrailReleaseData(releaseId, points, stages) : null;
  }
}

List<RoutePoint> _decodeRelease(
  ({Map<String, dynamic> manifest, List<Map<String, dynamic>> chunks}) input,
) => decodeReleasePoints(input.manifest, input.chunks);

List<RoutePoint> decodeReleasePoints(
  Map<String, dynamic> manifest,
  List<Map<String, dynamic>> chunks,
) {
  if (manifest['pointStride'] != 5 || chunks.length != manifest['chunkCount']) {
    throw const FormatException('Unsupported or incomplete release.');
  }
  final points = <RoutePoint>[];
  for (var i = 0; i < chunks.length; i++) {
    final chunk = chunks[i];
    final values = chunk['points'];
    if (chunk['chunkIndex'] != i ||
        chunk['startPointIndex'] != points.length ||
        values is! List ||
        values.length % 5 != 0) {
      throw const FormatException('Invalid release chunk order.');
    }
    for (var n = 0; n < values.length; n += 5) {
      final p = values.sublist(n, n + 5);
      if (p.any((v) => v is! num || !v.isFinite)) {
        throw const FormatException('Invalid release coordinate.');
      }
      final v = p.cast<num>();
      if (v[0].abs() > 90 ||
          v[1].abs() > 180 ||
          v[3] < 0 ||
          v[4] < 0 ||
          (points.isNotEmpty && v[3] < points.last.distanceKm)) {
        throw const FormatException('Invalid release distances.');
      }
      points.add(
        RoutePoint(
          pointIndex: points.length,
          lat: v[0].toDouble(),
          lng: v[1].toDouble(),
          altitudeM: v[2].toDouble(),
          distanceKm: v[3].toDouble(),
          reverseDistanceKm: v[4].toDouble(),
        ),
      );
    }
    if (chunk['endPointIndex'] != points.length - 1) {
      throw const FormatException('Incomplete release chunk.');
    }
  }
  if (points.length < 2 ||
      points.length != manifest['pointCount'] ||
      points.first.distanceKm.abs() > 0.001 ||
      points.last.reverseDistanceKm.abs() > 0.001 ||
      points.any(
        (p) =>
            (p.distanceKm + p.reverseDistanceKm - points.last.distanceKm)
                .abs() >
            0.001,
      )) {
    throw const FormatException('Incomplete release points.');
  }
  return points;
}

/// Older approval fields do not establish member-organisation verification.
Map<String, Object?> releaseProvenance(Map<String, dynamic> manifest) {
  final raw = manifest['verification'];
  final verification = raw is Map ? raw : <String, dynamic>{};
  final verified =
      verification['status'] == 'verified' &&
      verification['organisationId'] is String &&
      verification['organisationName'] is String &&
      verification['verifiedAt'] is Timestamp &&
      verification['revisionId'] == manifest['revisionId'] &&
      verification['payloadHash'] is String &&
      verification['payloadHash'] == manifest['payloadHash'];
  return {
    'verificationSchema': 1,
    'source': manifest['source'],
    'sourceType': manifest['sourceType'] ?? 'unknown',
    'sourceUrl': manifest['sourceUrl'],
    'attribution': manifest['attribution'],
    'organisationVerified': verified,
    'verifiedBy': verified ? verification['organisationName'] : null,
    'verifierName': verified ? verification['verifierName'] : null,
    'verificationCountry': verified ? verification['country'] : null,
    'verificationScope': verified ? verification['scope'] : null,
    'verifiedAtMs': verified
        ? (verification['verifiedAt'] as Timestamp).millisecondsSinceEpoch
        : null,
    'publishedAtMs':
        (manifest['publishedAt'] as Timestamp?)?.millisecondsSinceEpoch,
  };
}
