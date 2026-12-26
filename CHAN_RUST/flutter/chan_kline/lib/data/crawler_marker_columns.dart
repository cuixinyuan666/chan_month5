/// 主图爬虫标记共享的槽位列布局（2026-12-18，百度四类 + 东财两类）。
///
/// 百度价位 / 龙虎榜 / 目标价 / 技术事件四类标记原先各自按整条槽宽分列，
/// 单个标记都落在槽位中心 0.5：同一根 K 同时勾选多类时会叠在一起。
/// 现改为按「该根 K 上出现的标记总数」把所有标记排成等宽列：
/// - 每类分到 `该类标记数 / 总数` 的槽宽区间；
/// - 类内仍由各自 layout 的 centerFraction 在区间内排布；
/// - 只开一类时占满整槽，与旧行为完全一致（区间 0..1）。
enum CrawlerMarkerFamily {
  baiduLevels,
  billboard,
  baiduTargets,
  baiduEvents,
  eastmoneyPrices,
  eastmoneyEvents,
}

/// 某一类在槽位内的横向区间（比例 0..1）。
class CrawlerMarkerSpan {
  final double start;
  final double width;
  const CrawlerMarkerSpan(this.start, this.width);

  double get end => start + width;
  double get center => start + width / 2;
}

/// 每根 K 的各标记类区间表；未登记的 (barIdx, family) 回退整槽 0..1。
class CrawlerMarkerColumns {
  final Map<int, Map<CrawlerMarkerFamily, CrawlerMarkerSpan>> _byBar;
  const CrawlerMarkerColumns(this._byBar);

  static const CrawlerMarkerColumns empty = CrawlerMarkerColumns({});

  CrawlerMarkerSpan spanOf(int barIdx, CrawlerMarkerFamily family) =>
      _byBar[barIdx]?[family] ?? const CrawlerMarkerSpan(0, 1);
}

/// 按每根 K 各类标记数量构建共享列布局。数量 <= 0 的类不参与该根分配。
CrawlerMarkerColumns buildCrawlerMarkerColumns({
  Map<int, int> baiduLevels = const {},
  Map<int, int> billboard = const {},
  Map<int, int> baiduTargets = const {},
  Map<int, int> baiduEvents = const {},
  Map<int, int> eastmoneyPrices = const {},
  Map<int, int> eastmoneyEvents = const {},
}) {
  final barIdxs = <int>{
    ...baiduLevels.keys,
    ...billboard.keys,
    ...baiduTargets.keys,
    ...baiduEvents.keys,
    ...eastmoneyPrices.keys,
    ...eastmoneyEvents.keys,
  };
  if (barIdxs.isEmpty) return CrawlerMarkerColumns.empty;
  final byBar = <int, Map<CrawlerMarkerFamily, CrawlerMarkerSpan>>{};
  for (final barIdx in barIdxs) {
    final entries = <(CrawlerMarkerFamily, int)>[
      (CrawlerMarkerFamily.baiduLevels, baiduLevels[barIdx] ?? 0),
      (CrawlerMarkerFamily.billboard, billboard[barIdx] ?? 0),
      (CrawlerMarkerFamily.baiduTargets, baiduTargets[barIdx] ?? 0),
      (CrawlerMarkerFamily.baiduEvents, baiduEvents[barIdx] ?? 0),
      (CrawlerMarkerFamily.eastmoneyPrices, eastmoneyPrices[barIdx] ?? 0),
      (CrawlerMarkerFamily.eastmoneyEvents, eastmoneyEvents[barIdx] ?? 0),
    ].where((e) => e.$2 > 0).toList();
    if (entries.isEmpty) continue;
    final total = entries.fold<int>(0, (s, e) => s + e.$2);
    var acc = 0;
    final spans = <CrawlerMarkerFamily, CrawlerMarkerSpan>{};
    for (final (family, count) in entries) {
      spans[family] = CrawlerMarkerSpan(
        acc / total,
        count / total,
      );
      acc += count;
    }
    byBar[barIdx] = spans;
  }
  return CrawlerMarkerColumns(byBar);
}