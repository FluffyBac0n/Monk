import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';
import '../../elevation/presentation/elevation_controller.dart';
import '../../stages/presentation/stages_controller.dart';
import 'selected_trail.dart';

final trailCacheSummaryProvider = FutureProvider.family<TrailCacheSummary, String>((
  ref,
  id,
) {
  // Recheck the previously active trail when leaving it. While selected, refresh
  // after downloads, updates or offline-data deletion change its controllers.
  if (ref.watch(selectedTrailIdProvider) == id) {
    ref.watch(stagesProvider);
    ref.watch(elevationProvider);
  }
  return ref.watch(appDatabaseProvider).readTrailCacheSummary(id);
});
