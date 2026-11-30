class TrailSummary {
  const TrailSummary({
    required this.id,
    required this.name,
    required this.description,
    required this.distanceKm,
    required this.stageCount,
    required this.highPointM,
    required this.startName,
    required this.endName,
    this.country = '',
    this.heroAsset,
    this.elevationUpM,
    this.elevationDownM,
  });

  final String id;
  final String name;
  final String description;
  final double distanceKm;
  final int stageCount;
  final double highPointM;
  final String startName;
  final String endName;
  final String country;
  final String? heroAsset;
  final double? elevationUpM;
  final double? elevationDownM;
}

const availableTrails = [
  TrailSummary(
    id: 'cyprus-e4',
    heroAsset: 'assets/branding/cyprus_e4_forest.jpg',
    country: 'Cyprus',
    name: 'Cyprus-E4',
    description:
        'A long-distance journey linking the coast, forests and Troodos mountain.',
    distanceKm: 558,
    stageCount: 123,
    highPointM: 1732,
    startName: 'Paphos',
    endName: 'Larnaca',
  ),
  TrailSummary(
    id: 'germany-e4',
    country: 'Germany',
    name: 'Germany-E4',
    description: '',
    distanceKm: 348.21076532748407,
    stageCount: 50,
    highPointM: 2070.66352783498,
    elevationUpM: 18560,
    elevationDownM: 19092,
    startName: 'Hittisau',
    endName: 'Großgmain',
    heroAsset: 'assets/branding/germany_e4_alps.jpg',
  ),
];

/// Built-in imported trails remain accessible offline. Other trails only appear
/// once a release has been published; merely creating an ERA draft is not enough.
List<TrailSummary> mergeTrailCatalogue(
  Map<String, Map<String, dynamic>> documents,
) {
  final trails = {for (final trail in availableTrails) trail.id: trail};
  for (final entry in documents.entries) {
    final data = entry.value;
    final fallback = trails[entry.key];
    if (fallback == null && data['publishedReleaseId'] is! String) continue;
    trails[entry.key] = TrailSummary(
      id: entry.key,
      name: fallback?.name ?? data['name'] as String? ?? entry.key,
      country: data['country'] as String? ?? fallback?.country ?? '',
      description:
          data['description'] as String? ?? fallback?.description ?? '',
      distanceKm:
          (data['totalDistanceKm'] as num?)?.toDouble() ??
          fallback?.distanceKm ??
          0,
      stageCount:
          (data['stageCount'] as num?)?.toInt() ?? fallback?.stageCount ?? 0,
      highPointM:
          (data['maxAltitudeM'] as num?)?.toDouble() ??
          fallback?.highPointM ??
          0,
      startName:
          data['startName'] as String? ??
          fallback?.startName ??
          data['startStageName'] as String? ??
          '',
      endName:
          data['endName'] as String? ??
          fallback?.endName ??
          data['endStageName'] as String? ??
          '',
      heroAsset: fallback?.heroAsset,
      elevationUpM:
          (data['elevationUpM'] as num?)?.toDouble() ?? fallback?.elevationUpM,
      elevationDownM:
          (data['elevationDownM'] as num?)?.toDouble() ??
          fallback?.elevationDownM,
    );
  }
  final order = [for (final trail in availableTrails) trail.id];
  return trails.values.toList()..sort((a, b) {
    final left = order.indexOf(a.id);
    final right = order.indexOf(b.id);
    if (left != right) {
      return (left < 0 ? order.length : left).compareTo(
        right < 0 ? order.length : right,
      );
    }
    return a.name.compareTo(b.name);
  });
}
