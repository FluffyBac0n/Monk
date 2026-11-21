import 'lodging.dart';

enum LodgingSort { nearestTrail, priceLowToHigh, priceHighToLow }

/// Price ordering uses the advertised starting price, falling back to the
/// available upper price when no starting price is supplied. Unknowns stay last.
List<Lodging> sortedLodgings(Iterable<Lodging> lodgings, LodgingSort sort) {
  double? valid(double? value) =>
      value != null && value.isFinite && value >= 0 ? value : null;
  double? value(Lodging lodging) => sort == LodgingSort.nearestTrail
      ? valid(lodging.distanceFromTrailKm)
      : valid(lodging.priceMinEur) ?? valid(lodging.priceMaxEur);
  return lodgings.toList()..sort((a, b) {
    final av = value(a);
    final bv = value(b);
    if (av == null && bv != null) return 1;
    if (av != null && bv == null) return -1;
    if (av != null && bv != null) {
      final order = sort == LodgingSort.priceHighToLow
          ? bv.compareTo(av)
          : av.compareTo(bv);
      if (order != 0) return order;
    }
    final nameOrder = (a.name ?? '').toLowerCase().compareTo(
      (b.name ?? '').toLowerCase(),
    );
    return nameOrder != 0 ? nameOrder : a.id.compareTo(b.id);
  });
}
