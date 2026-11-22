import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/theme/eurotrex_palette.dart';
import '../../trails/presentation/selected_trail.dart';
import 'lodging_preferences.dart';

class LodgingBookmarkButton extends ConsumerWidget {
  const LodgingBookmarkButton({
    required this.lodgingId,
    this.color,
    this.compact = false,
    super.key,
  });
  final String lodgingId;
  final Color? color;
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trail = ref.watch(selectedTrailIdProvider);
    final saved = ref.watch(
      lodgingPreferencesProvider.select(
        (p) => p.forTrail(trail).savedIds.contains(lodgingId),
      ),
    );
    final iconSize = compact
        ? MediaQuery.textScalerOf(
                context,
              ).scale(Theme.of(context).textTheme.titleMedium?.fontSize ?? 16) *
              1.05
        : 22.0;
    return IconButton(
      key: ValueKey('save-lodging-$lodgingId'),
      tooltip: context.l10n.t(saved ? 'Remove from saved' : 'Save lodging'),
      isSelected: saved,
      padding: compact ? EdgeInsets.zero : null,
      alignment: compact ? Alignment.topCenter : Alignment.center,
      style: compact
          ? const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap)
          : null,
      constraints: compact
          ? const BoxConstraints(minWidth: 44, minHeight: 44)
          : null,
      color: color ?? EurotrexPalette.blue,
      iconSize: iconSize,
      icon: const Icon(Icons.bookmark_border_rounded),
      selectedIcon: const Icon(Icons.bookmark_rounded),
      onPressed: () async {
        final persisted = await ref
            .read(lodgingPreferencesProvider.notifier)
            .toggleSaved(trail, lodgingId);
        if (!persisted && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                context.l10n.t(
                  'Could not save your preferences on this device.',
                ),
              ),
            ),
          );
        }
      },
    );
  }
}
