import 'dart:collection';

import 'kline_combine_bundle.dart';

/// 十字线历史 as-of 结构的最近使用缓存。
///
/// 只缓存已经由 Rust 会话精确算出的 `KlineCombineBundle`，不派生、不截断，
/// 命中时直接复用同一份结果；超出容量按最久未使用淘汰，换数据/重开会话时整体清空。
class AsOfBundleCache {
  AsOfBundleCache({this.capacity = 32})
      : assert(capacity > 0, 'capacity must be positive');

  final int capacity;
  final LinkedHashMap<int, KlineCombineBundle> _entries =
      LinkedHashMap<int, KlineCombineBundle>();

  int get length => _entries.length;

  KlineCombineBundle? get(int asOfIdx) {
    final hit = _entries.remove(asOfIdx);
    if (hit == null) return null;
    _entries[asOfIdx] = hit;
    return hit;
  }

  void put(int asOfIdx, KlineCombineBundle bundle) {
    _entries.remove(asOfIdx);
    _entries[asOfIdx] = bundle;
    while (_entries.length > capacity) {
      _entries.remove(_entries.keys.first);
    }
  }

  void clear() => _entries.clear();
}