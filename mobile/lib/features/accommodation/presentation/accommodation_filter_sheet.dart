import 'package:flutter/material.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/settings/measurement_formatter.dart';
import '../../../core/theme/eurotrex_palette.dart';
import '../../../core/theme/eurotrex_switch.dart';
import '../domain/accommodation_filters.dart';
import '../domain/lodging.dart';
import 'lodging_type_icon.dart';

const _sand = Color(0xFFF4F2EC);
const _distanceFilterOptionsKm = <double>[0.5, 1, 2, 5];

Future<AccommodationFilters?> showAccommodationFilters(
  BuildContext context, {
  required AccommodationFilters filters,
  required List<Lodging> lodgings,
  bool includeDistance = false,
  MeasurementFormatter? formatter,
}) => showModalBottomSheet<AccommodationFilters>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: _sand,
  builder: (_) => _AccommodationFilterSheet(
    initialFilters: filters,
    availableTypes: _availableLodgingTypes(lodgings),
    availablePriceRange: _availableLodgingPriceRange(lodgings),
    includeDistance: includeDistance,
    formatter: formatter,
  ),
);
Future<AccommodationFilters?> showAccommodationDistanceFilter(
  BuildContext context, {
  required AccommodationFilters filters,
  required MeasurementFormatter formatter,
}) => showModalBottomSheet<AccommodationFilters>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: _sand,
  builder: (_) => _AccommodationDistanceFilterSheet(
    initialFilters: filters,
    formatter: formatter,
  ),
);

class _AccommodationFilterSheet extends StatefulWidget {
  const _AccommodationFilterSheet({
    required this.initialFilters,
    required this.availableTypes,
    required this.availablePriceRange,
    this.includeDistance = false,
    this.formatter,
  });

  final AccommodationFilters initialFilters;
  final List<String> availableTypes;
  final RangeValues? availablePriceRange;
  final bool includeDistance;
  final MeasurementFormatter? formatter;

  @override
  State<_AccommodationFilterSheet> createState() =>
      _AccommodationFilterSheetState();
}

class _AccommodationFilterSheetState extends State<_AccommodationFilterSheet> {
  late bool savedOnly = widget.initialFilters.savedOnly;
  late bool bookableOnlineOnly = widget.initialFilters.bookableOnlineOnly;
  late double? maximumDistanceKm = widget.initialFilters.maximumDistanceKm;
  late RangeValues? priceRangeEur = widget.initialFilters.priceRangeEur;
  late Set<String> selectedTypes = {...widget.initialFilters.types};

  AccommodationFilters get selection => AccommodationFilters(
    savedOnly: savedOnly,
    bookableOnlineOnly: bookableOnlineOnly,
    maximumDistanceKm: maximumDistanceKm,
    priceRangeEur: priceRangeEur,
    types: Set.unmodifiable(selectedTypes),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final availablePriceRange = widget.availablePriceRange;
    final displayedPriceRange = _clampPriceRange(
      priceRangeEur ?? availablePriceRange,
      availablePriceRange,
    );
    return Theme(
      data: EurotrexPalette.controlsTheme(Theme.of(context)),
      child: SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('accommodation-filter-sheet'),
          padding: EdgeInsets.fromLTRB(
            20,
            4,
            20,
            20 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _AccommodationFilterPanel(
                icon: Icons.bookmark_border_rounded,
                title: l10n.t('Saved only'),
                trailing: EurotrexSwitch(
                  key: const ValueKey('accommodation-saved-filter'),
                  value: savedOnly,
                  onChanged: (value) => setState(() => savedOnly = value),
                ),
              ),
              const SizedBox(height: 12),
              if (widget.includeDistance) ...[
                _AccommodationFilterPanel(
                  icon: Icons.gps_fixed_rounded,
                  title: l10n.t('Maximum distance from trail'),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: Text(l10n.t('Any distance')),
                        selected: maximumDistanceKm == null,
                        onSelected: (_) =>
                            setState(() => maximumDistanceKm = null),
                      ),
                      for (final distance in _distanceFilterOptionsKm)
                        ChoiceChip(
                          label: Text(widget.formatter!.distance(distance)),
                          selected: maximumDistanceKm == distance,
                          onSelected: (_) =>
                              setState(() => maximumDistanceKm = distance),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              _AccommodationFilterPanel(
                key: const ValueKey('accommodation-bookable-panel'),
                icon: Icons.language_rounded,
                title: l10n.t('Bookable online'),
                trailing: EurotrexSwitch(
                  key: const ValueKey('accommodation-bookable-filter'),
                  value: bookableOnlineOnly,
                  onChanged: (value) =>
                      setState(() => bookableOnlineOnly = value),
                ),
              ),
              if (availablePriceRange != null &&
                  displayedPriceRange != null) ...[
                const SizedBox(height: 12),
                _AccommodationFilterPanel(
                  key: const ValueKey('accommodation-price-panel'),
                  icon: Icons.euro_rounded,
                  title: l10n.t('Price range'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          ChoiceChip(
                            key: const ValueKey('accommodation-price-any'),
                            label: Text(l10n.t('Any price')),
                            selected: priceRangeEur == null,
                            onSelected: (_) =>
                                setState(() => priceRangeEur = null),
                          ),
                          const Spacer(),
                          Text(
                            priceRangeEur == null
                                ? l10n.t('Any price')
                                : _formatEuro(
                                    displayedPriceRange.start,
                                    displayedPriceRange.end,
                                    l10n,
                                  ),
                            key: const ValueKey(
                              'accommodation-price-selection',
                            ),
                            style: const TextStyle(
                              color: EurotrexPalette.navy,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      RangeSlider(
                        key: const ValueKey('accommodation-price-range'),
                        values: displayedPriceRange,
                        min: availablePriceRange.start,
                        max: availablePriceRange.end,
                        divisions: _priceRangeDivisions(availablePriceRange),
                        labels: RangeLabels(
                          _formatEuro(displayedPriceRange.start, null, l10n),
                          _formatEuro(displayedPriceRange.end, null, l10n),
                        ),
                        onChanged: (values) =>
                            setState(() => priceRangeEur = values),
                      ),
                    ],
                  ),
                ),
              ],
              if (widget.availableTypes.isNotEmpty) ...[
                const SizedBox(height: 12),
                _AccommodationFilterPanel(
                  key: const ValueKey('accommodation-types-panel'),
                  icon: Icons.category_outlined,
                  title: l10n.t('Accommodation type'),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final type in widget.availableTypes)
                        FilterChip(
                          key: ValueKey(
                            'accommodation-type-${_filterKey(type)}',
                          ),
                          avatar: LodgingTypeIcon(
                            type: type,
                            color: lodgingMakiMarkerColor(type),
                            size: 18,
                          ),
                          label: Text(l10n.t(type)),
                          selected: selectedTypes.contains(type.toLowerCase()),
                          onSelected: (selected) => setState(() {
                            final normalizedType = type.toLowerCase();
                            if (selected) {
                              selectedTypes.add(normalizedType);
                            } else {
                              selectedTypes.remove(normalizedType);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('accommodation-filter-clear'),
                      onPressed: () => Navigator.of(context).pop(
                        AccommodationFilters(
                          maximumDistanceKm: widget.includeDistance
                              ? null
                              : widget.initialFilters.maximumDistanceKm,
                        ),
                      ),
                      icon: const Icon(Icons.filter_alt_off_rounded, size: 18),
                      label: Text(l10n.t('Clear')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('accommodation-filter-apply'),
                      onPressed: () => Navigator.of(context).pop(selection),
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: Text(l10n.t('Apply')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccommodationDistanceFilterSheet extends StatefulWidget {
  const _AccommodationDistanceFilterSheet({
    required this.initialFilters,
    required this.formatter,
  });

  final AccommodationFilters initialFilters;
  final MeasurementFormatter formatter;

  @override
  State<_AccommodationDistanceFilterSheet> createState() =>
      _AccommodationDistanceFilterSheetState();
}

class _AccommodationDistanceFilterSheetState
    extends State<_AccommodationDistanceFilterSheet> {
  late double? maximumDistanceKm = widget.initialFilters.maximumDistanceKm;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Theme(
      data: EurotrexPalette.controlsTheme(Theme.of(context)),
      child: SafeArea(
        child: Padding(
          key: const ValueKey('accommodation-distance-filter-sheet'),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _AccommodationFilterPanel(
                key: const ValueKey('accommodation-distance-panel'),
                icon: Icons.gps_fixed_rounded,
                title: l10n.t('Maximum distance from trail'),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      key: const ValueKey('accommodation-distance-any'),
                      label: Text(l10n.t('Any distance')),
                      selected: maximumDistanceKm == null,
                      onSelected: (_) =>
                          setState(() => maximumDistanceKm = null),
                    ),
                    for (final distance in _distanceFilterOptionsKm)
                      ChoiceChip(
                        key: ValueKey('accommodation-distance-$distance'),
                        label: Text(widget.formatter.distance(distance)),
                        selected: maximumDistanceKm == distance,
                        onSelected: (_) =>
                            setState(() => maximumDistanceKm = distance),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('accommodation-distance-clear'),
                      onPressed: () => Navigator.of(context).pop(
                        AccommodationFilters(
                          savedOnly: widget.initialFilters.savedOnly,
                          bookableOnlineOnly:
                              widget.initialFilters.bookableOnlineOnly,
                          priceRangeEur: widget.initialFilters.priceRangeEur,
                          types: widget.initialFilters.types,
                        ),
                      ),
                      icon: const Icon(Icons.filter_alt_off_rounded, size: 18),
                      label: Text(l10n.t('Clear')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('accommodation-distance-apply'),
                      onPressed: () => Navigator.of(context).pop(
                        AccommodationFilters(
                          savedOnly: widget.initialFilters.savedOnly,
                          bookableOnlineOnly:
                              widget.initialFilters.bookableOnlineOnly,
                          maximumDistanceKm: maximumDistanceKm,
                          priceRangeEur: widget.initialFilters.priceRangeEur,
                          types: widget.initialFilters.types,
                        ),
                      ),
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: Text(l10n.t('Apply')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccommodationFilterPanel extends StatelessWidget {
  const _AccommodationFilterPanel({
    required this.icon,
    required this.title,
    this.child,
    this.trailing,
    super.key,
  });

  final IconData icon;
  final String title;
  final Widget? child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: EurotrexPalette.paleBlue),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: const BoxDecoration(
                  color: EurotrexPalette.paleBlue,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: EurotrexPalette.navy, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: EurotrexPalette.navy,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (trailing case final trailing?) ...[
                const SizedBox(width: 10),
                trailing,
              ],
            ],
          ),
          if (child case final child?) ...[const SizedBox(height: 12), child],
        ],
      ),
    );
  }
}

List<String> _availableLodgingTypes(Iterable<Lodging> lodgings) {
  final typesByNormalizedName = <String, String>{};
  for (final lodging in lodgings) {
    final type = lodging.type?.trim();
    if (type == null || type.isEmpty) continue;
    typesByNormalizedName.putIfAbsent(type.toLowerCase(), () => type);
  }
  final types = typesByNormalizedName.values.toList(growable: false);
  types.sort(
    (left, right) => left.toLowerCase().compareTo(right.toLowerCase()),
  );
  return types;
}

RangeValues? _availableLodgingPriceRange(Iterable<Lodging> lodgings) {
  double? minimum;
  double? maximum;
  for (final lodging in lodgings) {
    final low = lodging.priceMinEur ?? lodging.priceMaxEur;
    final high = lodging.priceMaxEur ?? lodging.priceMinEur;
    if (low == null || high == null || low < 0 || high < 0) continue;
    minimum = minimum == null || low < minimum ? low : minimum;
    maximum = maximum == null || high > maximum ? high : maximum;
  }
  if (minimum == null || maximum == null) return null;

  final roundedMinimum = (minimum / 10).floor() * 10.0;
  var roundedMaximum = (maximum / 10).ceil() * 10.0;
  if (roundedMaximum <= roundedMinimum) roundedMaximum = roundedMinimum + 10;
  return RangeValues(roundedMinimum, roundedMaximum);
}

RangeValues? _clampPriceRange(RangeValues? selected, RangeValues? available) {
  if (selected == null || available == null) return null;
  final start = selected.start.clamp(available.start, available.end).toDouble();
  final end = selected.end.clamp(available.start, available.end).toDouble();
  return start <= end ? RangeValues(start, end) : RangeValues(end, start);
}

int _priceRangeDivisions(RangeValues range) =>
    ((range.end - range.start) / 5).round().clamp(1, 100);

String _filterKey(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');

String _formatEuro(double minimum, double? maximum, AppLocalizations l10n) {
  final low = _formatNumber(minimum, l10n);
  final high = maximum == null ? null : _formatNumber(maximum, l10n);
  if (_usesPostfixedEuro(l10n.locale.languageCode)) {
    return '${high == null ? low : '$low–$high'}\u00a0€';
  }
  return high == null ? '€$low' : '€$low–€$high';
}

String _formatNumber(double value, AppLocalizations l10n) {
  final amount = value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2);
  return _usesPostfixedEuro(l10n.locale.languageCode)
      ? amount.replaceFirst('.', ',')
      : amount;
}

bool _usesPostfixedEuro(String languageCode) =>
    const {'de', 'es', 'it', 'fr'}.contains(languageCode);
