/// Munter adjusted-distance estimate using the user's daily walking speed.
/// Descent adds effort only when total descent / distance is strictly > 15%.
/// The final estimate (not its individual components) rounds to five minutes.
Duration estimateMunterWalkingTime({
  required double distanceKm,
  required double ascentM,
  required double descentM,
  double speedKmh = 4,
}) {
  for (final entry in {
    'distanceKm': distanceKm,
    'ascentM': ascentM,
    'descentM': descentM,
  }.entries) {
    if (!entry.value.isFinite || entry.value < 0) {
      throw ArgumentError.value(
        entry.value,
        entry.key,
        'must be finite and ≥ 0',
      );
    }
  }
  if (!speedKmh.isFinite || speedKmh <= 0) {
    throw ArgumentError.value(speedKmh, 'speedKmh', 'must be finite and > 0');
  }
  // Compare without division, so zero distance never produces NaN/infinity.
  final steepDescent = descentM > distanceKm * 150;
  final adjustedDistanceKm =
      distanceKm + ascentM / 100 + (steepDescent ? descentM / 200 : 0);
  return Duration(
    minutes: (adjustedDistanceKm / speedKmh * 60 / 5).round() * 5,
  );
}
