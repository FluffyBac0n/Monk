import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/settings/app_settings_controller.dart';
import '../../../core/settings/measurement_formatter.dart';
import '../../trails/presentation/selected_trail.dart';
import '../domain/accommodation_filters.dart';
import '../domain/lodging.dart';
import 'accommodation_filter_sheet.dart';
import 'lodging_preferences.dart';

class LodgingMapFilterChip extends ConsumerWidget {
  const LodgingMapFilterChip({required this.lodgings, super.key});
  final List<Lodging> lodgings;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trail = ref.watch(selectedTrailIdProvider);
    final preferences = ref.watch(lodgingPreferencesProvider).forTrail(trail);
    if (!preferences.filters.isActive) return const SizedBox.shrink();
    final count = preferences
        .matching(lodgings)
        .where((l) => l.location != null)
        .length;
    return InputChip(
      key: const ValueKey('map-lodging-filter-chip'),
      backgroundColor: const Color(0xFFF2C94C),
      avatar: const Icon(Icons.filter_alt_outlined, size: 18),
      label: Text(
        '${context.l10n.t('Filtered stays')} · $count',
        overflow: TextOverflow.ellipsis,
      ),
      deleteIcon: const Icon(Icons.close_rounded, size: 18),
      deleteButtonTooltipMessage: context.l10n.t('Clear filters'),
      onDeleted: () => ref
          .read(lodgingPreferencesProvider.notifier)
          .setFilters(trail, const AccommodationFilters()),
      onPressed: () async {
        final selected = await showAccommodationFilters(
          context,
          filters: preferences.filters,
          lodgings: lodgings,
          includeDistance: true,
          formatter: MeasurementFormatter(
            ref.read(appSettingsProvider).measurementSystem,
          ),
        );
        if (selected != null && context.mounted) {
          await ref
              .read(lodgingPreferencesProvider.notifier)
              .setFilters(trail, selected);
        }
      },
    );
  }
}
