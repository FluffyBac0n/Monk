import '../../trail/presentation/trail_direction_controller.dart';
import 'dart:convert';
import '../../../core/database/database_provider.dart';
import '../../elevation/presentation/elevation_controller.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app.dart';
import '../domain/trail_summary.dart';

class SelectedTrailController extends Notifier<String> {
  @override
  String build() => 'cyprus-e4';
  void select(String trailId) => state = trailId;
}

final selectedTrailIdProvider =
    NotifierProvider<SelectedTrailController, String>(
      SelectedTrailController.new,
    );
final publishedTrailsProvider = FutureProvider<List<TrailSummary>>((ref) async {
  if (!ref.watch(firebaseReadyProvider)) return availableTrails;
  final snapshot = await FirebaseFirestore.instance.collection('trails').get();
  return mergeTrailCatalogue({
    for (final doc in snapshot.docs) doc.id: doc.data(),
  });
});

final activeReleaseMetadataProvider = FutureProvider<Map<String, dynamic>>((
  ref,
) async {
  final id = ref.watch(selectedTrailIdProvider);
  ref.watch(elevationProvider);
  try {
    final settings = await ref.read(appDatabaseProvider).readSettings();
    final value = settings['trailReleaseMeta:$id'];
    return value == null
        ? {}
        : Map<String, dynamic>.from(jsonDecode(value) as Map);
  } catch (_) {
    return {};
  }
});

final selectedTrailProvider = Provider<TrailSummary>((ref) {
  final id = ref.watch(selectedTrailIdProvider);
  return (ref.watch(publishedTrailsProvider).value ?? availableTrails)
      .firstWhere(
        (trail) => trail.id == id,
        orElse: () => availableTrails.first,
      );
});

({String start, String end}) trailEndpoints(WidgetRef ref) => trailEndpointsFor(
  ref.watch(selectedTrailProvider),
  reversed: ref.watch(trailDirectionProvider).isReversed,
);

({String start, String end}) trailEndpointsFor(
  TrailSummary trail, {
  required bool reversed,
}) {
  final start = trail.id == 'cyprus-e4' ? 'Pafos Airport' : trail.startName;
  final end = trail.id == 'cyprus-e4' ? 'Larnaka Airport' : trail.endName;
  return reversed ? (start: end, end: start) : (start: start, end: end);
}
