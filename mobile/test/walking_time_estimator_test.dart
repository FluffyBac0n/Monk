import 'package:flutter_test/flutter_test.dart';
import 'package:eurotrex/features/stages/domain/walking_time_estimator.dart';

void main() {
  Duration estimate(
    double distance,
    double ascent,
    double descent, [
    double speed = 4,
  ]) => estimateMunterWalkingTime(
    distanceKm: distance,
    ascentM: ascent,
    descentM: descent,
    speedKmh: speed,
  );

  test('defaults to 4 km/h and adds 1 km per 100 m ascent', () {
    expect(estimate(10, 600, 0), const Duration(hours: 4));
    expect(estimate(10, 0, 0), const Duration(hours: 2, minutes: 30));
    expect(estimate(10, 600, 0, 8), const Duration(hours: 2));
  });
  test('descent penalty applies strictly above 15 percent', () {
    expect(estimate(10, 0, 1499), const Duration(minutes: 150));
    expect(estimate(10, 0, 1500), const Duration(minutes: 150));
    expect(estimate(10, 0, 1501), const Duration(minutes: 265));
    expect(estimate(10, 600, 2000), const Duration(minutes: 390));
  });
  test('rounds only the final total to the nearest five minutes', () {
    expect(estimate(1, 10, 0), const Duration(minutes: 15));
    expect(estimate(1, 20, 0), const Duration(minutes: 20));
    expect(estimate(1, 0, 0, 24 / 7), const Duration(minutes: 20));
    expect(estimate(0.01, 0, 0), Duration.zero);
  });
  test('zero distance is safe, including elevation-only input', () {
    expect(estimate(0, 0, 0), Duration.zero);
    expect(estimate(0, 100, 200), const Duration(minutes: 30));
  });
  test('reversing a steep route changes ascent and descent effort', () {
    expect(estimate(5, 100, 1000), const Duration(minutes: 165));
    expect(estimate(5, 1000, 100), const Duration(minutes: 225));
  });
  test('rejects invalid metrics and nonpositive or nonfinite speed', () {
    for (final value in [-1.0, double.nan, double.infinity]) {
      expect(() => estimate(value, 0, 0), throwsArgumentError);
      expect(() => estimate(1, value, 0), throwsArgumentError);
      expect(() => estimate(1, 0, value), throwsArgumentError);
      expect(() => estimate(1, 0, 0, value), throwsArgumentError);
    }
    expect(() => estimate(1, 0, 0, 0), throwsArgumentError);
  });
}
