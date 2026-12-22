import '../models/kline_bar.dart';
import 'kline_cache_store.dart';

/// 把同起点的缓存前缀与增量补拉的尾部合并成一次请求的完整 K 线序列。
///
/// - 时间戳相同的数据以尾部（新拉取）为准，覆盖可能修订的边界交易日；
/// - 结果按时间升序并重排 idx；
/// - 日线及以上按自然日过滤请求区间，分钟/小时/分笔按精确时间过滤。
List<KlineBar> mergeCachePrefixWithTail(
  List<KlineBar> prefix,
  List<KlineBar> tail,
  String requestedBegin,
  String requestedEnd,
  String period,
) {
  final byTime = <int, KlineBar>{};
  for (final b in prefix) {
    byTime[b.timeMs] = b;
  }
  for (final b in tail) {
    byTime[b.timeMs] = b;
  }
  final sorted = byTime.values.toList()
    ..sort((a, b) => a.timeMs.compareTo(b.timeMs));
  final reqB = KlineCacheStore.parseTimeMs(requestedBegin);
  final reqE = KlineCacheStore.parseTimeMs(requestedEnd);
  final intraday = period == 'tick' || RegExp(r'^\d+(m|h)$').hasMatch(period);
  final out = <KlineBar>[];
  for (final b in sorted) {
    final t = DateTime.fromMillisecondsSinceEpoch(b.timeMs);
    final bool keep;
    if (reqB == null || reqE == null) {
      keep = true;
    } else if (intraday) {
      keep = !t.isBefore(reqB) && !t.isAfter(reqE);
    } else {
      final d = DateTime(t.year, t.month, t.day);
      keep =
          !d.isBefore(DateTime(reqB.year, reqB.month, reqB.day)) &&
          !d.isAfter(DateTime(reqE.year, reqE.month, reqE.day));
    }
    if (!keep) continue;
    out.add(
      KlineBar(
        idx: out.length,
        timeMs: b.timeMs,
        timeText: b.timeText,
        open: b.open,
        high: b.high,
        low: b.low,
        close: b.close,
        volume: b.volume,
        amount: b.amount,
        metrics: b.metrics,
      ),
    );
  }
  return out;
}
