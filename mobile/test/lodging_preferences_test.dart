import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:eurotrex/core/database/app_database.dart';
import 'package:eurotrex/core/database/database_provider.dart';
import 'package:eurotrex/features/accommodation/domain/accommodation_filters.dart';
import 'package:eurotrex/features/accommodation/domain/lodging.dart';
import 'package:eurotrex/features/accommodation/domain/lodging_sort.dart';
import 'package:eurotrex/features/accommodation/presentation/lodging_preferences.dart';

class PreferencesDatabase extends AppDatabase {
  final settings = <String, String>{};
  Completer<void>? reading;
  bool failWrite = false;
  @override
  Future<Map<String, String>> readSettings() async {
    await reading?.future;
    return Map.of(settings);
  }

  @override
  Future<void> writeSetting(String key, String value) async {
    if (failWrite) throw StateError('disk full');
    settings[key] = value;
  }
}

void main() {
  test(
    'preferences persist per trail and list position per stage; reset keeps bookmarks',
    () async {
      final database = PreferencesDatabase();
      var container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
      );
      var controller = container.read(lodgingPreferencesProvider.notifier);
      await controller.toggleSaved('cyprus-e4', 'hotel');
      await controller.setFilters(
        'cyprus-e4',
        const AccommodationFilters(
          savedOnly: true,
          maximumDistanceKm: 2,
          priceRangeEur: RangeValues(20, 100),
          types: {'hotel'},
        ),
      );
      await controller.setSort('cyprus-e4', LodgingSort.priceLowToHigh);
      await controller.rememberOffset('cyprus-e4', 'stage-a', 450);
      await controller.rememberOffset('cyprus-e4', 'stage-b', 120);
      container.dispose();
      container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
      );
      addTearDown(container.dispose);
      controller = container.read(lodgingPreferencesProvider.notifier);
      await controller.ready;
      final saved = container
          .read(lodgingPreferencesProvider)
          .forTrail('cyprus-e4');
      expect(saved.filters.savedOnly, true);
      expect(saved.filters.priceRangeEur, const RangeValues(20, 100));
      expect(saved.sort, LodgingSort.priceLowToHigh);
      expect(saved.offsets, {'stage-a': 450, 'stage-b': 120});
      expect(
        container.read(lodgingPreferencesProvider).forTrail('other').savedIds,
        isEmpty,
      );
      await controller.resetBrowsing('cyprus-e4');
      final reset = container
          .read(lodgingPreferencesProvider)
          .forTrail('cyprus-e4');
      expect(reset.savedIds, {'hotel'});
      expect(reset.filters.isActive, false);
      expect(reset.offsets, isEmpty);
      expect(reset.sort, LodgingSort.nearestTrail);
    },
  );

  test(
    'startup changes merge with stored bookmarks and ordered writes keep latest choices',
    () async {
      final database = PreferencesDatabase()..reading = Completer<void>();
      database.settings[LodgingPreferencesController.storageKey] = jsonEncode({
        'cyprus-e4': const TrailLodgingPreferences(savedIds: {'old'}).toJson(),
        'other': const TrailLodgingPreferences(savedIds: {'separate'}).toJson(),
      });
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
      );
      addTearDown(container.dispose);
      final controller = container.read(lodgingPreferencesProvider.notifier);
      final first = controller.toggleSaved('cyprus-e4', 'new');
      final second = controller.setSort(
        'cyprus-e4',
        LodgingSort.priceHighToLow,
      );
      database.reading!.complete();
      expect(await first, true);
      expect(await second, true);
      expect(
        container
            .read(lodgingPreferencesProvider)
            .forTrail('cyprus-e4')
            .savedIds,
        {'old', 'new'},
      );
      final stored = jsonDecode(
        database.settings[LodgingPreferencesController.storageKey]!,
      );
      expect(stored['other']['saved'], ['separate']);
      expect(stored['cyprus-e4']['sort'], LodgingSort.priceHighToLow.name);
      database.failWrite = true;
      expect(await controller.toggleSaved('cyprus-e4', 'new'), false);
      expect(
        container
            .read(lodgingPreferencesProvider)
            .forTrail('cyprus-e4')
            .savedIds,
        {'old'},
      );
    },
  );

  test(
    'saved, distance, price, type and booking filters combine before sorting',
    () {
      const choices = TrailLodgingPreferences(
        savedIds: {
          'match',
          'expensive',
          'far',
          'offline',
          'other-type',
          'unknown',
        },
        filters: AccommodationFilters(
          savedOnly: true,
          bookableOnlineOnly: true,
          maximumDistanceKm: 2,
          priceRangeEur: RangeValues(20, 100),
          types: {'hotel'},
        ),
        sort: LodgingSort.priceLowToHigh,
      );
      final items = [
        for (final id in [
          'match',
          'unsaved',
          'expensive',
          'far',
          'offline',
          'other-type',
          'unknown',
        ])
          Lodging(
            id: id,
            type: id == 'other-type' ? 'Camping' : 'Hotel',
            priceMinEur: id == 'unknown'
                ? null
                : id == 'expensive'
                ? 200
                : 50,
            distanceFromTrailKm: id == 'far' ? 5 : 1,
            website: id == 'offline'
                ? null
                : 'https://booking.example.com/stay',
          ),
      ];
      expect(choices.matching(items).map((l) => l.id), ['match']);
    },
  );
}
