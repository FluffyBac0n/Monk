import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/database_provider.dart';
import '../domain/accommodation_filters.dart';
import '../domain/lodging.dart';
import '../domain/lodging_sort.dart';

class TrailLodgingPreferences {
  const TrailLodgingPreferences({
    this.filters = const AccommodationFilters(),
    this.sort = LodgingSort.nearestTrail,
    this.savedIds = const {},
    this.offsets = const {},
  });
  final AccommodationFilters filters;
  final LodgingSort sort;
  final Set<String> savedIds;
  final Map<String, double> offsets;

  List<Lodging> matching(Iterable<Lodging> items) => sortedLodgings(
    items.where((item) => filters.matches(item, savedIds: savedIds)),
    sort,
  );
  TrailLodgingPreferences copyWith({
    AccommodationFilters? filters,
    LodgingSort? sort,
    Set<String>? savedIds,
    Map<String, double>? offsets,
  }) => TrailLodgingPreferences(
    filters: filters ?? this.filters,
    sort: sort ?? this.sort,
    savedIds: savedIds ?? this.savedIds,
    offsets: offsets ?? this.offsets,
  );
  Map<String, Object?> toJson() => {
    'filters': filters.toJson(),
    'sort': sort.name,
    'saved': savedIds.toList(),
    'offsets': offsets,
  };
  factory TrailLodgingPreferences.fromJson(
    Map<String, dynamic> json,
  ) => TrailLodgingPreferences(
    filters: AccommodationFilters.fromJson(
      Map<String, dynamic>.from(json['filters'] ?? {}),
    ),
    sort:
        LodgingSort.values.where((s) => s.name == json['sort']).firstOrNull ??
        LodgingSort.nearestTrail,
    savedIds: Set.unmodifiable((json['saved'] as List? ?? []).cast<String>()),
    offsets: Map.unmodifiable({
      for (final entry in (json['offsets'] as Map? ?? {}).entries)
        if (entry.value is num &&
            (entry.value as num).isFinite &&
            entry.value >= 0)
          entry.key as String: (entry.value as num).toDouble(),
    }),
  );
}

class LodgingPreferences {
  const LodgingPreferences({this.trails = const {}, this.restored = false});
  final Map<String, TrailLodgingPreferences> trails;
  final bool restored;
  TrailLodgingPreferences forTrail(String id) =>
      trails[id] ?? const TrailLodgingPreferences();
  LodgingPreferences update(
    String id,
    TrailLodgingPreferences Function(TrailLodgingPreferences) change,
  ) => LodgingPreferences(
    trails: Map.unmodifiable({...trails, id: change(forTrail(id))}),
    restored: restored,
  );
}

final lodgingPreferencesProvider =
    NotifierProvider<LodgingPreferencesController, LodgingPreferences>(
      LodgingPreferencesController.new,
    );

/// Local preferences only. Updates made during startup are replayed over disk
/// data, and serialized writes prevent an older save replacing a newer choice.
class LodgingPreferencesController extends Notifier<LodgingPreferences> {
  static const storageKey = 'lodgingPreferences:v1';
  late Future<void> ready;
  Future<void> _writes = Future.value();
  final _earlyChanges = <LodgingPreferences Function(LodgingPreferences)>[];
  @override
  LodgingPreferences build() {
    ready = Future<void>(_restore);
    return const LodgingPreferences();
  }

  Future<void> _restore() async {
    final trails = <String, TrailLodgingPreferences>{};
    try {
      final settings = await ref.read(appDatabaseProvider).readSettings();
      final json = jsonDecode(settings[storageKey] ?? '{}') as Map;
      for (final entry in json.entries) {
        try {
          trails[entry.key as String] = TrailLodgingPreferences.fromJson(
            Map<String, dynamic>.from(entry.value),
          );
        } catch (_) {
          /* A malformed trail preference must not hide other saved choices. */
        }
      }
    } catch (_) {
      /* Keep in-memory preferences if local storage is unavailable. */
    }
    if (!ref.mounted) return;
    var restored = LodgingPreferences(trails: trails, restored: true);
    for (final change in _earlyChanges) {
      restored = change(restored);
    }
    _earlyChanges.clear();
    state = restored;
  }

  Future<bool> _change(
    String trail,
    TrailLodgingPreferences Function(TrailLodgingPreferences) change,
  ) {
    LodgingPreferences apply(LodgingPreferences s) => s.update(trail, change);
    if (!state.restored) _earlyChanges.add(apply);
    state = apply(state);
    final result = Completer<bool>();
    _writes = _writes.then((_) async {
      await ready;
      if (!ref.mounted) {
        result.complete(false);
        return;
      }
      try {
        final data = jsonEncode({
          for (final entry in state.trails.entries)
            entry.key: entry.value.toJson(),
        });
        await ref.read(appDatabaseProvider).writeSetting(storageKey, data);
        result.complete(true);
      } catch (_) {
        result.complete(false);
      }
    });
    return result.future;
  }

  Future<bool> setFilters(String trail, AccommodationFilters filters) =>
      _change(trail, (p) => p.copyWith(filters: filters, offsets: const {}));
  Future<bool> setSort(String trail, LodgingSort sort) =>
      _change(trail, (p) => p.copyWith(sort: sort, offsets: const {}));
  Future<bool> resetBrowsing(String trail) => _change(
    trail,
    (p) => p.copyWith(
      filters: const AccommodationFilters(),
      sort: LodgingSort.nearestTrail,
      offsets: const {},
    ),
  );
  Future<bool> toggleSaved(String trail, String id) => _change(trail, (p) {
    final saved = {...p.savedIds};
    if (!saved.add(id)) saved.remove(id);
    return p.copyWith(savedIds: Set.unmodifiable(saved));
  });
  Future<bool> rememberOffset(String trail, String stage, double offset) =>
      _change(
        trail,
        (p) => p.copyWith(
          offsets: Map.unmodifiable({...p.offsets, stage: offset}),
        ),
      );
}
