/// A single-entry cache for immutable source snapshots and scalar parameters.
/// Keeping only the last key bounds memory when trails or filters change.
class LastValueCache<K, V> {
  K? _key;
  V? _value;
  bool _hasValue = false;

  V get(K key, V Function() create) {
    if (_hasValue && key == _key) return _value as V;
    final value = create();
    _key = key;
    _value = value;
    _hasValue = true;
    return value;
  }
}
