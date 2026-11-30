import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:eurotrex/features/trails/domain/trail_summary.dart';
import 'package:eurotrex/features/trails/presentation/selected_trail.dart';
import 'package:eurotrex/features/trail/presentation/trail_direction_controller.dart';
import 'package:eurotrex/features/stages/domain/stage.dart';

TrailStage stage(int sequence, double distance) => TrailStage(
  id: '$sequence',
  sequence: sequence,
  name: '$sequence',
  accumulatedDistanceKm: distance,
  services: const {},
);

void main() {
  test(
    'Germany follows Cyprus, using imported metadata without exposing drafts',
    () {
      final trails = mergeTrailCatalogue({
        'germany-e4': {
          'name': 'Germany E4',
          'country': 'Germany',
          'totalDistanceKm': 348.21,
          'stageCount': 50,
        },
        'unpublished-test': {'name': 'Draft trail'},
        'austria-e4': {'name': 'Austria E4', 'publishedReleaseId': 'release-1'},
      });
      expect(trails.map((t) => t.id), [
        'cyprus-e4',
        'germany-e4',
        'austria-e4',
      ]);
      expect(trails[1].distanceKm, 348.21);
      expect(trails[1].stageCount, 50);
      expect(trails[1].country, 'Germany');
      expect(trails[1].heroAsset, 'assets/branding/germany_e4_alps.jpg');
    },
  );
  test('offline catalogue retains both imported trails', () {
    expect(mergeTrailCatalogue({}).map((t) => t.id), [
      'cyprus-e4',
      'germany-e4',
    ]);
  });
  test('German endpoints and reversal do not use Cyprus airports', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(selectedTrailIdProvider.notifier).select('germany-e4');
    expect(container.read(selectedTrailProvider).name, 'Germany-E4');
    expect(
      trailEndpointsFor(
        container.read(selectedTrailProvider),
        reversed: container.read(trailDirectionProvider).isReversed,
      ),
      (start: 'Hittisau', end: 'Großgmain'),
    );
    container.read(trailDirectionProvider.notifier).toggle();
    expect(
      trailEndpointsFor(
        container.read(selectedTrailProvider),
        reversed: container.read(trailDirectionProvider).isReversed,
      ),
      (start: 'Großgmain', end: 'Hittisau'),
    );
  });
  test('forward stage order works for both workbook numbering conventions', () {
    expect(
      stagesInRouteOrder([
        stage(3, 0),
        stage(1, 2),
        stage(2, 1),
      ]).map((s) => s.sequence),
      [3, 2, 1],
    );
    expect(
      stagesInRouteOrder([
        stage(3, 2),
        stage(2, 1),
        stage(1, 0),
      ]).map((s) => s.sequence),
      [1, 2, 3],
    );
    expect(
      stagesInRouteOrder([
        stage(4, 2),
        stage(3, 1),
        stage(2, 1),
        stage(1, 0),
      ]).map((s) => s.sequence),
      [1, 2, 3, 4],
    );
  });
}
