import '../../trails/presentation/selected_trail.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app.dart';
import '../data/lodging_repository.dart';
import '../data/cached_lodging_repository.dart';
import '../domain/lodging.dart';

final lodgingRepositoryProvider = Provider<LodgingRepository>((ref) {
  final firebaseReady = ref.watch(firebaseReadyProvider);
  return FirestoreLodgingRepository(
    firestore: firebaseReady ? FirebaseFirestore.instance : null,
  );
});

final cachedLodgingRepositoryProvider = Provider<CachedLodgingRepository>(
  (ref) => CachedLodgingRepository(ref.watch(lodgingRepositoryProvider)),
);

final lodgingsForTrailProvider = FutureProvider<List<Lodging>>((ref) {
  final cache = ref.watch(cachedLodgingRepositoryProvider);
  final trail = ref.watch(selectedTrailIdProvider);
  if (ref.isRefresh) cache.invalidate(trail);
  return cache.loadForTrail(trailId: trail);
});

final lodgingsForStageProvider = FutureProvider.autoDispose
    .family<List<Lodging>, String>((ref, stageId) {
      final cache = ref.watch(cachedLodgingRepositoryProvider);
      final trail = ref.watch(selectedTrailIdProvider);
      if (ref.isRefresh) cache.invalidate(trail, stageId: stageId);
      return cache.loadForStage(trailId: trail, stageId: stageId);
    });
