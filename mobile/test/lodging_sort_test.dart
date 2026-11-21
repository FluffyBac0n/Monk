import 'package:eurotrex/features/accommodation/domain/lodging.dart';
import 'package:eurotrex/features/accommodation/domain/lodging_sort.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const items = [
    Lodging(id: 'unknown', name: 'A'),
    Lodging(id: 'expensive', priceMinEur: 100, distanceFromTrailKm: 0),
    Lodging(id: 'free', priceMinEur: 0, distanceFromTrailKm: 2),
    Lodging(id: 'upper-only', priceMaxEur: 50, distanceFromTrailKm: .5),
  ];
  test('price sorting uses starting prices and keeps missing prices last', () {
    expect(sortedLodgings(items, LodgingSort.priceLowToHigh).map((e) => e.id), [
      'free',
      'upper-only',
      'expensive',
      'unknown',
    ]);
    expect(sortedLodgings(items, LodgingSort.priceHighToLow).map((e) => e.id), [
      'expensive',
      'upper-only',
      'free',
      'unknown',
    ]);
    expect(items.first.id, 'unknown'); // Never mutate provider data.
  });
  test('distance sorting includes zero and keeps missing distances last', () {
    expect(sortedLodgings(items, LodgingSort.nearestTrail).map((e) => e.id), [
      'expensive',
      'upper-only',
      'free',
      'unknown',
    ]);
  });
  test('equal values have deterministic name and ID ordering', () {
    const tied = [
      Lodging(id: 'z', name: 'Beta', priceMinEur: 20),
      Lodging(id: 'b', name: 'Alpha', priceMinEur: 20),
      Lodging(id: 'a', name: 'alpha', priceMinEur: 20),
      Lodging(id: 'invalid', priceMinEur: double.nan),
    ];
    expect(sortedLodgings(tied, LodgingSort.priceLowToHigh).map((e) => e.id), [
      'a',
      'b',
      'z',
      'invalid',
    ]);
  });
}
