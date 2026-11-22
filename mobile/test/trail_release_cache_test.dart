import 'dart:async';
import 'package:eurotrex/app.dart';
import 'package:eurotrex/core/database/app_database.dart';
import 'package:eurotrex/core/database/trail_release_repository.dart';
import 'package:eurotrex/features/elevation/domain/route_point.dart';
import 'package:eurotrex/features/stages/domain/stage.dart';
import 'package:eurotrex/features/trails/presentation/selected_trail.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

TrailReleaseData release(String id) => TrailReleaseData(
  id,
  [
    const RoutePoint(
      pointIndex: 0,
      lat: 35,
      lng: 33,
      altitudeM: 1,
      distanceKm: 0,
      reverseDistanceKm: 1,
    ),
    const RoutePoint(
      pointIndex: 1,
      lat: 35,
      lng: 33.01,
      altitudeM: 2,
      distanceKm: 1,
      reverseDistanceKm: 0,
    ),
  ],
  [TrailStage(id: id, sequence: 1, name: id, services: {})],
);

class _Repository extends TrailReleaseRepository {
  _Repository() : super(AppDatabase(), FakeFirebaseFirestore());
  final cached = <String, TrailReleaseData>{};
  final requests = <String, Completer<TrailReleaseData?>>{};
  @override
  Future<TrailReleaseData?> loadCached(String id) async => cached[id];
  @override
  Future<TrailReleaseData?> sync(String id) =>
      requests.putIfAbsent(id, Completer<TrailReleaseData?>.new).future;
}

void main() {
  test(
    'cancelling a refresh prevents late data from reaching the UI',
    () async {
      final repository = _Repository()..cached['cyprus-e4'] = release('old');
      final container = ProviderContainer(
        overrides: [
          firebaseReadyProvider.overrideWithValue(true),
          trailReleaseRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      await container.read(publishedTrailReleaseProvider.future);
      await Future<void>.delayed(Duration.zero);
      container.read(publishedTrailReleaseProvider.notifier).cancelPending();
      repository.requests['cyprus-e4']!.complete(release('late'));
      await container.pump();
      expect(
        container.read(publishedTrailReleaseProvider).requireValue!.releaseId,
        'old',
      );
    },
  );
  test(
    'cached release is visible before network completes; both projections update together',
    () async {
      final repository = _Repository()..cached['cyprus-e4'] = release('old');
      final container = ProviderContainer(
        overrides: [
          firebaseReadyProvider.overrideWithValue(true),
          trailReleaseRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      final geometry = FutureProvider(
        (ref) async =>
            (await ref.watch(publishedTrailReleaseProvider.future))?.points,
      );
      final stages = FutureProvider(
        (ref) async =>
            (await ref.watch(publishedTrailReleaseProvider.future))?.stages,
      );
      final subscription = container.listen(
        publishedTrailReleaseProvider,
        (_, _) {},
      );
      addTearDown(subscription.close);
      final old = await container.read(publishedTrailReleaseProvider.future);
      expect(old!.releaseId, 'old');
      await container.read(geometry.future);
      await container.read(stages.future);
      await Future<void>.delayed(Duration.zero);
      final next = release('new');
      repository.requests['cyprus-e4']!.complete(next);
      await container.pump();
      await Future<void>.delayed(Duration.zero);
      expect(await container.read(geometry.future), same(next.points));
      expect(await container.read(stages.future), same(next.stages));
    },
  );
  test('failed background refresh preserves cached data', () async {
    final repository = _Repository()..cached['cyprus-e4'] = release('old');
    final container = ProviderContainer(
      overrides: [
        firebaseReadyProvider.overrideWithValue(true),
        trailReleaseRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    await container.read(publishedTrailReleaseProvider.future);
    await Future<void>.delayed(Duration.zero);
    repository.requests['cyprus-e4']!.completeError(StateError('offline'));
    await container.pump();
    expect(
      container.read(publishedTrailReleaseProvider).requireValue!.releaseId,
      'old',
    );
  });
  test('late refresh cannot replace a different selected trail', () async {
    final repository = _Repository()
      ..cached['cyprus-e4'] = release('old')
      ..cached['other'] = release('other');
    final container = ProviderContainer(
      overrides: [
        firebaseReadyProvider.overrideWithValue(true),
        trailReleaseRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    await container.read(publishedTrailReleaseProvider.future);
    await Future<void>.delayed(Duration.zero);
    container.read(selectedTrailIdProvider.notifier).select('other');
    expect(
      (await container.read(publishedTrailReleaseProvider.future))!.releaseId,
      'other',
    );
    repository.requests['cyprus-e4']!.complete(release('late'));
    await container.pump();
    expect(
      container.read(publishedTrailReleaseProvider).requireValue!.releaseId,
      'other',
    );
  });
  test('explicit refresh waits for the updated snapshot', () async {
    final repository = _Repository()..cached['cyprus-e4'] = release('old');
    final container = ProviderContainer(
      overrides: [
        firebaseReadyProvider.overrideWithValue(true),
        trailReleaseRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    await container.read(publishedTrailReleaseProvider.future);
    final refresh = container
        .read(publishedTrailReleaseProvider.notifier)
        .refresh();
    repository.requests['cyprus-e4']!.complete(release('new'));
    expect((await refresh)!.releaseId, 'new');
  });
}
