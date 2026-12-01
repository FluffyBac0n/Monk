import '../../trails/presentation/selected_trail.dart';
import '../../commerce/presentation/commerce_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../elevation/domain/route_point.dart';
import '../data/offline_map_repository.dart';
import '../domain/offline_map_state.dart';

final offlineMapRepositoryProvider = Provider<OfflineMapRepository>(
  (ref) => OfflineMapRepository(trailId: ref.watch(selectedTrailIdProvider)),
);

final offlineMapProvider =
    AsyncNotifierProvider<OfflineMapController, OfflineMapState>(
      OfflineMapController.new,
    );

class OfflineMapController extends AsyncNotifier<OfflineMapState> {
  int _generation = 0;
  bool _checkingAccess = false;
  @override
  Future<OfflineMapState> build() {
    _generation++;
    _checkingAccess = false;
    ref.onDispose(() {
      _generation++;
    });
    // Invalidate the inactive controller directly when switching trails, before
    // its repository refreshes during a reopened map/settings screen's build.
    ref.watch(selectedTrailIdProvider);
    return ref.watch(offlineMapRepositoryProvider).readStatus();
  }

  Future<void> download(List<RoutePoint> points) async {
    if (state.value?.isDownloading == true || _checkingAccess) return;
    final generation = _generation;
    final trailId = ref.read(selectedTrailIdProvider);
    final repository = ref.read(offlineMapRepositoryProvider);
    _checkingAccess = true;
    final allowed = await ref.read(commerceProvider).canDownload(trailId);
    if (!ref.mounted || generation != _generation) return;
    _checkingAccess = false;
    if (!allowed) return;
    state = const AsyncData(
      OfflineMapState.downloading(progress: 0, completedBytes: 0),
    );
    try {
      final result = await repository.download(
        points,
        onProgress: (progress, completedBytes) {
          if (!ref.mounted || generation != _generation) return;
          state = AsyncData(
            OfflineMapState.downloading(
              progress: progress,
              completedBytes: completedBytes,
            ),
          );
        },
      );
      if (ref.mounted && generation == _generation) state = AsyncData(result);
    } catch (_) {
      if (!ref.mounted || generation != _generation) return;
      final interrupted = state.value;
      state = AsyncData(
        OfflineMapState.failed(
          'The offline map could not be downloaded. Check your connection and try again.',
          failure: OfflineMapFailure.download,
          progress: interrupted?.progress ?? 0,
          completedBytes: interrupted?.completedBytes ?? 0,
        ),
      );
    }
  }

  Future<void> delete() async {
    if (state.value?.isDownloading == true) return;
    final previous = state.value;
    state = const AsyncLoading();
    try {
      await ref.read(offlineMapRepositoryProvider).delete();
      state = const AsyncData(OfflineMapState.notDownloaded());
    } catch (_) {
      state = AsyncData(
        OfflineMapState.failed(
          'The offline map could not be removed.',
          failure: OfflineMapFailure.removal,
          completedBytes: previous?.completedBytes ?? 0,
          downloadedAt: previous?.downloadedAt,
        ),
      );
    }
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(offlineMapRepositoryProvider).readStatus(),
    );
  }
}
