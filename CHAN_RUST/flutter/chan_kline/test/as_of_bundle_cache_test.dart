import 'package:flutter_test/flutter_test.dart';
import 'package:chan_kline/models/as_of_bundle_cache.dart';
import 'package:chan_kline/models/kline_combine_bundle.dart';

void main() {
  test('AsOfBundleCache 按键复用同一对象，超容量按最久未使用淘汰', () {
    final cache = AsOfBundleCache(capacity: 2);
    final a = KlineCombineBundle.empty();
    final b = KlineCombineBundle.empty();
    final c = KlineCombineBundle.empty();

    cache.put(1, a);
    cache.put(2, b);
    expect(cache.get(1), same(a)); // 1 变最近使用，2 成最旧
    cache.put(3, c);

    expect(cache.length, 2);
    expect(cache.get(2), isNull);
    expect(cache.get(1), same(a));
    expect(cache.get(3), same(c));

    cache.put(1, c); // 更新已有键不增加长度
    expect(cache.length, 2);
    expect(cache.get(1), same(c));

    cache.clear();
    expect(cache.length, 0);
    expect(cache.get(1), isNull);
  });
}