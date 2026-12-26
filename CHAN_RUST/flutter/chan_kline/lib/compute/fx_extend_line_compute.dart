import 'dart:math' as math;

import '../models/k0_confirm_signal.dart';
import '../models/kline_bar.dart';
import '../models/level_models.dart';
import 'chart_view_compute.dart';

/// K{n}三极平行线 / K{n}顶底对弦线：确认分型极点几何（纯 Flutter）。
///
/// 方案B全层同构：displayKn → K0=`k0Confirms`；Kn≥1 → `levels[level==displayKn].confirms`
/// 确认序滑动窗（三型3 / 四型4）；绘制默认只显最新窗，十字则显近邻窗；tip 同口径。

/// 分型极点（极点 K0 索引 + 价；confirmX=确认步）。
class FxPole {
  final int x;
  final double price;
  final String fx; // TOP / BOTTOM
  final int confirmX;

  const FxPole({
    required this.x,
    required this.price,
    required this.fx,
    required this.confirmX,
  });
}

/// 延伸射线：自 (x0,y0) 以 slope 向右；可选弦端 (x1,y1)。
class FxExtendRay {
  final double x0;
  final double y0;
  final double slope;
  /// triple / topPair / bottomPair
  final String kind;
  final double? x1;
  final double? y1;

  const FxExtendRay({
    required this.x0,
    required this.y0,
    required this.slope,
    required this.kind,
    this.x1,
    this.y1,
  });
}

/// 一个合格滑动窗（多条射线共享同一极点区间）。
class FxExtendGroup {
  final int poleMinX;
  final int poleMaxX;
  final int confirmMax;
  final List<FxExtendRay> rays;
  /// 归属标记（贴合线用父段 idx；其它指标默认 -1）：
  /// 绘制侧据此判断「相邻两柱是否同一段」，跨段不连线。
  final int tag;

  const FxExtendGroup({
    required this.poleMinX,
    required this.poleMaxX,
    required this.confirmMax,
    required this.rays,
    this.tag = -1,
  });

  int get midX => (poleMinX + poleMaxX) ~/ 2;

  /// 焦点到窗区间的距离（落在窗内=0）。
  int distTo(int focusX) {
    if (focusX < poleMinX) return poleMinX - focusX;
    if (focusX > poleMaxX) return focusX - poleMaxX;
    return 0;
  }
}

LevelBundle? _bundleAtLevel(List<LevelBundle> levels, int level) {
  for (final lv in levels) {
    if (lv.level == level) return lv;
  }
  return null;
}

/// 收集该显示层确认分型极点（按确认 x 升序；asOf 截断）。
List<FxPole> collectLevelFxPoles({
  required int displayKn,
  required List<KlineBar> bars,
  List<K0ConfirmSignal> k0Confirms = const [],
  List<LevelBundle> levels = const [],
  int? asOf,
}) {
  if (bars.isEmpty) return const [];
  final out = <FxPole>[];

  if (displayKn <= 0) {
    final ordered = [...k0Confirms]..sort((a, b) => a.x.compareTo(b.x));
    for (final c in ordered) {
      if (c.fx != 'TOP' && c.fx != 'BOTTOM') continue;
      if (asOf != null && c.x > asOf) continue;
      final poleIdx = resolvePoleBarIdx(
        bars: bars,
        fx: c.fx,
        fractalX1: c.fractalX1,
        fractalX2: c.fractalX2,
      );
      if (poleIdx == null) continue;
      final price = poleBarPrice(bars, poleIdx, c.fx);
      if (price == null) continue;
      out.add(FxPole(
        x: poleIdx,
        price: price,
        fx: c.fx,
        confirmX: c.x,
      ));
    }
  } else {
    // 方案B：Kn≥1 取 structure level==displayKn
    final lv = _bundleAtLevel(levels, displayKn);
    if (lv == null) return const [];
    final ordered = [...lv.confirms]..sort((a, b) => a.x.compareTo(b.x));
    for (final c in ordered) {
      if (c.fx != 'TOP' && c.fx != 'BOTTOM') continue;
      if (asOf != null && c.x > asOf) continue;
      final poleIdx = resolvePoleBarIdx(
        bars: bars,
        poleX: c.poleX,
        fx: c.fx,
        fractalX1: c.fractalX1,
        fractalX2: c.fractalX2,
      );
      if (poleIdx == null) continue;
      final price = poleBarPrice(bars, poleIdx, c.fx);
      if (price == null) continue;
      out.add(FxPole(
        x: poleIdx,
        price: price,
        fx: c.fx,
        confirmX: c.x,
      ));
    }
  }
  return out;
}

/// 对弦平移线：取 [poles] 前三极点须交替（T-B-T 或 B-T-B）；ab斜率平移到c点。
FxExtendRay? calcChordTranslatedRay(List<FxPole> poles) {
  if (poles.length < 3) return null;
  final win = poles.sublist(0, 3);
  // 必须交替：T-B-T 或 B-T-B
  if (win[0].fx == win[1].fx || win[1].fx == win[2].fx) return null;
  
  // a = win[0], b = win[1], c = win[2]
  final a = win[0];
  final b = win[1];
  final c = win[2];
  
  final dx = (b.x - a.x).toDouble();
  if (dx.abs() < 1) return null;
  final slope = (b.price - a.price) / dx;
  
  return FxExtendRay(
    x0: c.x.toDouble(),
    y0: c.price,
    slope: slope,
    kind: 'chordTranslated',
  );
}

/// 对弦平移线：滑动窗长 3 → 窗组列表（tag = 窗起点下标）。
List<FxExtendGroup> calcAllChordTranslatedGroups(List<FxPole> poles) {
  if (poles.length < 3) return const [];
  final out = <FxExtendGroup>[];
  for (var i = 0; i + 3 <= poles.length; i++) {
    final win = poles.sublist(i, i + 3);
    final r = calcChordTranslatedRay(win);
    if (r == null) continue;
    var lo = win.first.x;
    var hi = win.first.x;
    var cMax = win.first.confirmX;
    for (final p in win) {
      lo = math.min(lo, p.x);
      hi = math.max(hi, p.x);
      cMax = math.max(cMax, p.confirmX);
    }
    out.add(FxExtendGroup(
      poleMinX: lo,
      poleMaxX: hi,
      confirmMax: cMax,
      rays: [r],
      tag: i,
    ));
  }
  return out;
}

/// 三极平行：取 [poles] 前三极点须两同+一异；两同定斜率，过异型向右。
FxExtendRay? calcTripleParallelRay(List<FxPole> poles) {
  if (poles.length < 3) return null;
  final win = poles.sublist(0, 3);
  final tops = win.where((e) => e.fx == 'TOP').toList();
  final bottoms = win.where((e) => e.fx == 'BOTTOM').toList();
  List<FxPole> same;
  FxPole odd;
  if (tops.length == 2 && bottoms.length == 1) {
    same = tops;
    odd = bottoms.first;
  } else if (bottoms.length == 2 && tops.length == 1) {
    same = bottoms;
    odd = tops.first;
  } else {
    return null;
  }
  same.sort((a, b) => a.x.compareTo(b.x));
  final dx = (same[1].x - same[0].x).toDouble();
  if (dx.abs() < 1) return null;
  final slope = (same[1].price - same[0].price) / dx;
  return FxExtendRay(
    x0: odd.x.toDouble(),
    y0: odd.price,
    slope: slope,
    kind: 'triple',
  );
}

/// 三极平行：滑动窗长 3 → 窗组列表。
List<FxExtendGroup> calcAllTripleGroups(List<FxPole> poles) {
  if (poles.length < 3) return const [];
  final out = <FxExtendGroup>[];
  for (var i = 0; i + 3 <= poles.length; i++) {
    final win = poles.sublist(i, i + 3);
    final r = calcTripleParallelRay(win);
    if (r == null) continue;
    var lo = win.first.x;
    var hi = win.first.x;
    var cMax = win.first.confirmX;
    for (final p in win) {
      lo = math.min(lo, p.x);
      hi = math.max(hi, p.x);
      cMax = math.max(cMax, p.confirmX);
    }
    out.add(FxExtendGroup(
      poleMinX: lo,
      poleMaxX: hi,
      confirmMax: cMax,
      rays: [r],
    ));
  }
  return out;
}

List<FxExtendRay> calcAllTripleParallelRays(List<FxPole> poles) {
  return [
    for (final g in calcAllTripleGroups(poles)) ...g.rays,
  ];
}

/// 顶底对弦：取 [poles] 前四中两顶、两底。
List<FxExtendRay> calcQuadPairRays(List<FxPole> poles) {
  if (poles.length < 4) return const [];
  final win = poles.sublist(0, 4);
  final tops = win.where((e) => e.fx == 'TOP').toList()
    ..sort((a, b) => a.x.compareTo(b.x));
  final bottoms = win.where((e) => e.fx == 'BOTTOM').toList()
    ..sort((a, b) => a.x.compareTo(b.x));
  if (tops.length < 2 || bottoms.length < 2) return const [];

  FxExtendRay? pair(List<FxPole> two, String kind) {
    final a = two[0];
    final b = two[1];
    final dx = (b.x - a.x).toDouble();
    if (dx.abs() < 1) return null;
    final slope = (b.price - a.price) / dx;
    return FxExtendRay(
      x0: b.x.toDouble(),
      y0: b.price,
      slope: slope,
      kind: kind,
      x1: a.x.toDouble(),
      y1: a.price,
    );
  }

  final out = <FxExtendRay>[];
  final t = pair(tops.take(2).toList(), 'topPair');
  final b = pair(bottoms.take(2).toList(), 'bottomPair');
  if (t != null) out.add(t);
  if (b != null) out.add(b);
  return out;
}

/// 顶底对弦：滑动窗长 4 → 窗组列表（tag = 窗起点下标）。
List<FxExtendGroup> calcAllQuadGroups(List<FxPole> poles) {
  if (poles.length < 4) return const [];
  final out = <FxExtendGroup>[];
  for (var i = 0; i + 4 <= poles.length; i++) {
    final win = poles.sublist(i, i + 4);
    final rays = calcQuadPairRays(win);
    if (rays.isEmpty) continue;
    var lo = win.first.x;
    var hi = win.first.x;
    var cMax = win.first.confirmX;
    for (final p in win) {
      lo = math.min(lo, p.x);
      hi = math.max(hi, p.x);
      cMax = math.max(cMax, p.confirmX);
    }
    out.add(FxExtendGroup(
      poleMinX: lo,
      poleMaxX: hi,
      confirmMax: cMax,
      rays: rays,
      tag: i,
    ));
  }
  return out;
}

List<FxExtendRay> calcAllQuadPairRays(List<FxPole> poles) {
  return [
    for (final g in calcAllQuadGroups(poles)) ...g.rays,
  ];
}

/// 无焦点→最新一组；有焦点→落在窗内优先（多则取最新），否则取距焦点最近一组。
List<FxExtendGroup> selectFxExtendGroups(
  List<FxExtendGroup> groups, {
  int? focusX,
}) {
  if (groups.isEmpty) return const [];
  if (focusX == null) return [groups.last];

  FxExtendGroup? bestIn;
  for (final g in groups) {
    if (g.distTo(focusX) == 0) bestIn = g; // 同含则取更后（更新）
  }
  if (bestIn != null) return [bestIn];

  var best = groups.first;
  var bestD = best.distTo(focusX);
  for (var i = 1; i < groups.length; i++) {
    final g = groups[i];
    final d = g.distTo(focusX);
    if (d < bestD || (d == bestD && g.confirmMax >= best.confirmMax)) {
      best = g;
      bestD = d;
    }
  }
  return [best];
}

List<FxExtendRay> selectFxExtendRays(
  List<FxExtendGroup> groups, {
  int? focusX,
}) {
  return [
    for (final g in selectFxExtendGroups(groups, focusX: focusX)) ...g.rays,
  ];
}

/// 便捷：三型窗组。
List<FxExtendGroup> calcTripleGroupsForLevel({
  required int displayKn,
  required List<KlineBar> bars,
  List<K0ConfirmSignal> k0Confirms = const [],
  List<LevelBundle> levels = const [],
  int? asOf,
}) {
  return calcAllTripleGroups(
    collectLevelFxPoles(
      displayKn: displayKn,
      bars: bars,
      k0Confirms: k0Confirms,
      levels: levels,
      asOf: asOf,
    ),
  );
}

/// 便捷：四型窗组。
List<FxExtendGroup> calcQuadGroupsForLevel({
  required int displayKn,
  required List<KlineBar> bars,
  List<K0ConfirmSignal> k0Confirms = const [],
  List<LevelBundle> levels = const [],
  int? asOf,
}) {
  return calcAllQuadGroups(
    collectLevelFxPoles(
      displayKn: displayKn,
      bars: bars,
      k0Confirms: k0Confirms,
      levels: levels,
      asOf: asOf,
    ),
  );
}

/// 射线在 K0 柱 [atX] 上的外推价：y0 + slope*(atX-x0)。
double rayPriceAt(FxExtendRay ray, int atX) {
  return ray.y0 + ray.slope * (atX - ray.x0);
}

/// tip：三极平行延长线在 [atX] 的价格（近邻窗）；无则 null。
double? triplePriceReadout(
  List<FxExtendGroup> groups, {
  required int atX,
  int? focusX,
}) {
  final sel = selectFxExtendGroups(groups, focusX: focusX ?? atX);
  if (sel.isEmpty || sel.first.rays.isEmpty) return null;
  return rayPriceAt(sel.first.rays.first, atX);
}

/// 十字信息同源的三极平行线历史轨迹点（对齐 [bars] 下标）。
/// [groupId] 标识当步选中的三极窗组，相邻柱切窗时用于断开伪斜线。
class TripleTrajectoryPoint {
  final double price;
  final int groupId;

  const TripleTrajectoryPoint({
    required this.price,
    required this.groupId,
  });
}

/// 按 bar 下标计算与十字信息 `fx_triple_price_$displayKn` 完全同源的历史轨迹序列。
/// 返回列表长度等于 `bars.length`；无三极窗组或 `bar.idx > asOf` 时对应位为 `null`。
List<TripleTrajectoryPoint?> calcTripleTrajectorySeries({
  required int displayKn,
  required List<KlineBar> bars,
  List<K0ConfirmSignal> k0Confirms = const [],
  List<LevelBundle> levels = const [],
  int? asOf,
  int? windowStart,
  int? windowEnd,
}) {
  if (bars.isEmpty) return const [];
  final allPoles = collectLevelFxPoles(
    displayKn: displayKn,
    bars: bars,
    k0Confirms: k0Confirms,
    levels: levels,
    asOf: asOf,
  );
  if (allPoles.length < 3) {
    return List<TripleTrajectoryPoint?>.filled(bars.length, null);
  }

  final out = List<TripleTrajectoryPoint?>.filled(bars.length, null);
  var poleEnd = 0;
  var scannedWindows = 0;
  final groups = <FxExtendGroup>[];
  var maxPoleMaxX = -1;
  var bestAfterMaxIdx = -1;
  int? prevBarIdx;

  void resetState() {
    poleEnd = 0;
    scannedWindows = 0;
    groups.clear();
    maxPoleMaxX = -1;
    bestAfterMaxIdx = -1;
  }

  void appendWindow(int wStart) {
    final win = allPoles.sublist(wStart, wStart + 3);
    final r = calcTripleParallelRay(win);
    if (r == null) return;
    var lo = win.first.x;
    var hi = win.first.x;
    var cMax = win.first.confirmX;
    for (final p in win) {
      lo = math.min(lo, p.x);
      hi = math.max(hi, p.x);
      cMax = math.max(cMax, p.confirmX);
    }
    final g = FxExtendGroup(
      poleMinX: lo,
      poleMaxX: hi,
      confirmMax: cMax,
      rays: [r],
    );
    final idx = groups.length;
    groups.add(g);
    if (g.poleMaxX > maxPoleMaxX) maxPoleMaxX = g.poleMaxX;
    if (bestAfterMaxIdx < 0) {
      bestAfterMaxIdx = idx;
    } else {
      final prevBest = groups[bestAfterMaxIdx];
      if (g.poleMaxX > prevBest.poleMaxX ||
          (g.poleMaxX == prevBest.poleMaxX &&
              g.confirmMax >= prevBest.confirmMax)) {
        bestAfterMaxIdx = idx;
      }
    }
  }

  int selectIndexAt(int focusX) {
    if (focusX > maxPoleMaxX) return bestAfterMaxIdx;
    var bestInIdx = -1;
    for (var i = 0; i < groups.length; i++) {
      if (groups[i].distTo(focusX) == 0) bestInIdx = i;
    }
    if (bestInIdx >= 0) return bestInIdx;

    var bestIdx = 0;
    var bestD = groups[0].distTo(focusX);
    for (var i = 1; i < groups.length; i++) {
      final g = groups[i];
      final d = g.distTo(focusX);
      if (d < bestD ||
          (d == bestD && g.confirmMax >= groups[bestIdx].confirmMax)) {
        bestIdx = i;
        bestD = d;
      }
    }
    return bestIdx;
  }

  // 窗口化：直接把状态推进到窗口首根（poleEnd 计数 + 已扫窗组），再只算窗口内每柱
  var startIdx = 0;
  var endIdx = bars.length - 1;
  if (windowStart != null || windowEnd != null) {
    final lo = windowStart ?? bars.first.idx;
    final hi = windowEnd ?? bars.last.idx;
    while (startIdx < bars.length && bars[startIdx].idx < lo) {
      startIdx++;
    }
    endIdx = startIdx - 1;
    while (endIdx + 1 < bars.length && bars[endIdx + 1].idx <= hi) {
      endIdx++;
    }
    if (startIdx >= bars.length || startIdx > endIdx) return out;
    final xStart = bars[startIdx].idx;
    while (poleEnd < allPoles.length && allPoles[poleEnd].confirmX <= xStart) {
      poleEnd++;
    }
    while (scannedWindows + 3 <= poleEnd) {
      appendWindow(scannedWindows);
      scannedWindows++;
    }
    prevBarIdx = xStart;
  }

  for (var i = startIdx; i <= endIdx; i++) {
    final x = bars[i].idx;
    if (asOf != null && x > asOf) continue;
    if (prevBarIdx != null && x < prevBarIdx) {
      resetState();
    }
    prevBarIdx = x;

    while (poleEnd < allPoles.length && allPoles[poleEnd].confirmX <= x) {
      poleEnd++;
    }
    while (scannedWindows + 3 <= poleEnd) {
      appendWindow(scannedWindows);
      scannedWindows++;
    }
    if (groups.isEmpty) continue;

    final chosenIdx = selectIndexAt(x);
    final ray = groups[chosenIdx].rays.first;
    out[i] = TripleTrajectoryPoint(
      price: rayPriceAt(ray, x),
      groupId: chosenIdx,
    );
  }
  return out;
}

/// 逐柱滑窗选组（三极/对弦/对弦平移共用）：一次性扫窗，避免逐柱重算全部窗组。
/// 返回长度 = bars.length；`groupId` 为该柱实际选中的组下标（无组=-1）。
List<({FxExtendGroup? group, int groupId})> _calcFxSlidingSelectionSeries({
  required List<KlineBar> bars,
  required List<FxPole> allPoles,
  required int windowSize,
  required List<FxExtendRay> Function(List<FxPole>) buildRays,
  required bool assignWindowTag,
  int? asOf,
  int? windowStart,
  int? windowEnd,
}) {
  final out = List<({FxExtendGroup? group, int groupId})>.filled(
    bars.length,
    (group: null, groupId: -1),
  );
  if (bars.isEmpty || allPoles.length < windowSize) return out;

  final groups = <FxExtendGroup>[];
  var poleEnd = 0;
  var scannedWindows = 0;
  var maxPoleMaxX = -1;
  var bestAfterMaxIdx = -1;
  int? prevBarIdx;

  void resetState() {
    poleEnd = 0;
    scannedWindows = 0;
    groups.clear();
    maxPoleMaxX = -1;
    bestAfterMaxIdx = -1;
  }

  void appendWindow(int wStart) {
    final win = allPoles.sublist(wStart, wStart + windowSize);
    final rays = buildRays(win);
    if (rays.isEmpty) return;
    var lo = win.first.x;
    var hi = win.first.x;
    var cMax = win.first.confirmX;
    for (final p in win) {
      lo = math.min(lo, p.x);
      hi = math.max(hi, p.x);
      cMax = math.max(cMax, p.confirmX);
    }
    final g = FxExtendGroup(
      poleMinX: lo,
      poleMaxX: hi,
      confirmMax: cMax,
      rays: rays,
      tag: assignWindowTag ? wStart : -1,
    );
    final idx = groups.length;
    groups.add(g);
    if (g.poleMaxX > maxPoleMaxX) maxPoleMaxX = g.poleMaxX;
    if (bestAfterMaxIdx < 0) {
      bestAfterMaxIdx = idx;
    } else {
      final prevBest = groups[bestAfterMaxIdx];
      if (g.poleMaxX > prevBest.poleMaxX ||
          (g.poleMaxX == prevBest.poleMaxX &&
              g.confirmMax >= prevBest.confirmMax)) {
        bestAfterMaxIdx = idx;
      }
    }
  }

  int selectIndexAt(int focusX) {
    if (focusX > maxPoleMaxX) return bestAfterMaxIdx;
    var bestInIdx = -1;
    for (var i = 0; i < groups.length; i++) {
      if (groups[i].distTo(focusX) == 0) bestInIdx = i;
    }
    if (bestInIdx >= 0) return bestInIdx;
    var bestIdx = 0;
    var bestD = groups[0].distTo(focusX);
    for (var i = 1; i < groups.length; i++) {
      final g = groups[i];
      final d = g.distTo(focusX);
      if (d < bestD ||
          (d == bestD && g.confirmMax >= groups[bestIdx].confirmMax)) {
        bestIdx = i;
        bestD = d;
      }
    }
    return bestIdx;
  }

  var startIdx = 0;
  var endIdx = bars.length - 1;
  if (windowStart != null || windowEnd != null) {
    final lo = windowStart ?? bars.first.idx;
    final hi = windowEnd ?? bars.last.idx;
    while (startIdx < bars.length && bars[startIdx].idx < lo) {
      startIdx++;
    }
    endIdx = startIdx - 1;
    while (endIdx + 1 < bars.length && bars[endIdx + 1].idx <= hi) {
      endIdx++;
    }
    if (startIdx >= bars.length || startIdx > endIdx) return out;
    final xStart = bars[startIdx].idx;
    while (poleEnd < allPoles.length && allPoles[poleEnd].confirmX <= xStart) {
      poleEnd++;
    }
    while (scannedWindows + windowSize <= poleEnd) {
      appendWindow(scannedWindows);
      scannedWindows++;
    }
    prevBarIdx = xStart;
  }

  for (var i = startIdx; i <= endIdx; i++) {
    final x = bars[i].idx;
    if (asOf != null && x > asOf) continue;
    if (prevBarIdx != null && x < prevBarIdx) {
      resetState();
    }
    prevBarIdx = x;
    while (poleEnd < allPoles.length && allPoles[poleEnd].confirmX <= x) {
      poleEnd++;
    }
    while (scannedWindows + windowSize <= poleEnd) {
      appendWindow(scannedWindows);
      scannedWindows++;
    }
    if (groups.isEmpty) continue;
    final chosenIdx = selectIndexAt(x);
    out[i] = (group: groups[chosenIdx], groupId: chosenIdx);
  }
  return out;
}

/// 顶底对弦逐柱轨迹点（与 `quadTopSlot` / `quadBottomSlot` 同源）。
class QuadTrajectoryPoint {
  final double? topPrice;
  final double? bottomPrice;
  final int span;

  const QuadTrajectoryPoint({
    required this.topPrice,
    required this.bottomPrice,
    required this.span,
  });
}

/// 逐柱顶底对弦轨迹：与 `calcAllQuadGroups + quadTop/BottomSlot` 完全同源，
/// 但只扫一次窗组（O(n)），用于全量 Lookup 构建。
List<QuadTrajectoryPoint?> calcQuadPairTrajectorySeries({
  required int displayKn,
  required List<KlineBar> bars,
  List<K0ConfirmSignal> k0Confirms = const [],
  List<LevelBundle> levels = const [],
  int? asOf,
  int? windowStart,
  int? windowEnd,
}) {
  if (bars.isEmpty) return const [];
  final allPoles = collectLevelFxPoles(
    displayKn: displayKn,
    bars: bars,
    k0Confirms: k0Confirms,
    levels: levels,
    asOf: asOf,
  );
  final out = List<QuadTrajectoryPoint?>.filled(bars.length, null);
  if (allPoles.length < 4) return out;
  final picked = _calcFxSlidingSelectionSeries(
    bars: bars,
    allPoles: allPoles,
    windowSize: 4,
    buildRays: calcQuadPairRays,
    assignWindowTag: true,
    asOf: asOf,
    windowStart: windowStart,
    windowEnd: windowEnd,
  );
  for (var i = 0; i < bars.length; i++) {
    final x = bars[i].idx;
    if (windowStart != null && x < windowStart) continue;
    if (windowEnd != null && x > windowEnd) continue;
    if (asOf != null && x > asOf) continue;
    final g = picked[i].group;
    if (g == null) continue;
    if (x < g.poleMinX) continue;
    double? top;
    double? bottom;
    for (final r in g.rays) {
      if (r.kind == 'topPair') top = rayPriceAt(r, x);
      if (r.kind == 'bottomPair') bottom = rayPriceAt(r, x);
    }
    if (top == null && bottom == null) continue;
    out[i] = QuadTrajectoryPoint(
      topPrice: top,
      bottomPrice: bottom,
      span: g.tag,
    );
  }
  return out;
}

/// 逐柱对弦平移线轨迹点（与 `chordTranslatedSlot` 同源）。
class SlotTrajectoryPoint {
  final double price;
  final int span;

  const SlotTrajectoryPoint({required this.price, required this.span});
}

/// 逐柱对弦平移线轨迹：一次性扫窗（O(n)），与逐柱 `chordTranslatedSlot` 等价。
List<SlotTrajectoryPoint?> calcChordTranslatedTrajectorySeries({
  required int displayKn,
  required List<KlineBar> bars,
  List<K0ConfirmSignal> k0Confirms = const [],
  List<LevelBundle> levels = const [],
  int? asOf,
  int? windowStart,
  int? windowEnd,
}) {
  if (bars.isEmpty) return const [];
  final allPoles = collectLevelFxPoles(
    displayKn: displayKn,
    bars: bars,
    k0Confirms: k0Confirms,
    levels: levels,
    asOf: asOf,
  );
  final out = List<SlotTrajectoryPoint?>.filled(bars.length, null);
  if (allPoles.length < 3) return out;
  final picked = _calcFxSlidingSelectionSeries(
    bars: bars,
    allPoles: allPoles,
    windowSize: 3,
    buildRays: (win) {
      final r = calcChordTranslatedRay(win);
      return r == null ? const <FxExtendRay>[] : <FxExtendRay>[r];
    },
    assignWindowTag: true,
    asOf: asOf,
    windowStart: windowStart,
    windowEnd: windowEnd,
  );
  for (var i = 0; i < bars.length; i++) {
    final x = bars[i].idx;
    if (windowStart != null && x < windowStart) continue;
    if (windowEnd != null && x > windowEnd) continue;
    if (asOf != null && x > asOf) continue;
    final g = picked[i].group;
    if (g == null) continue;
    if (x < g.poleMinX || g.rays.isEmpty) continue;
    out[i] = SlotTrajectoryPoint(
      price: rayPriceAt(g.rays.first, x),
      span: g.tag,
    );
  }
  return out;
}

/// 顶底对弦槽位（价 + 窗组标记）：
/// **限定该版四极点区间**——`atX` 早于该版最小极点坐标时不回溯出值，
/// 越过最大极点后继续向右外推。十字信息、主图轨迹、回测共用此入口。
({double? price, int span}) _quadSlot(
  List<FxExtendGroup> groups, {
  required int atX,
  int? focusX,
  required String kind,
}) {
  final sel = selectFxExtendGroups(groups, focusX: focusX ?? atX);
  if (sel.isEmpty) return (price: null, span: -1);
  final g = sel.first;
  if (atX < g.poleMinX) return (price: null, span: g.tag);
  for (final r in g.rays) {
    if (r.kind == kind) return (price: rayPriceAt(r, atX), span: g.tag);
  }
  return (price: null, span: g.tag);
}

({double? price, int span}) quadTopSlot(
  List<FxExtendGroup> groups, {
  required int atX,
  int? focusX,
}) =>
    _quadSlot(groups, atX: atX, focusX: focusX, kind: 'topPair');

({double? price, int span}) quadBottomSlot(
  List<FxExtendGroup> groups, {
  required int atX,
  int? focusX,
}) =>
    _quadSlot(groups, atX: atX, focusX: focusX, kind: 'bottomPair');

/// tip：顶底对弦顶/底延长线在 [atX] 的价格（内部走 slot，与绘制同口径）。
({double? top, double? bottom}) quadPriceReadout(
  List<FxExtendGroup> groups, {
  required int atX,
  int? focusX,
}) {
  return (
    top: quadTopSlot(groups, atX: atX, focusX: focusX).price,
    bottom: quadBottomSlot(groups, atX: atX, focusX: focusX).price,
  );
}

/// 对弦平移线：便捷函数
List<FxExtendGroup> calcChordTranslatedGroupsForLevel({
  required int displayKn,
  required List<KlineBar> bars,
  List<K0ConfirmSignal> k0Confirms = const [],
  List<LevelBundle> levels = const [],
  int? asOf,
}) {
  return calcAllChordTranslatedGroups(
    collectLevelFxPoles(
      displayKn: displayKn,
      bars: bars,
      k0Confirms: k0Confirms,
      levels: levels,
      asOf: asOf,
    ),
  );
}

/// 对弦平移线槽位（价 + 窗组标记）：
/// **限定该版三极点区间**——`atX` 早于该版最小极点坐标时不出值。
/// 十字信息、主图轨迹、回测共用此入口。
({double? price, int span}) chordTranslatedSlot(
  List<FxExtendGroup> groups, {
  required int atX,
  int? focusX,
}) {
  final sel = selectFxExtendGroups(groups, focusX: focusX ?? atX);
  if (sel.isEmpty) return (price: null, span: -1);
  final g = sel.first;
  if (atX < g.poleMinX) return (price: null, span: g.tag);
  if (g.rays.isEmpty) return (price: null, span: g.tag);
  return (price: rayPriceAt(g.rays.first, atX), span: g.tag);
}

/// 对弦平移线：tooltip 价格读取（内部走 slot，与绘制同口径）。
double? chordTranslatedPriceReadout(
  List<FxExtendGroup> groups, {
  required int atX,
  int? focusX,
}) {
  return chordTranslatedSlot(groups, atX: atX, focusX: focusX).price;
}

/// 兼容旧 ForLevel 名：返回筛选前全量射线（测试用）。
List<FxExtendRay> calcTripleParallelForLevel({
  required int displayKn,
  required List<KlineBar> bars,
  List<K0ConfirmSignal> k0Confirms = const [],
  List<LevelBundle> levels = const [],
  int? asOf,
}) {
  return calcAllTripleParallelRays(
    collectLevelFxPoles(
      displayKn: displayKn,
      bars: bars,
      k0Confirms: k0Confirms,
      levels: levels,
      asOf: asOf,
    ),
  );
}

List<FxExtendRay> calcQuadPairForLevel({
  required int displayKn,
  required List<KlineBar> bars,
  List<K0ConfirmSignal> k0Confirms = const [],
  List<LevelBundle> levels = const [],
  int? asOf,
}) {
  return calcAllQuadPairRays(
    collectLevelFxPoles(
      displayKn: displayKn,
      bars: bars,
      k0Confirms: k0Confirms,
      levels: levels,
      asOf: asOf,
    ),
  );
}
