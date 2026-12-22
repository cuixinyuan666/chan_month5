import 'dart:math' as math;

import '../models/k0_confirm_signal.dart';
import '../models/kline_bar.dart';
import '../models/level_models.dart';
import 'fx_extend_line_compute.dart';
import 'parent_span_collect.dart';
import 'trend_line_compute.dart';

/// K{n}底极贴合线 / K{n}顶极贴合线：父段内同型分型极点距离最小拟合（纯 Flutter）。
///
/// 方案B：displayKn 分型源 + displayKn+1 父段切分；≥2 同型极点。
/// 呈现：自段内**首个**同型极点沿拟合斜率画到 asOf（步进末根/十字），非延伸到视口右缘。

/// 父段内筛同型极点（极点 x 落在父段区间内，含端点）。
List<FxPole> collectPolesInParentSpan({
  required List<FxPole> poles,
  required ParentSpan parent,
  required String fx,
}) {
  final out = <FxPole>[];
  for (final p in poles) {
    if (p.fx != fx) continue;
    if (p.x < parent.beginX || p.x > parent.endX) continue;
    out.add(p);
  }
  out.sort((a, b) {
    final c = a.x.compareTo(b.x);
    return c != 0 ? c : a.confirmX.compareTo(b.confirmX);
  });
  return out;
}

FitLine? _fitSnugLine(List<FxPole> poles, int dir, TrendLineSide side) {
  if (poles.length < 2) return null;
  final pts = [
    for (final p in poles) FitPoint(p.x, p.price),
  ];
  return calcMinDistFitLine(pts, dir: dir, side: side);
}

FxExtendRay? _lineToSnugRay(
  FitLine line,
  List<FxPole> poles,
  String kind,
) {
  if (line.slope.isNaN || line.slope.isInfinite) return null;
  if (poles.isEmpty) return null;
  final first = poles.first;
  double yAt(int x) => line.yAt(x.toDouble());
  // x0,y0 = 拟合锚点（段内首个同型极点）；绘制时沿 slope 延伸到 asOf
  return FxExtendRay(
    x0: first.x.toDouble(),
    y0: yAt(first.x),
    slope: line.slope,
    kind: kind,
  );
}

/// 贴合线组版本：父段内同型极点逐个确认 → 每多确认一个就固化一版射线。
///
/// 与三极平行线同范式：组一经生成，斜率不再重算；每个新极点只**追加**新版本，
/// 旧版本原样保留。版本区间 = 该版所用极点的 [minX, maxX]，可用时刻 = 其中
/// 最后一个极点的 confirmX（当下性：确认之后才对后续柱可见）。
List<FxExtendGroup> _calcSnugVersionsForLevel({
  required int displayKn,
  required List<KlineBar> bars,
  required String fx,
  required String rayKind,
  required TrendLineSide side,
  List<K0ConfirmSignal> k0Confirms = const [],
  List<LevelBundle> levels = const [],
  int? asOf,
}) {
  final parentLv = bundleAtLevel(levels, displayKn + 1);
  if (parentLv == null || bars.isEmpty) return const [];

  final allPoles = collectLevelFxPoles(
    displayKn: displayKn,
    bars: bars,
    k0Confirms: k0Confirms,
    levels: levels,
    asOf: asOf,
  );

  final out = <FxExtendGroup>[];
  for (final parent in collectParentSpans(parentLv, asOf)) {
    if (side == TrendLineSide.inside && parent.dir <= 0) continue;
    if (side == TrendLineSide.outside && parent.dir >= 0) continue;

    final poles = collectPolesInParentSpan(
      poles: allPoles,
      parent: parent,
      fx: fx,
    );
    if (poles.length < 2) continue;

    // 第 2 个同型极点确认 → 第 1 版；之后每多一个极点 → 再加一版。
    for (var k = 2; k <= poles.length; k++) {
      final win = poles.sublist(0, k);
      final line = _fitSnugLine(win, parent.dir, side);
      if (line == null) continue;
      final ray = _lineToSnugRay(line, win, rayKind);
      if (ray == null) continue;
      var lo = win.first.x;
      var hi = win.first.x;
      var cMax = win.first.confirmX;
      for (final p in win) {
        lo = math.min(lo, p.x);
        hi = math.max(hi, p.x);
        cMax = math.max(cMax, p.confirmX);
      }
      // 可用时刻：已确认父段要等它自己的确认（endConfirmX）才能用；
      // 构建中的活跃段自其起点即可用（用户口径：未确认父段也先画，新极点再加版）。
      final availAt = parent.isActive
          ? math.max(cMax, parent.beginX)
          : math.max(cMax, parent.confirmMax);
      out.add(FxExtendGroup(
        poleMinX: lo,
        poleMaxX: hi,
        confirmMax: availAt,
        rays: [ray],
        tag: parent.idx,
      ));
    }
  }
  // 按可用时刻排序：轨迹逐柱取「confirmMax ≤ 当柱」的前缀，越后越新。
  out.sort((a, b) {
    final c = a.confirmMax.compareTo(b.confirmMax);
    if (c != 0) return c;
    final d = a.poleMaxX.compareTo(b.poleMaxX);
    return d != 0 ? d : a.poleMinX.compareTo(b.poleMinX);
  });
  return out;
}

/// 全量父段组：底极贴合（上升父段内底极点）。
List<FxExtendGroup> calcBottomSnugGroupsForLevel({
  required int displayKn,
  required List<KlineBar> bars,
  List<K0ConfirmSignal> k0Confirms = const [],
  List<LevelBundle> levels = const [],
  int? asOf,
}) {
  return _calcSnugVersionsForLevel(
    displayKn: displayKn,
    bars: bars,
    fx: 'BOTTOM',
    rayKind: 'bottomSnug',
    side: TrendLineSide.inside,
    k0Confirms: k0Confirms,
    levels: levels,
    asOf: asOf,
  );
}

/// 全量父段组：顶极贴合（下降父段内顶极点）。
List<FxExtendGroup> calcTopSnugGroupsForLevel({
  required int displayKn,
  required List<KlineBar> bars,
  List<K0ConfirmSignal> k0Confirms = const [],
  List<LevelBundle> levels = const [],
  int? asOf,
}) {
  return _calcSnugVersionsForLevel(
    displayKn: displayKn,
    bars: bars,
    fx: 'TOP',
    rayKind: 'topSnug',
    side: TrendLineSide.outside,
    k0Confirms: k0Confirms,
    levels: levels,
    asOf: asOf,
  );
}

/// 十字信息同源的极贴合线历史轨迹点（对齐 [bars] 下标）。
/// [groupId] 标识当步选中的父段组，切段时用于断开伪斜线。
class SnugTrajectoryPoint {
  final double price;
  final int groupId;
  /// 与 `bottomSnugSlot/topSnugSlot` 的 span 同口径：父段 idx（切段断线）。
  final int tag;

  const SnugTrajectoryPoint({
    required this.price,
    required this.groupId,
    this.tag = -1,
  });
}

/// 与 [selectFxExtendGroups] 的焦点选组同规则，只看前 [end] 个版本。
/// 返回版本下标；无可用版本返回 -1。
int _pickSnugVersionIndex(List<FxExtendGroup> groups, int end, int focusX) {
  if (end <= 0) return -1;
  var bestIn = -1;
  for (var i = 0; i < end; i++) {
    if (groups[i].distTo(focusX) == 0) bestIn = i; // 同含取更后（更新）
  }
  if (bestIn >= 0) return bestIn;

  var best = 0;
  var bestD = groups[0].distTo(focusX);
  for (var i = 1; i < end; i++) {
    final d = groups[i].distTo(focusX);
    if (d < bestD ||
        (d == bestD && groups[i].confirmMax >= groups[best].confirmMax)) {
      best = i;
      bestD = d;
    }
  }
  return best;
}

/// 逐柱轨迹：只在「当时已可用」的版本里选组，沿该版固定斜率取价。
///
/// 与三极平行线 `calcTripleTrajectorySeries` 同范式：组固定、换组断开，
/// 因此同一版本持续期间画出来是直线段，不会因后续极点再确认而抖动/回填。
List<SnugTrajectoryPoint?> _calcSnugTrajectorySeries({
  required int displayKn,
  required List<KlineBar> bars,
  required String fx,
  required String rayKind,
  required TrendLineSide side,
  List<K0ConfirmSignal> k0Confirms = const [],
  List<LevelBundle> levels = const [],
  int? asOf,
  int? windowStart,
  int? windowEnd,
}) {
  if (bars.isEmpty) return const [];
  final out = List<SnugTrajectoryPoint?>.filled(bars.length, null);

  final versions = _calcSnugVersionsForLevel(
    displayKn: displayKn,
    bars: bars,
    fx: fx,
    rayKind: rayKind,
    side: side,
    k0Confirms: k0Confirms,
    levels: levels,
    asOf: asOf,
  );
  if (versions.isEmpty) return out;

  var availEnd = 0;
  var maxPoleMaxX = -1;
  var bestAfterMaxIdx = -1;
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
    while (availEnd < versions.length &&
        versions[availEnd].confirmMax <= xStart) {
      final g = versions[availEnd];
      if (g.poleMaxX > maxPoleMaxX) maxPoleMaxX = g.poleMaxX;
      if (bestAfterMaxIdx < 0) {
        bestAfterMaxIdx = availEnd;
      } else {
        final prevBest = versions[bestAfterMaxIdx];
        if (g.poleMaxX > prevBest.poleMaxX ||
            (g.poleMaxX == prevBest.poleMaxX &&
                g.confirmMax >= prevBest.confirmMax)) {
          bestAfterMaxIdx = availEnd;
        }
      }
      availEnd++;
    }
  }
  for (var i = startIdx; i <= endIdx; i++) {
    final x = bars[i].idx;
    if (asOf != null && x > asOf) continue;
    // 当下性：只放行「最后一枚极点已确认」的版本；更晚的版本对这根柱不存在。
    while (availEnd < versions.length && versions[availEnd].confirmMax <= x) {
      final g = versions[availEnd];
      if (g.poleMaxX > maxPoleMaxX) maxPoleMaxX = g.poleMaxX;
      if (bestAfterMaxIdx < 0) {
        bestAfterMaxIdx = availEnd;
      } else {
        final prevBest = versions[bestAfterMaxIdx];
        if (g.poleMaxX > prevBest.poleMaxX ||
            (g.poleMaxX == prevBest.poleMaxX &&
                g.confirmMax >= prevBest.confirmMax)) {
          bestAfterMaxIdx = availEnd;
        }
      }
      availEnd++;
    }
    if (availEnd == 0) continue;
    // 焦点在全部可用版本最右极点右侧时，选组退化为「最右极点优先、同时刻取最新」，
    // 增量维护 O(1)；落在某版本区间内（含等号）才退回全扫描保持原选组语义。
    final chosen = x > maxPoleMaxX
        ? bestAfterMaxIdx
        : _pickSnugVersionIndex(versions, availEnd, x);
    if (chosen < 0) continue;
    final ray = versions[chosen].rays.first;
    if (ray.kind != rayKind) continue;
    out[i] = SnugTrajectoryPoint(
      price: rayPriceAt(ray, x),
      groupId: chosen,
      tag: versions[chosen].tag,
    );
  }
  return out;
}

/// 逐柱与十字信息 `fx_bottom_snug_price_$displayKn` 同源的底极贴合线轨迹序列。
/// 返回长度等于 `bars.length`；无贴合组或 `bar.idx > asOf` 时对应位为 `null`。
List<SnugTrajectoryPoint?> calcBottomSnugTrajectorySeries({
  required int displayKn,
  required List<KlineBar> bars,
  List<K0ConfirmSignal> k0Confirms = const [],
  List<LevelBundle> levels = const [],
  int? asOf,
  int? windowStart,
  int? windowEnd,
}) {
  return _calcSnugTrajectorySeries(
    displayKn: displayKn,
    bars: bars,
    fx: 'BOTTOM',
    rayKind: 'bottomSnug',
    side: TrendLineSide.inside,
    k0Confirms: k0Confirms,
    levels: levels,
    asOf: asOf,
    windowStart: windowStart,
    windowEnd: windowEnd,
  );
}

/// 逐柱与十字信息 `fx_top_snug_price_$displayKn` 同源的顶极贴合线轨迹序列。
/// 返回长度等于 `bars.length`；无贴合组或 `bar.idx > asOf` 时对应位为 `null`。
List<SnugTrajectoryPoint?> calcTopSnugTrajectorySeries({
  required int displayKn,
  required List<KlineBar> bars,
  List<K0ConfirmSignal> k0Confirms = const [],
  List<LevelBundle> levels = const [],
  int? asOf,
  int? windowStart,
  int? windowEnd,
}) {
  return _calcSnugTrajectorySeries(
    displayKn: displayKn,
    bars: bars,
    fx: 'TOP',
    rayKind: 'topSnug',
    side: TrendLineSide.outside,
    k0Confirms: k0Confirms,
    levels: levels,
    asOf: asOf,
    windowStart: windowStart,
    windowEnd: windowEnd,
  );
}

/// 贴合线槽位（价格 + 父段标记）：十字信息、主图绘制、回测共用同一入口。
({double? price, int span}) bottomSnugSlot(
  List<FxExtendGroup> groups, {
  required int atX,
  int? focusX,
}) {
  final sel = selectFxExtendGroups(groups, focusX: focusX ?? atX);
  if (sel.isEmpty || sel.first.rays.isEmpty) return (price: null, span: -1);
  final r = sel.first.rays.first;
  if (r.kind != 'bottomSnug') return (price: null, span: -1);
  return (price: rayPriceAt(r, atX), span: sel.first.tag);
}

({double? price, int span}) topSnugSlot(
  List<FxExtendGroup> groups, {
  required int atX,
  int? focusX,
}) {
  final sel = selectFxExtendGroups(groups, focusX: focusX ?? atX);
  if (sel.isEmpty || sel.first.rays.isEmpty) return (price: null, span: -1);
  final r = sel.first.rays.first;
  if (r.kind != 'topSnug') return (price: null, span: -1);
  return (price: rayPriceAt(r, atX), span: sel.first.tag);
}

double? bottomSnugPriceReadout(
  List<FxExtendGroup> groups, {
  required int atX,
  int? focusX,
}) {
  return bottomSnugSlot(groups, atX: atX, focusX: focusX).price;
}

double? topSnugPriceReadout(
  List<FxExtendGroup> groups, {
  required int atX,
  int? focusX,
}) {
  return topSnugSlot(groups, atX: atX, focusX: focusX).price;
}
