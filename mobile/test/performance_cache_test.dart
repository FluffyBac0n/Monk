import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:eurotrex/core/performance/last_value_cache.dart';
import 'package:eurotrex/features/accommodation/data/cached_lodging_repository.dart';
import 'package:eurotrex/features/accommodation/data/lodging_repository.dart';
import 'package:eurotrex/features/accommodation/domain/lodging.dart';

class _Source implements LodgingRepository {
  int trailCalls = 0, stageCalls = 0;
  bool fail = false;
  Completer<void>? delay;
  @override
  Future<List<Lodging>> loadForTrail({required String trailId}) async {
    trailCalls++;
    await delay?.future;
    if (fail) throw StateError('offline');
    return [
      Lodging(id: '$trailId-a', stageId: 'a'),
      Lodging(id: '$trailId-b', stageId: 'b'),
    ];
  }

  @override
  Future<List<Lodging>> loadForStage({
    required String trailId,
    required String stageId,
  }) async {
    stageCalls++;
    await delay?.future;
    if (fail) throw StateError('offline');
    return [Lodging(id: '$trailId-$stageId', stageId: stageId)];
  }
}

void main() {
  test(
    'refresh cannot be overwritten by an older in-flight lodging query',
    () async {
      final source = _Source()..delay = Completer<void>();
      final cache = CachedLodgingRepository(source);
      final oldDelay = source.delay!;
      final old = cache.loadForTrail(trailId: 'one');
      cache.invalidate('one');
      source.delay = Completer<void>();
      final fresh = cache.loadForTrail(trailId: 'one');
      source.delay!.complete();
      final freshResult = await fresh;
      oldDelay.complete();
      await old;
      expect(await cache.loadForTrail(trailId: 'one'), same(freshResult));
      expect(source.trailCalls, 2);
    },
  );
  test(
    'derived cache reuses immutable snapshots and invalidates for data/direction',
    () {
      final cache = LastValueCache<(List<int>, bool), int>();
      var calls = 0;
      final points = [1, 2];
      expect(cache.get((points, false), () => ++calls), 1);
      expect(cache.get((points, false), () => ++calls), 1);
      expect(cache.get((points, true), () => ++calls), 2);
      expect(cache.get(([1, 3], true), () => ++calls), 3);
    },
  );
  test(
    'lodging cache shares full-trail data, isolates trails, and expires',
    () async {
      var now = DateTime(2026);
      final source = _Source();
      final cache = CachedLodgingRepository(source, clock: () => now);
      await cache.loadForTrail(trailId: 'one');
      expect(
        (await cache.loadForStage(trailId: 'one', stageId: 'b')).single.id,
        'one-b',
      );
      expect(source.stageCalls, 0);
      await cache.loadForStage(trailId: 'two', stageId: 'b');
      expect(source.stageCalls, 1);
      now = now.add(const Duration(minutes: 6));
      await cache.loadForStage(trailId: 'one', stageId: 'b');
      expect(source.stageCalls, 2);
    },
  );
  test(
    'stage requests share in-flight work and failed requests can retry',
    () async {
      final source = _Source()..delay = Completer<void>();
      final cache = CachedLodgingRepository(source);
      final one = cache.loadForStage(trailId: 'one', stageId: 'a');
      final two = cache.loadForStage(trailId: 'one', stageId: 'a');
      expect(source.stageCalls, 1);
      source.delay!.complete();
      expect(identical(await one, await two), true);
      source.fail = true;
      await expectLater(
        cache.loadForStage(trailId: 'one', stageId: 'bad'),
        throwsStateError,
      );
      source.fail = false;
      expect(
        await cache.loadForStage(trailId: 'one', stageId: 'bad'),
        hasLength(1),
      );
    },
  );
  test(
    'cache eviction bounds memory without leaking one stage into another',
    () async {
      final source = _Source();
      final cache = CachedLodgingRepository(source, maxEntries: 2);
      for (final id in ['a', 'b', 'c', 'a']) {
        expect(
          (await cache.loadForStage(
            trailId: 'one',
            stageId: id,
          )).single.stageId,
          id,
        );
      }
      expect(source.stageCalls, 4);
    },
  );
}
