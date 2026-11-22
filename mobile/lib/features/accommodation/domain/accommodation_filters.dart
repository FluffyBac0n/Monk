import 'package:flutter/material.dart';
import 'lodging.dart';

class AccommodationFilters {
  const AccommodationFilters({
    this.bookableOnlineOnly = false,
    this.savedOnly = false,
    this.maximumDistanceKm,
    this.priceRangeEur,
    this.types = const <String>{},
  });

  final bool bookableOnlineOnly;
  final bool savedOnly;
  final double? maximumDistanceKm;
  final RangeValues? priceRangeEur;
  final Set<String> types;

  int get regularActiveCount =>
      (bookableOnlineOnly ? 1 : 0) +
      (savedOnly ? 1 : 0) +
      (priceRangeEur == null ? 0 : 1) +
      types.length;

  Map<String, Object?> toJson() => {
    'bookable': bookableOnlineOnly,
    'saved': savedOnly,
    'distance': maximumDistanceKm,
    'price': priceRangeEur == null
        ? null
        : [priceRangeEur!.start, priceRangeEur!.end],
    'types': types.toList(),
  };
  factory AccommodationFilters.fromJson(Map<String, dynamic> json) {
    final price = json['price'] as List?;
    return AccommodationFilters(
      bookableOnlineOnly: json['bookable'] == true,
      savedOnly: json['saved'] == true,
      maximumDistanceKm: (json['distance'] as num?)?.toDouble(),
      priceRangeEur: price == null
          ? null
          : RangeValues(
              (price[0] as num).toDouble(),
              (price[1] as num).toDouble(),
            ),
      types: Set.unmodifiable((json['types'] as List? ?? []).cast<String>()),
    );
  }

  bool get isActive => regularActiveCount > 0 || maximumDistanceKm != null;

  bool matches(Lodging lodging, {Set<String> savedIds = const {}}) {
    if (savedOnly && !savedIds.contains(lodging.id)) return false;
    if (bookableOnlineOnly && lodging.bookingUri == null) return false;
    if (maximumDistanceKm case final maximumDistance?) {
      final distance = lodging.distanceFromTrailKm;
      if (distance == null || distance > maximumDistance) return false;
    }
    if (priceRangeEur case final selectedPriceRange?) {
      final priceMinimum = lodging.priceMinEur ?? lodging.priceMaxEur;
      final priceMaximum = lodging.priceMaxEur ?? lodging.priceMinEur;
      if (priceMinimum == null || priceMaximum == null) return false;
      if (priceMaximum < selectedPriceRange.start ||
          priceMinimum > selectedPriceRange.end) {
        return false;
      }
    }
    if (types.isNotEmpty) {
      final type = lodging.type?.trim().toLowerCase();
      if (type == null || !types.contains(type)) return false;
    }
    return true;
  }
}
