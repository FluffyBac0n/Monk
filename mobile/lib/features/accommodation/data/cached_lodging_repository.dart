import '../domain/lodging.dart';
import 'lodging_repository.dart';

/// Bounded, short-lived cache shared by stage lists and the full-trail map.
/// Failures are never cached, and a new repository/provider resets all entries.
class CachedLodgingRepository implements LodgingRepository {
  CachedLodgingRepository(
    this.source, {
    this.maxEntries = 64,
    this.ttl = const Duration(minutes: 5),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final LodgingRepository source;
  final int maxEntries;
  final Duration ttl;
  final DateTime Function() _clock;
  final _cache =
      <(String, String?), ({DateTime expires, List<Lodging> items})>{};
  final _generations = <String, int>{};
  final _pending = <(String, String?), Future<List<Lodging>>>{};

  void invalidate(String trailId, {String? stageId}) {
    // An older in-flight query must not repopulate an explicitly refreshed cache.
    _generations[trailId] = (_generations[trailId] ?? 0) + 1;
    _pending.removeWhere((key, _) => key.$1 == trailId);
    // A stage refresh also invalidates a full-trail snapshot containing it.
    _cache.remove((trailId, null));
    if (stageId == null) {
      _cache.removeWhere((key, _) => key.$1 == trailId);
    } else {
      _cache.remove((trailId, stageId));
    }
  }

  List<Lodging>? _read((String, String?) key) {
    final entry = _cache.remove(key);
    if (entry == null || !_clock().isBefore(entry.expires)) return null;
    _cache[key] = entry;
    return entry.items;
  }

  Future<List<Lodging>> _load(
    (String, String?) key,
    Future<List<Lodging>> Function() load,
  ) {
    final cached = _read(key);
    if (cached != null) return Future.value(cached);
    final pending = _pending[key];
    if (pending != null) return pending;
    final generation = _generations[key.$1] ?? 0;
    late final Future<List<Lodging>> work;
    work = Future.sync(load)
        .then((result) {
          final items = List<Lodging>.unmodifiable(result);
          if (generation == (_generations[key.$1] ?? 0)) {
            _cache.removeWhere((_, entry) => !_clock().isBefore(entry.expires));
            if (maxEntries > 0) {
              while (_cache.length >= maxEntries) {
                _cache.remove(_cache.keys.first);
              }
              _cache[key] = (expires: _clock().add(ttl), items: items);
            }
          }
          return items;
        })
        .whenComplete(() {
          if (identical(_pending[key], work)) _pending.remove(key);
        });
    _pending[key] = work;
    return work;
  }

  @override
  Future<List<Lodging>> loadForTrail({required String trailId}) =>
      _load((trailId, null), () => source.loadForTrail(trailId: trailId));

  @override
  Future<List<Lodging>> loadForStage({
    required String trailId,
    required String stageId,
  }) {
    final all = _read((trailId, null));
    if (all != null) {
      return Future.value(
        List<Lodging>.unmodifiable(
          all.where((item) => item.stageId == stageId),
        ),
      );
    }
    return _load((
      trailId,
      stageId,
    ), () => source.loadForStage(trailId: trailId, stageId: stageId));
  }
}
