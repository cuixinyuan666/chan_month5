import '../models/bar_crosshair_feature.dart';
import '../models/fractal_judgment_event.dart';
import '../models/k0_confirm_signal.dart';
import '../models/k1_bar.dart';
import '../models/kline_bar.dart';
import '../models/kline_combine_frame.dart';
import '../models/level_models.dart';
import '../models/pre_first_fractal_mode.dart';

/// 纯视图组装（十字线 as-of 重绘）：全部数据来自 Rust 冻结产物 + 逐K快照，
/// Dart 端不做缠论计算（无回退实现）。

/// 段/K0连线端点（极点 K 索引 + 极点价；展示专用，与 Rust `pole_x` 同口径）。
/// 主图「K0连线」即旧「笔连线」（曾称 K1连线）。
class LevelLineEndpoint {
  final int barIdx;
  final double price;
  const LevelLineEndpoint({required this.barIdx, required this.price});
}

/// 构建中虚线尾端「价」(X,Y)：扫价区间 `(afterConfirmX, asOfX]` 内方向极值
/// **首次**出现的那根 K0（升=首个 max(high)，降=首个 min(low)）。
/// 区间仅 1 根时自然落在该根；空区间退化为 asOf 本根方向价。全层同构展示口径。
LevelLineEndpoint? buildingTailEndpoint({
  required List<KlineBar> bars,
  required int afterConfirmX,
  required int asOfX,
  required int buildingDir,
}) {
  if (bars.isEmpty || buildingDir == 0) return null;
  if (asOfX < 0 || asOfX >= bars.length) return null;

  int? extremeIdx;
  double? extremePrice;
  if (buildingDir > 0) {
    var peak = double.negativeInfinity;
    for (final b in bars) {
      if (b.idx <= afterConfirmX || b.idx > asOfX) continue;
      if (b.high > peak) {
        peak = b.high;
        extremeIdx = b.idx;
        extremePrice = b.high;
      }
    }
  } else {
    var trough = double.infinity;
    for (final b in bars) {
      if (b.idx <= afterConfirmX || b.idx > asOfX) continue;
      if (b.low < trough) {
        trough = b.low;
        extremeIdx = b.idx;
        extremePrice = b.low;
      }
    }
  }

  if (extremeIdx != null && extremePrice != null) {
    return LevelLineEndpoint(barIdx: extremeIdx, price: extremePrice);
  }
  // 确认当步==asOf 或区间无 K：尾端退化为 asOf 本根
  final tail = bars[asOfX];
  return LevelLineEndpoint(
    barIdx: tail.idx,
    price: buildingDir > 0 ? tail.high : tail.low,
  );
}

/// 分型合并框内极点 K（raw；TOP 取首个 high 极大，BOTTOM 取首个 low 极小，与 Rust `fx_pole_x` 同口径）。
int? fractalExtremeBarIdxRaw(
  List<KlineBar> bars, {
  required String fx,
  required int fractalX1,
  required int fractalX2,
}) {
  final x1 = fractalX1 < 0 ? 0 : fractalX1;
  final x2 = fractalX2 < 0 ? 0 : fractalX2;
  if (bars.isEmpty || x1 > x2 || x2 >= bars.length) return null;
  if (fx == 'TOP') {
    var peak = double.negativeInfinity;
    for (var j = x1; j <= x2; j++) {
      if (bars[j].high > peak) peak = bars[j].high;
    }
    for (var j = x1; j <= x2; j++) {
      if ((bars[j].high - peak).abs() < 1e-12) return j;
    }
  } else if (fx == 'BOTTOM') {
    var trough = double.infinity;
    for (var j = x1; j <= x2; j++) {
      if (bars[j].low < trough) trough = bars[j].low;
    }
    for (var j = x1; j <= x2; j++) {
      if ((bars[j].low - trough).abs() < 1e-12) return j;
    }
  }
  return null;
}

/// K0连线确认包装（兼容旧调用方）。
int? fractalExtremeBarIdx(List<KlineBar> bars, K0ConfirmSignal conf) {
  return fractalExtremeBarIdxRaw(
    bars,
    fx: conf.fx,
    fractalX1: conf.fractalX1,
    fractalX2: conf.fractalX2,
  );
}

/// 极点 K：优先 Rust 冻结 `poleX`，无效则 raw 扫描分型框。
int? resolvePoleBarIdx({
  required List<KlineBar> bars,
  int poleX = -1,
  required String fx,
  required int fractalX1,
  required int fractalX2,
}) {
  if (poleX >= 0 && poleX < bars.length) return poleX;
  return fractalExtremeBarIdxRaw(
    bars,
    fx: fx,
    fractalX1: fractalX1,
    fractalX2: fractalX2,
  );
}

double? poleBarPrice(List<KlineBar> bars, int barIdx, String fx) {
  if (barIdx < 0 || barIdx >= bars.length) return null;
  final b = bars[barIdx];
  if (fx == 'TOP') return b.high;
  if (fx == 'BOTTOM') return b.low;
  return null;
}

/// 按确认步 + 分型框匹配 N 段确认（禁止仅按 x 退化匹配）。
LevelConfirm? levelConfirmAt(
  List<LevelConfirm> confirms,
  int confirmX,
  int fractalX1,
  int fractalX2, {
  Map<(int, int, int), LevelConfirm>? index,
}) {
  if (index != null) return index[(confirmX, fractalX1, fractalX2)];
  for (final c in confirms) {
    if (c.x == confirmX &&
        c.fractalX1 == fractalX1 &&
        c.fractalX2 == fractalX2) {
      return c;
    }
  }
  return null;
}

/// 确认分型索引：连线端点按 (confirmX, fractalX1, fractalX2) 直取，
/// 避免每段连线都线性扫整个 confirms 列表（全览 8000+ K 时是主要热点）。
/// 重复 key 保留最先出现者，与旧线性扫描的返回口径一致。
Map<(int, int, int), LevelConfirm> buildLevelConfirmIndex(
  List<LevelConfirm> confirms,
) {
  if (confirms.isEmpty) return const <(int, int, int), LevelConfirm>{};
  final out = <(int, int, int), LevelConfirm>{};
  for (final c in confirms) {
    out.putIfAbsent((c.x, c.fractalX1, c.fractalX2), () => c);
  }
  return out;
}

/// Kn 连线端点：极点 K + 极点价（与 K1 连线同逻辑；方案 A 优先查表 `poleX`）。
LevelLineEndpoint? levelSegmentEndpoint({
  required List<KlineBar> bars,
  required LevelSegmentN seg,
  required List<LevelConfirm> confirms,
  required bool isBegin,
  Map<(int, int, int), LevelConfirm>? confirmIndex,
}) {
  final poleField = isBegin ? seg.beginPoleX : seg.endPoleX;
  final fx1 = isBegin ? seg.beginFractalX1 : seg.endFractalX1;
  final fx2 = isBegin ? seg.beginFractalX2 : seg.endFractalX2;
  final confirmX = isBegin ? seg.beginConfirmX : seg.endConfirmX;
  final wantHigh = isBegin ? seg.dir < 0 : seg.dir > 0;

  if (isBegin && seg.isBootstrap) {
    final idx = poleField >= 0
        ? poleField
        : fractalExtremeBarIdxRaw(
            bars,
            fx: wantHigh ? 'TOP' : 'BOTTOM',
            fractalX1: fx1,
            fractalX2: fx2,
          );
    if (idx == null) return null;
    final price = wantHigh ? bars[idx].high : bars[idx].low;
    return LevelLineEndpoint(barIdx: idx, price: price);
  }

  final conf = levelConfirmAt(
    confirms,
    confirmX,
    fx1,
    fx2,
    index: confirmIndex,
  );
  final fx = conf?.fx ?? (wantHigh ? 'TOP' : 'BOTTOM');
  final poleIdx = resolvePoleBarIdx(
    bars: bars,
    poleX: conf?.poleX ?? poleField,
    fx: fx,
    fractalX1: fx1,
    fractalX2: fx2,
  );
  if (poleIdx == null) return null;
  final price = poleBarPrice(bars, poleIdx, fx);
  if (price == null) return null;
  return LevelLineEndpoint(barIdx: poleIdx, price: price);
}

/// N 段确认分型极点端点（构建中虚线起点；与 1 段 `_drawBuildingK0Line` 同口径）。
LevelLineEndpoint? levelConfirmEndpoint(
  List<KlineBar> bars,
  LevelConfirm conf,
) {
  final poleIdx = resolvePoleBarIdx(
    bars: bars,
    poleX: conf.poleX,
    fx: conf.fx,
    fractalX1: conf.fractalX1,
    fractalX2: conf.fractalX2,
  );
  if (poleIdx == null) return null;
  final price = poleBarPrice(bars, poleIdx, conf.fx);
  if (price == null) return null;
  return LevelLineEndpoint(barIdx: poleIdx, price: price);
}

/// 方案B：按 lv.level==level 查找，允许 level==0。
LevelBundle? bundleAtStructureLevel(List<LevelBundle> levels, int level) {
  for (final lv in levels) {
    if (lv.level == level) return lv;
  }
  return null;
}

LevelBundle? _bundleAtStructureLevel(List<LevelBundle> levels, int level) =>
    bundleAtStructureLevel(levels, level);

/// 取 as-of 当步层级快照（与 [asOfLevelVirtualK1Bars] 同源）。
LevelSnap? levelSnapAt(
  List<BarCrosshairFeature> barFeatures, {
  required int level,
  required int asOf,
}) {
  if (barFeatures.isEmpty || asOf < 0) return null;
  BarCrosshairFeature? feat;
  if (asOf < barFeatures.length && barFeatures[asOf].idx == asOf) {
    feat = barFeatures[asOf];
  } else {
    for (final f in barFeatures) {
      if (f.idx == asOf) {
        feat = f;
        break;
      }
    }
  }
  if (feat == null) return null;
  for (final ls in feat.levels) {
    if (ls.level == level) return ls;
  }
  return null;
}

/// Kn连线（structure level≥1）是否允许绘制；全层同构。
/// 规则：父层（level-1）首根虚拟单元未形成前禁止，避免下层判断链整批画成 Kn连线。
/// 例：K1连线看 level0；K2连线看 level1；K3连线看 level2 …
bool levelLineDrawAllowed({
  required List<LevelBundle> levels,
  required List<BarCrosshairFeature> barFeatures,
  required int level,
  required int asOf,
}) {
  if (level < 1) return true;
  if (bundleAtStructureLevel(levels, level) == null) return false;

  final parentLevel = level - 1;
  final parentFrozen =
      asOfLevelSegments(levels: levels, level: parentLevel, asOf: asOf);
  final parentSnap = levelSnapAt(barFeatures, level: parentLevel, asOf: asOf);
  return parentFrozen.isNotEmpty || parentSnap?.unitIdx != null;
}

/// 首分型前展示轨连线通道是否允许绘制（全层同构）。
/// 首连线/二元素章已盖的首条构建虚线只依赖展示轨首框与右组框（两框及以上），
/// 不能等本层结构层先出现；否则本层 bundle 尚未生成时画线通道会提前早退漏画。
bool preFirstDisplayLinesAllowed({
  required List<KlineCombineFrame> displayFrames,
  required bool earlyDynamicUnit,
}) {
  return earlyDynamicUnit &&
      displayFrames.length > 1 &&
      displayFrames.first.beforeFirstStandardFx;
}

/// 首分型前的动态链是否允许整链替换展示轨（Kn>0 口径）。
///
/// 2026-12-02 用户确认：**动态 K 作为正常 K 参与 Kn 合并判断**。
/// 所以只要本层已经有 2 根及以上单元（含进行中的动态单元），就不许再用
/// 动态链替换本层单元——替换会把动态 K 排除在合并之外，框与连线被截在
/// 首链末端（002003 1m 的 K2 曾止于 K0 idx=820，K3 只剩 1 只框而整层无连线）。
///
/// - [ownUnitCount]：本层（displayKn 对应结构层）当前单元数，含动态单元；
/// - [earlyDynamicUnit]：层级早生成总闸；
/// - [unifiedApplied]：首分型前统一取轨已接管（此时不再走动态链）。
bool preFirstDynChainAllowed({
  required int ownUnitCount,
  required bool earlyDynamicUnit,
  required bool unifiedApplied,
}) {
  if (!earlyDynamicUnit) return false;
  if (unifiedApplied) return false;
  return ownUnitCount <= 1;
}

/// 首分型前、本层引擎已有 ≥2 根单元时，展示轨是否改走「重算首根 + 追加续接腿」
/// （2026-12-07 用户明确 · 全层同构）。
///
/// 与 [preFirstDynChainAllowed] **互补**：同一层、同一个 [engineUnitCount]，
/// 前者数 ≤1 走动态链整链，本函数数 ≥2 走「引擎单元 + 父层首框重算 + 续接腿」。
/// [engineUnitCount] 必须是**本窗自己那一层**的引擎单元数（窗口 Kn 取结构层 kn-1），
/// 合并框轨与蜡烛轨用同一个数；不得拿下一个窗口那层的单元数（否则 Kn 的行为随上层变化）。
/// [unitLevel]：窗口 Kn 的结构层 = kn-1；K1 窗口（0）沿用自己的分支，这里恒为假。
bool preFirstEngineUnitsUseParentHead({
  required int unitLevel,
  required int engineUnitCount,
  required bool earlyDynamicUnit,
  required bool unifiedApplied,
}) {
  if (!earlyDynamicUnit || unifiedApplied) return false;
  if (unitLevel < 1) return false;
  return engineUnitCount >= 2;
}

/// 展示轨是否套用「首分型前统一取轨」（全层同构 · 2026-12-21）。
///
/// - 本层引擎单元 >2 根：已进入常规 K 线序列，统一取轨不接管；
/// - 引擎已有 2 根、但父层首框已走出标准首分型（[headBeforeFirstStandardFx] = false）：
///   首单元 + 进行中尾单元，跨度/价位/收盘由引擎按当前根实时推进，统一取轨不得再接管
///   （K0 首框右侧可能是一串未盖章小框，统一取轨会把第二框当右组、把尾端钉死在旧位置）；
/// - 其余（≤1 根走动态链；或父层仍在首分型前的二元素章阶段）仍由统一取轨接管。
bool preFirstUnifiedAllowed({
  required int engineUnitCount,
  required bool headBeforeFirstStandardFx,
}) {
  if (engineUnitCount > 2) return false;
  if (engineUnitCount > 1 && !headBeforeFirstStandardFx) return false;
  return true;
}

/// 首分型前动态链的档位闸门：只有「开启·高高」「开启·低低」才走动态链；
/// 「开启·种子框」按引擎原框画、经典关闭档不走本节（2026-12-16 与合并框轨同源）。
bool preFirstDynamicChainModeAllowed(PreFirstFractalMode mode) =>
    mode == PreFirstFractalMode.highHigh ||
    mode == PreFirstFractalMode.lowLow;

/// 蜡烛展示轨 [_withK2Dynamic] 的闸门判定（2026-12-16 补：与合并框轨共用同一判据）。
///
/// 调用前 [_levelUnitViewsForLevel] 已在「统一取轨已接管」时提前返回，所以这里
/// 只处理未接管分支（2026-12-16 复核删除永远为 false 的死参数 unifiedApplied）。
///
/// - [PreFirstCandleDynamicGate.appendLegs]：窗内已有 ≥2 根，只把续接腿追加到 idx≥2，
///   判定完全复用 [preFirstEngineUnitsUseParentHead]（开启档、本层结构层≥1、引擎单元≥2）；
///   与合并框轨同口径，种子框档同样适用；
/// - [PreFirstCandleDynamicGate.dynamicSecond]：窗内只有 1 根，补第二根动态 K，
///   判定复用 [preFirstDynChainAllowed]（开启档、引擎单元≤1）且档位必须是高高/低低
///   （[preFirstDynamicChainModeAllowed]；合并框轨在种子框档不生成动态链）；
/// - [PreFirstCandleDynamicGate.none]：其余情况原样返回，包括 K1 窗口（unitLevel<1）、
///   关闭档与种子框档的 dynamicSecond。
enum PreFirstCandleDynamicGate { none, appendLegs, dynamicSecond }

PreFirstCandleDynamicGate preFirstCandleDynamicGate({
  required int unitLevel,
  required int engineUnitCount,
  required int viewCount,
  required bool earlyDynamicUnit,
  required PreFirstFractalMode preFirstFractalMode,
}) {
  if (unitLevel < 1 || viewCount <= 0) {
    return PreFirstCandleDynamicGate.none;
  }
  if (viewCount >= 2) {
    return preFirstEngineUnitsUseParentHead(
      unitLevel: unitLevel,
      engineUnitCount: engineUnitCount,
      earlyDynamicUnit: earlyDynamicUnit,
      unifiedApplied: false,
    )
        ? PreFirstCandleDynamicGate.appendLegs
        : PreFirstCandleDynamicGate.none;
  }
  if (!preFirstDynamicChainModeAllowed(preFirstFractalMode)) {
    return PreFirstCandleDynamicGate.none;
  }
  return preFirstDynChainAllowed(
    ownUnitCount: engineUnitCount,
    earlyDynamicUnit: earlyDynamicUnit,
    unifiedApplied: false,
  )
      ? PreFirstCandleDynamicGate.dynamicSecond
      : PreFirstCandleDynamicGate.none;
}

/// as-of 已冻结 N 段（`endConfirmX <= asOf`）。
List<LevelSegmentN> asOfLevelSegments({
  required List<LevelBundle> levels,
  required int level,
  required int asOf,
}) {
  if (level < 0) return const [];
  final bundle = _bundleAtStructureLevel(levels, level);
  if (bundle == null) return const [];
  return bundle.segments.where((s) => s.endConfirmX <= asOf).toList();
}

/// K{level}连线在 as-of 视图下的「最后一段」两端 K0 格点（含构建中虚线端点）。
///
/// 冻段取 beginPoleX/endPoleX；构建中虚线取 [computeDisplayBuildingLines] 的首尾端点
/// （虚线是 pole→pole→开口尾端 一串，取末段即「倒数第二极点 → 末极点」）。
/// 供 K{n}回归通道当基准区间（父层 = level = displayKn+1；全层同构）。
/// 传入 `displayFrames` / `poleUnits` 时与主图展示轨同源（盖章框口径 + 承载单元取价）；
/// 不传时保留旧极点链调用方兼容。
/// 返回 null = 该层此刻还没有能当基准的连线。
({int x1, int x2})? lastLevelLineSpanAtAsOf({
  required List<KlineBar> bars,
  required List<LevelBundle> levels,
  required List<BarCrosshairFeature> barFeatures,
  required int level,
  required int asOf,
  List<FractalJudgmentEvent> liveJudgments = const [],
  List<KlineCombineFrame> displayFrames = const [],
  List<K1Bar> poleUnits = const [],
}) {
  if (level < 1 || bars.isEmpty) return null;
  if (asOf < 0 || asOf >= bars.length) return null;
  final bundle = bundleAtStructureLevel(levels, level);
  if (bundle == null) return null;

  int? lo;
  int? hi;
  void take(int a, int b) {
    final l = a <= b ? a : b;
    final h = a <= b ? b : a;
    if (hi == null || h >= hi!) {
      lo = l;
      hi = h;
    }
  }

  final frozen = asOfLevelSegments(levels: levels, level: level, asOf: asOf);
  for (final s in frozen) {
    if (s.beginPoleX < 0 || s.endPoleX < 0) continue;
    take(s.beginPoleX, s.endPoleX);
  }

  final virtualUnits = asOfLevelVirtualK1Bars(
    levels: levels,
    barFeatures: barFeatures,
    level: level,
    asOf: asOf,
    includeBuilding: true,
    // 预锚单元不是连线；该层无确认段时基准应保持为空（经典口径）。
    includePreAnchor: false,
  );
  final frozenIdx = <int>{for (final s in frozen) s.idx};
  // 开口尾段（最后极点 → 当前极值）不是一条结构连线：若把它当基准，
  // 回归区间会被压成「最后极点..asOf」这一小截（002269 日线 K0 只剩 12 根），
  // 图上几乎看不见。因此开口段只作兜底，真正的基准取最后一条结构线。
  int? tipLo;
  int? tipHi;
  void takeTip(int a, int b) {
    final l = a <= b ? a : b;
    final h = a <= b ? b : a;
    if (tipHi == null || h >= tipHi!) {
      tipLo = l;
      tipHi = h;
    }
  }

  for (final l in computeDisplayBuildingLines(
    bars: bars,
    asOf: asOf,
    virtualUnits: virtualUnits,
    frozenIdx: frozenIdx,
    levelConfirms: bundle.confirms,
    liveJudgments: liveJudgments,
    displayFrames: displayFrames,
    poleUnits: poleUnits,
    refineUnitEndpointToFirstBar: true,
  )) {
    if (l.isOpenTip) {
      takeTip(l.begin.barIdx, l.end.barIdx);
      continue;
    }
    take(l.begin.barIdx, l.end.barIdx);
  }
  if (lo == null || hi == null) {
    lo = tipLo;
    hi = tipHi;
  }

  if (lo == null || hi == null) return null;
  final end = hi! > asOf ? asOf : hi!;
  if (end <= lo!) return null;
  return (x1: lo!, x2: end);
}

/// as-of 前末次 N 段分型确认（TOP/BOTTOM）。
LevelConfirm? lastLevelConfirmAt(List<LevelConfirm> confirms, int asOf) {
  LevelConfirm? last;
  for (final c in confirms) {
    if (c.x > asOf) break;
    if (c.fx == 'TOP' || c.fx == 'BOTTOM') last = c;
  }
  return last;
}

/// as-of 构建中 N 段方向：当步快照进行中单元优先，否则取末次确认反向。
int buildingLevelDirAt({
  required List<LevelBundle> levels,
  required List<BarCrosshairFeature> barFeatures,
  required int level,
  required int asOf,
}) {
  if (level < 0) return 0;
  final bundle = _bundleAtStructureLevel(levels, level);
  if (bundle == null) return 0;

  LevelSnap? snap;
  if (asOf < barFeatures.length && barFeatures[asOf].idx == asOf) {
    for (final ls in barFeatures[asOf].levels) {
      if (ls.level == level) {
        snap = ls;
        break;
      }
    }
  }
  if (snap != null && snap.unitIdx != null && snap.unitDir != 0) {
    final frozen = asOfLevelSegments(levels: levels, level: level, asOf: asOf);
    final contained = frozen.any(
      (s) => s.idx == snap!.unitIdx && s.endConfirmX <= asOf,
    );
    if (!contained) return snap.unitDir;
  }

  final last = lastLevelConfirmAt(bundle.confirms, asOf);
  if (last == null) return 0;
  return last.fx == 'BOTTOM' ? 1 : -1;
}

/// K0连线确认前展示用默认 K1 bar：首根 K → asOf 末 K（仅 pending 策略；纯展示）。
/// 2026-12-25 首根 idx=0 无影线包络口径：高/低=区间真实极值，开/收=两端极值，
/// 方向按最低/最高谁先出现（同根兜底阳线）。
K1Bar? preConfirmDefaultK1Bar(List<KlineBar> bars, int endBarX) {
  if (bars.isEmpty || endBarX < 0 || endBarX >= bars.length) return null;
  var hi = double.negativeInfinity;
  var lo = double.infinity;
  for (var i = 0; i <= endBarX; i++) {
    if (bars[i].high > hi) hi = bars[i].high;
    if (bars[i].low < lo) lo = bars[i].low;
  }
  final dir = preFirstExtremeOrderDir(bars, 0, endBarX);
  return K1Bar(
    idx: 0,
    dir: dir,
    x1: 0,
    x2: endBarX,
    open: dir > 0 ? lo : hi,
    high: hi,
    low: lo,
    close: dir > 0 ? hi : lo,
    confirmX: endBarX,
  );
}

/// 十字线 as-of K1 bar 列表：已冻结段（Rust 冻结时算好 OHLC，查表）+ 可选当步进行中 K0连线。
/// [includeBuilding]：展示轨（主图 K1 bar / K1合并）可含进行中；永久结构仍只认冻结。
List<K1Bar> asOfK1Bars({
  required List<KlineBar> bars,
  required List<LevelBundle> levels,
  required List<BarCrosshairFeature> barFeatures,
  required String defaultK0Policy,
  required int asOf,
  bool includeBuilding = true,
}) {
  if (bars.isEmpty) return const [];
  final bx = asOf.clamp(0, bars.length - 1);

  // 方案B：K0连线 = structure level==0
  final l0 = _bundleAtStructureLevel(levels, 0);
  final frozen = <K1Bar>[];
  if (l0 != null) {
    for (final s in l0.segments) {
      if (s.endConfirmX > bx) continue;
      final x1 = s.beginPoleX < s.endPoleX ? s.beginPoleX : s.endPoleX;
      final x2 = s.beginPoleX > s.endPoleX ? s.beginPoleX : s.endPoleX;
      frozen.add(K1Bar(
        idx: s.idx,
        dir: s.dir,
        x1: x1,
        x2: x2,
        open: s.open,
        high: s.high,
        low: s.low,
        close: s.close,
        confirmX: s.endConfirmX,
      ));
    }
  }

  // 当步快照（逐K当下冻结）：进行中 K0连线或刚冻结首根（level==0）
  LevelSnap? snap;
  if (bx < barFeatures.length && barFeatures[bx].idx == bx) {
    for (final ls in barFeatures[bx].levels) {
      if (ls.level == 0) {
        snap = ls;
        break;
      }
    }
  } else {
    for (final f in barFeatures) {
      if (f.idx != bx) continue;
      for (final ls in f.levels) {
        if (ls.level == 0) {
          snap = ls;
          break;
        }
      }
      if (snap != null) break;
    }
  }

  final unitIdx = snap?.unitIdx;
  if (unitIdx == null) {
    // 首K0连线确认前：pending 策略给默认 K1 bar 展示
    if (defaultK0Policy == 'pending' && frozen.isEmpty) {
      final d = preConfirmDefaultK1Bar(bars, bx);
      if (d != null) frozen.add(d);
    }
    return frozen;
  }

  if (!includeBuilding) return frozen;

  // 快照单元未包含在冻结列表 → 追加进行中 K0连线（unit_x 区间与 OHLC 均来自快照）
  final s = snap!;
  final contained = frozen.any((v) => v.idx == unitIdx && v.x2 >= s.unitX2);
  if (!contained && s.unitX1 >= 0 && s.unitX2 >= s.unitX1) {
    frozen.add(K1Bar(
      idx: unitIdx,
      dir: s.unitDir,
      x1: s.unitX1,
      x2: s.unitX2,
      open: s.unitOpen,
      high: s.unitHigh,
      low: s.unitLow,
      close: s.unitClose,
      confirmX: bx,
    ));
  }
  return frozen;
}

/// LevelUnitBar → 展示用虚拟 K1 bar（与 Rust `unit_to_virtual_bar` 同口径）。
K1Bar levelUnitToK1Bar(LevelUnitBar u) {
  final x1 = u.x1 < u.x2 ? u.x1 : u.x2;
  final x2 = u.x1 > u.x2 ? u.x1 : u.x2;
  return K1Bar(
    idx: u.idx,
    dir: u.dir,
    x1: x1,
    x2: x2,
    open: u.open,
    high: u.high,
    low: u.low,
    close: u.close,
    confirmX: u.confirmX,
  );
}

/// LevelSegmentN → 展示用虚拟 K1 bar（与 Rust `segment_to_virtual_bar` 同口径）。
K1Bar levelSegmentToK1Bar(LevelSegmentN s) {
  final x1 = s.beginPoleX < s.endPoleX ? s.beginPoleX : s.endPoleX;
  final x2 = s.beginPoleX > s.endPoleX ? s.beginPoleX : s.endPoleX;
  return K1Bar(
    idx: s.idx,
    dir: s.dir,
    x1: x1,
    x2: x2,
    open: s.open,
    high: s.high,
    low: s.low,
    close: s.close,
    confirmX: s.endConfirmX,
  );
}

/// 单层展示轨虚拟单元：unitBars + active（或 pending），与 Rust `build_level_virtual_units` 同构。
List<K1Bar> levelBundleVirtualK1Bars(LevelBundle bundle) {
  final v = bundle.unitBars.map(levelUnitToK1Bar).toList();
  final active = bundle.activeUnit;
  if (active != null) {
    final last = v.isEmpty ? null : v.last;
    if (last == null ||
        active.idx != last.idx ||
        active.x2 != last.x2 ||
        active.high != last.high ||
        active.low != last.low) {
      if (last != null && active.idx == last.idx) {
        v[v.length - 1] = levelUnitToK1Bar(active);
      } else {
        v.add(levelUnitToK1Bar(active));
      }
    }
  } else if (bundle.segmentPolicy == 'pending' && bundle.pendingUnit != null) {
    v.add(levelUnitToK1Bar(bundle.pendingUnit!));
  }
  return v;
}

/// Kn 窗口「K 蜡烛展示轨」的首分型框口径（**仅蜡烛**，不动合并框、不动连线）。
///
/// 首分型确认后，引擎会把首分型前的种子组冻结成一颗**单根等值单元**
/// （`x1 == x2`、OHLC 全等），画出来只是一根 1px 针，看起来「K1 蜡烛消失了」。
/// 而该层真正有形的第一段其实是**首分型框** `[fx1..fx2]`。
///
/// 这里把开头那颗退化单元换成首分型框整体（高/低取区间极值），紧随其后的单元
/// 左端夹到 `fx2`、高/低按夹后区间重算——结果就是：
/// 首根 = 首分型框，第二根 = 框右端起到当步，随 asOf 右移。
///
/// 合并框与连线仍用**未变换**的单元列表（保持已确认的下沿口径不变）。
///
/// 全层同构：K1 / K2 / … / Kn 的窗口蜡烛都走这一条，禁止层级特例。
List<K1Bar> boxedFirstFractalCandleBars({
  required List<K1Bar> units,
  required List<KlineBar> bars,
  required int firstFractalX1,
  required int firstFractalX2,
  required int asOf,
}) {
  if (units.isEmpty || bars.isEmpty) return units;
  if (firstFractalX2 < firstFractalX1 || firstFractalX1 < 0) return units;
  final head = units.first;
  // 只处理「退化种子单元」：单根、跨度 0，且落在首分型框内。
  if (head.x1 != head.x2) return units;
  if (head.x2 < firstFractalX1 || head.x2 > firstFractalX2) return units;

  final out = <K1Bar>[];
  final boxRaw = _rangeK1Bar(
    bars,
    x1: firstFractalX1,
    x2: firstFractalX2,
    idx: head.idx,
    dir: head.dir,
  );
  if (boxRaw == null) return units;
  // 2026-12-25 首根 idx=0 无影线包络口径：高/低=首分型框内真实极值，开/收=两端极值。
  final boxDir = head.dir == 0
      ? preFirstExtremeOrderDir(bars, firstFractalX1, firstFractalX2)
      : head.dir;
  final box = K1Bar(
    idx: boxRaw.idx,
    dir: boxDir,
    x1: boxRaw.x1,
    x2: boxRaw.x2,
    open: boxDir > 0 ? boxRaw.low : boxRaw.high,
    high: boxRaw.high,
    low: boxRaw.low,
    close: boxDir > 0 ? boxRaw.high : boxRaw.low,
    confirmX: boxRaw.confirmX,
  );
  out.add(box);
  for (final u in units.skip(1)) {
    // 与首分型框完全重合/落在框内的后续单元已由首框覆盖，直接丢弃；
    // 不能再裁成 [fx2..fx2] 的零跨度鬼单元（300949 idx71 K3 的 47..47）。
    if (u.x1 >= firstFractalX1 && u.x2 <= firstFractalX2) continue;
    final trimmed = u.x1 < firstFractalX2;
    final nx1 = trimmed ? firstFractalX2 : u.x1;
    final nx2 = u.x2 < nx1 ? nx1 : u.x2;
    if (trimmed && nx2 <= nx1) continue;
    final reb = _rangeK1Bar(
      bars,
      x1: nx1,
      x2: nx2,
      idx: u.idx,
      dir: u.dir,
    );
    if (reb == null) continue;
    if (!trimmed || u.x1 == nx1) {
      out.add(reb);
      continue;
    }
    // 被首分型框裁掉左段的单元：只裁 x 跨度，开价必须保留原单元的开价
    // （= 上一层首分型的极值：下降段取顶分型最高、上升段取底分型最低）。
    // 否则 x3..4 重算会把开价顶成 10.19，第二根动态 K 就丢了 10.22 的顶。
    // 上下沿同时把开价包进来，保证 OHLC 自洽；全层同构，Kn 同走这一条。
    final hi = reb.high > u.open ? reb.high : u.open;
    final lo = reb.low < u.open ? reb.low : u.open;
    out.add(K1Bar(
      idx: reb.idx,
      dir: reb.dir,
      x1: reb.x1,
      x2: reb.x2,
      open: u.open,
      high: hi,
      low: lo,
      close: reb.close,
      confirmX: reb.confirmX,
    ));
  }

  // 当步仍在首分型框右侧延伸时补一根进行中动态单元（「K1 idx=1 动态 K」）。
  // 场景：首分型刚确认那一步，引擎快照的当步单元还是「刚冻结的退化 0..0」，
  // `asOfLevelVirtualK1Bars` 会认为已包含而不再追加进行中单元 → 若不补，
  // 该步只有首分型框一根 K，右侧这一段就凭空消失了。
  final lastX2 = out.last.x2;
  if (asOf > lastX2) {
    final tailX1 = lastX2 < firstFractalX2 ? firstFractalX2 : lastX2;
    final tail = _rangeK1Bar(
      bars,
      x1: tailX1,
      x2: asOf,
      idx: out.last.idx + 1,
      dir: out.last.dir,
    );
    if (tail != null) {
      if (tailX1 == firstFractalX2) {
        // 紧接首分型框之后的第一根动态 K：开价取首分型框收尾极值（= box.close，
        // 与 idx=0 无影线包络口径同源），2026-12-26 A1 起同样保持无上下影线包络。
        final startPrice = box.close;
        final up = tail.dir >= 0;
        final hi = up
            ? (tail.high > startPrice ? tail.high : startPrice)
            : startPrice;
        final lo = up
            ? startPrice
            : (tail.low < startPrice ? tail.low : startPrice);
        final close = up ? hi : lo;
        out.add(K1Bar(
          idx: tail.idx,
          dir: tail.dir,
          x1: tail.x1,
          x2: tail.x2,
          open: startPrice,
          high: hi,
          low: lo,
          close: close,
          confirmX: tail.confirmX,
        ));
      } else {
        out.add(tail);
      }
    }
  }
  return out;
}

/// 区间 [x1..x2] 的展示用 K1 bar：高/低取区间极值，开=首根开、收=末根收。
/// 不套合并框的「高高/低低」。
K1Bar? _rangeK1Bar(
  List<KlineBar> bars, {
  required int x1,
  required int x2,
  required int idx,
  required int dir,
}) {
  KlineBar? first;
  KlineBar? last;
  var hi = double.negativeInfinity;
  var lo = double.infinity;
  for (final b in bars) {
    if (b.idx < x1 || b.idx > x2) continue;
    first ??= b;
    last = b;
    if (b.high > hi) hi = b.high;
    if (b.low < lo) lo = b.low;
  }
  if (first == null || last == null) return null;
  return K1Bar(
    idx: idx,
    dir: dir,
    x1: x1,
    x2: x2,
    open: first.open,
    high: hi,
    low: lo,
    close: last.close,
    confirmX: x2,
  );
}

/// as-of 展示轨虚拟单元（全层同构）：冻结段 + 可选当步进行中（LevelSnap）。
///
/// [includePreAnchor]：是否把「预锚动态单元」计入。预锚单元主要服务下一窗口的
/// K 蜡烛/合并框（以及虚拟K、采样钟、中枢/买卖点）；本层「构建中连线」在
/// 层级早生成开启时也按它补首分型前虚线（2026-11-06 口径：升段取区间内
/// 首次最低 low → 首次最高 high），相邻比例与回归基准仍必须传 false，
/// 否则该层还没有任何确认段时会多出一条基准/子线。
List<K1Bar> asOfLevelVirtualK1Bars({
  required List<LevelBundle> levels,
  required List<BarCrosshairFeature> barFeatures,
  required int level,
  required int asOf,
  bool includeBuilding = true,
  bool includePreAnchor = true,
}) {
  // 方案B：按 lv.level==level 查找，允许 level==0
  if (level < 0) return const [];
  final bundle = _bundleAtStructureLevel(levels, level);
  if (bundle == null) return const [];
  final frozen = asOfLevelSegments(levels: levels, level: level, asOf: asOf)
      .map(levelSegmentToK1Bar)
      .toList();

  LevelSnap? snap;
  if (asOf < barFeatures.length && barFeatures[asOf].idx == asOf) {
    for (final ls in barFeatures[asOf].levels) {
      if (ls.level == level) {
        snap = ls;
        break;
      }
    }
  } else {
    for (final f in barFeatures) {
      if (f.idx != asOf) continue;
      for (final ls in f.levels) {
        if (ls.level == level) {
          snap = ls;
          break;
        }
      }
      if (snap != null) break;
    }
  }

  final unitIdx = snap?.unitIdx;
  if (unitIdx == null) {
    if (bundle.segmentPolicy == 'pending' &&
        frozen.isEmpty &&
        bundle.pendingUnit != null &&
        includeBuilding) {
      return [levelUnitToK1Bar(bundle.pendingUnit!)];
    }
    return frozen;
  }
  if (!includeBuilding) return frozen;

  final s = snap!;
  // 预锚动态单元 = 该层此刻还没有任何确认段时的“演化中首段”。
  // 它只给下一窗口当 K 蜡烛（快照 unit_*），不能当成本层构建中段喂给连线。
  if (!includePreAnchor && frozen.isEmpty) return frozen;
  final contained = frozen.any((v) => v.idx == unitIdx && v.x2 >= s.unitX2);
  if (!contained && s.unitX1 >= 0 && s.unitX2 >= s.unitX1) {
    frozen.add(K1Bar(
      idx: unitIdx,
      dir: s.unitDir,
      x1: s.unitX1,
      x2: s.unitX2,
      open: s.unitOpen,
      high: s.unitHigh,
      low: s.unitLow,
      close: s.unitClose,
      confirmX: asOf,
    ));
  }
  return frozen;
}

/// 首分型前：由父层（Kn-1）首框生成子层（Kn）动态 K（全层同构，2026-11-19）。
///
/// 规则：
/// - 父层首框存在 → 子层首根动态 K = 首框固定映射：
///   2026-12-25 起统一无影线包络口径：高/低=首框内真实极值（不取框沿），
///   开/收=两端真实极值；首分型前方向按最低/最高谁先出现（同根兜底阳线），
///   已盖 TOP/BOTTOM 章时按章方向（TOP 阳 / BOTTOM 阴）；
/// - 父层首框 `fx` 为 `TOP` / `BOTTOM`（两元素章）→ 子层再生成第二根：
///   顶「首框最高 → 当前最低」/ 底「首框最低 → 当前最高」；
/// - 第二根只给当前区间，极值端点每步按 `asOf` 更新（不回写历史）。
///
/// 动态 K 不下传：本函数只算「父→子」一层，调用方不得拿它的结果再当父层。
List<K1Bar> buildPreFirstDynamicK1Bars({
  required List<KlineBar> bars,
  required List<KlineCombineFrame> parentFrames,
  required int asOf,
}) {
  if (parentFrames.isEmpty || bars.isEmpty) return const [];
  final first = parentFrames.first;
  final x1 = first.x1 < 0 ? 0 : first.x1;
  final x2 = first.x2 < 0
      ? 0
      : (first.x2 >= bars.length ? bars.length - 1 : first.x2);
  if (x1 > x2 || x1 >= bars.length) return const [];

  // 首合并框仅单个（AGENTS「首分型前动态 K」第 2 条 · 全层同构）：
  // 首框里只有 1 根 K（真单根，或并框时标记 firstBoxWasSingle）且已出二元素章时，
  // 只生成 idx=0 且保持动态，不生成 idx=1；价格取第一条构建虚线的两个端点：
  // 顶 = 首根最高 → 其后到 asOf 的最低；底 = 首根最低 → 其后到 asOf 的最高。
  // 2026-12-25 无影线口径：开=起点价、收=终点（反向极值），高/低=两端价包络。
  final singleFx = first.fx == 'TOP' || first.fx == 'BOTTOM';
  if (singleFx && (x1 == x2 || first.firstBoxWasSingle)) {
    final top = first.fx == 'TOP';
    final from = x2 > x1 ? x2 : x1 + 1;
    int? endIdx;
    var endPrice = top ? double.infinity : double.negativeInfinity;
    for (var i = from; i <= asOf && i < bars.length; i++) {
      final v = top ? bars[i].low : bars[i].high;
      if (top ? v < endPrice : v > endPrice) {
        endPrice = v;
        endIdx = i;
      }
    }
    if (endIdx == null) return const [];
    final beginPrice = top ? bars[x1].high : bars[x1].low;
    final hi = beginPrice > endPrice ? beginPrice : endPrice;
    final lo = beginPrice < endPrice ? beginPrice : endPrice;
    // 末根进行中 K 的右端必须跟到当前根（全层同构；与下方两根分支、单根首框统一）。
    final endX = endIdx > asOf ? endIdx : asOf;
    return [
      K1Bar(
        idx: 0,
        dir: endPrice > beginPrice ? 1 : (endPrice < beginPrice ? -1 : (top ? -1 : 1)),
        x1: x1,
        x2: endX,
        open: beginPrice,
        high: hi,
        low: lo,
        close: endPrice,
        confirmX: asOf + 1,
      ),
    ];
  }

  // 2026-12-25 首根 idx=0 无影线包络口径：
  // 高/低 = 首框内原始 K 真实极值（不取高高/低低框沿）；
  // 开/收 = 两端真实极值；已盖章按章方向，未盖章按最低/最高谁先出现（同根兜底阳线）。
  var hi = double.negativeInfinity;
  var lo = double.infinity;
  for (var i = x1; i <= x2; i++) {
    if (bars[i].high > hi) hi = bars[i].high;
    if (bars[i].low < lo) lo = bars[i].low;
  }
  final int headDir;
  if (singleFx) {
    headDir = first.fx == 'TOP' ? 1 : -1;
  } else {
    headDir = preFirstExtremeOrderDir(bars, x1, x2);
  }
  final head = K1Bar(
    idx: 0,
    dir: headDir,
    x1: x1,
    x2: x2,
    open: headDir > 0 ? lo : hi,
    high: hi,
    low: lo,
    close: headDir > 0 ? hi : lo,
    confirmX: asOf,
  );

  final fx = first.fx;
  if (fx != 'TOP' && fx != 'BOTTOM') return [head];

  // 第二根：顶分型向下找当前最低；底分型向上找当前最高。
  int? extremeIdx;
  double? extremePrice;
  if (fx == 'TOP') {
    var low = double.infinity;
    for (var i = x2; i <= asOf && i < bars.length; i++) {
      if (bars[i].low < low) {
        low = bars[i].low;
        extremeIdx = i;
      }
    }
    if (low.isFinite) extremePrice = low;
  } else {
    var high = double.negativeInfinity;
    for (var i = x2; i <= asOf && i < bars.length; i++) {
      if (bars[i].high > high) {
        high = bars[i].high;
        extremeIdx = i;
      }
    }
    if (high.isFinite) extremePrice = high;
  }
  if (extremeIdx == null || extremePrice == null) return [head];

  // 末根进行中 K 的右端必须跟到当前根（2026-12-11 用户确认）：
  // 跨度停在「极值所在 K」会让本层末根落在过去的日期，与 K0 / K1 的时间线错开。
  final endX = extremeIdx > asOf ? extremeIdx : asOf;
  return [
    head,
    K1Bar(
      idx: 1,
      dir: fx == 'TOP' ? -1 : 1,
      x1: x2,
      x2: endX,
      open: fx == 'TOP' ? first.high : first.low,
      high: fx == 'TOP' ? first.high : extremePrice,
      low: fx == 'TOP' ? extremePrice : first.low,
      close: extremePrice,
      confirmX: asOf,
    ),
  ];
}

/// 区间 [x1, x2] 内原始 K 的真实极值：[high] 为真取最高价，否则取最低价；同价取首次出现那根。
({int idx, double price})? preFirstTrueExtreme(
  List<KlineBar> bars,
  int x1,
  int x2, {
  required bool high,
}) {
  if (bars.isEmpty) return null;
  final a = x1 < 0 ? 0 : x1;
  final b = x2 >= bars.length ? bars.length - 1 : x2;
  if (a > b || a >= bars.length) return null;
  var idx = a;
  var price = high ? bars[a].high : bars[a].low;
  for (var i = a + 1; i <= b; i++) {
    final p = high ? bars[i].high : bars[i].low;
    if (high ? p > price : p < price) {
      price = p;
      idx = i;
    }
  }
  return (idx: idx, price: price);
}

bool _preFirstFxStamped(String fx) => fx == 'TOP' || fx == 'BOTTOM';

/// 首分型前「按区间真实最高/最低谁先出现」定开收方向：
/// 先低后高 → 阳（dir=1）；先高后低 → 阴（dir=-1）；同根兜底阳线。
int preFirstExtremeOrderDir(List<KlineBar> bars, int x1, int x2) {
  if (bars.isEmpty || x2 < x1) return 1;
  final a = x1 < 0 ? 0 : x1;
  final b = x2 >= bars.length ? bars.length - 1 : x2;
  if (a > b || a >= bars.length) return 1;
  var hi = double.negativeInfinity;
  var lo = double.infinity;
  for (var i = a; i <= b; i++) {
    if (bars[i].high > hi) hi = bars[i].high;
    if (bars[i].low < lo) lo = bars[i].low;
  }
  var firstHi = -1;
  var firstLo = -1;
  for (var i = a; i <= b; i++) {
    if (firstHi < 0 && (bars[i].high - hi).abs() < 1e-9) firstHi = i;
    if (firstLo < 0 && (bars[i].low - lo).abs() < 1e-9) firstLo = i;
  }
  if (firstHi >= 0 && firstLo >= 0 && firstHi < firstLo) return -1;
  return 1;
}

/// 上一层首框是否「只有 1 根」：按首框里的**单元数**算（K1 看 K0 原始 K 根数，
/// K2 看 K1 根数……），不按 K0 跨度；并框时被并进来的首框只有 1 根也算。
bool preFirstHeadIsSingle(KlineCombineFrame head) =>
    head.count <= 1 || head.firstBoxWasSingle;

/// 上一层首框内 K 合成一根（全层同构 · 2026-11-26 用户确认；2026-12-25 首根 idx=0 无影线口径）。
///
/// 高/低 = 框内原始 K 的**真实**最高/最低（不取高高/低低框沿）；
/// 开/收 = 两端真实极值：已盖 TOP/BOTTOM 章按章方向（TOP → 开=低、收=高；BOTTOM 镜像），
/// 未盖章按最低/最高谁先出现定（同根兜底阳线）；[open]/[close] 形参仅为兼容旧调用保留、已不参与取价。
/// [confirmed] 为假 → 动态（confirmX=asOf+1，外框虚线）；为真 → 确认（实线）。
/// 首框跨度只有 1 根 K0 时返回 null。
K1Bar? buildPreFirstHeadComposite({
  required List<KlineBar> bars,
  required KlineCombineFrame parentHead,
  required int asOf,
  required bool confirmed,
  double? open,
  double? close,
  /// 首框内第一根父层单元 u0 的右沿 K0 序号（K0→K1 为 null，按首根 K0 即 x1）。
  int? firstParentUnitX2,
}) {
  if (bars.isEmpty) return null;
  final x1 = parentHead.x1 < 0 ? 0 : parentHead.x1;
  final x2 =
      parentHead.x2 >= bars.length ? bars.length - 1 : parentHead.x2;
  if (x2 <= x1) return null;
  var high = bars[x1].high;
  var low = bars[x1].low;
  for (var i = x1 + 1; i <= x2; i++) {
    if (bars[i].high > high) high = bars[i].high;
    if (bars[i].low < low) low = bars[i].low;
  }
  final firstUnitEnd = firstParentUnitX2 ?? x1;
  final int dir;
  int spanX2 = x2;
  if (parentHead.fx == 'TOP') {
    dir = 1;
    final pole = preFirstTrueExtreme(bars, x1, x2, high: true);
    if (pole != null) {
      // 2026-12-26 用户确认（真正全层同构）：
      // 二元素分型成立时，按父层首根单元 u0（[x1..firstUnitEnd]）判定构建线起点是否落在首 K 上；
      // 落在 u0 内（含 K0 的 pole.idx == x1 与 Kn>=1 的 300418 K1 idx=0 [0..12]）即取消首框合成；
      // 否则 H/L 仍扫 [x1..x2] 全框真实极值，但时间跨度右沿调节到 pole.idx。
      if (pole.idx >= x1 && pole.idx <= firstUnitEnd) return null;
      spanX2 = pole.idx;
    }
  } else if (parentHead.fx == 'BOTTOM') {
    dir = -1;
    final pole = preFirstTrueExtreme(bars, x1, x2, high: false);
    if (pole != null) {
      if (pole.idx >= x1 && pole.idx <= firstUnitEnd) return null;
      spanX2 = pole.idx;
    }
  } else {
    dir = preFirstExtremeOrderDir(bars, x1, x2);
  }
  return K1Bar(
    idx: 0,
    dir: dir,
    x1: x1,
    x2: spanX2,
    open: dir > 0 ? low : high,
    high: high,
    low: low,
    close: dir > 0 ? high : low,
    confirmX: confirmed ? asOf : asOf + 1,
  );
}

/// 首框只有 1 根且已盖二元素章：idx=0 = 第一条构建中虚线（首连线）的两端——
/// 首框内分型极点 → 其后到 asOf 的反向极值（首次）。虚线还没出现返回 null。
/// 2026-12-25 无影线口径：开=起点价（首框极点）、收=终点价（反向极值），高/低=两端价包络；
/// [close] 形参仅为兼容旧调用保留、已不参与取价。
K1Bar? buildPreFirstSingleHeadBar({
  required List<KlineBar> bars,
  required KlineCombineFrame head,
  required int asOf,
  double? close,
}) {
  if (!_preFirstFxStamped(head.fx)) return null;
  final top = head.fx == 'TOP';
  final begin = preFirstTrueExtreme(bars, head.x1, head.x2, high: top);
  final end = preFirstTrueExtreme(bars, head.x2 + 1, asOf, high: !top);
  if (begin == null || end == null) return null;
  final hi = begin.price > end.price ? begin.price : end.price;
  final lo = begin.price < end.price ? begin.price : end.price;
  // 末根进行中 K 的右端必须跟到当前根（2026-12-11 用户确认），不能停在极值那根。
  final endX = end.idx > asOf ? end.idx : asOf;
  return K1Bar(
    idx: 0,
    dir: end.price > begin.price
        ? 1
        : (end.price < begin.price ? -1 : (top ? -1 : 1)),
    x1: begin.idx,
    x2: endX,
    open: begin.price,
    high: hi,
    low: lo,
    close: end.price,
    confirmX: asOf + 1,
  );
}

/// 首框单根 + 右组盖章：切两段（2026-12-14 用户明确 · 全层同构）。
///
/// 首框单根自身宽度为零，idx=0 原本只能是「首框极点 → asOf 反向极值」的开口射线；
/// 右组（首框右侧下一只盖章框，中间 UNKNOWN 框不算段）盖上顶/底章后，本层改切两段：
/// - idx=0 = 首框极点 → 右组极值（confirmX=asOf，实线）；
/// - idx=1 = 右组极值 → 之后到 asOf 的方向极值（动态，x2 跟到 asOf）。
/// 右组未盖章返回 null，调用方仍走 [buildPreFirstSingleHeadBar]（开口射线，不切段）。
List<K1Bar>? buildPreFirstSingleHeadSplit({
  required List<KlineBar> bars,
  required List<KlineCombineFrame> parentFrames,
  required int asOf,
  /// 上一层最新一根 K 的收盘（含动态），作 idx=1 动态段的收盘，夹在高低内。
  double? close,
}) {
  if (bars.isEmpty || parentFrames.length < 2 || asOf < 0) return null;
  final head = parentFrames.first;
  if (!preFirstHeadIsSingle(head) || !_preFirstFxStamped(head.fx)) {
    return null;
  }
  KlineCombineFrame? right;
  for (var i = 1; i < parentFrames.length; i++) {
    if (_preFirstFxStamped(parentFrames[i].fx)) {
      right = parentFrames[i];
      break;
    }
  }
  if (right == null) return null;
  final top = head.fx == 'TOP';
  final begin = preFirstTrueExtreme(bars, head.x1, head.x2, high: top);
  final rStart = right.x1 > head.x2 ? right.x1 : head.x2;
  final end = preFirstTrueExtreme(bars, rStart, right.x2, high: !top);
  if (begin == null || end == null) return null;
  final hi0 = begin.price > end.price ? begin.price : end.price;
  final lo0 = begin.price < end.price ? begin.price : end.price;
  final head0 = K1Bar(
    idx: 0,
    dir: top ? -1 : 1,
    x1: begin.idx,
    x2: end.idx,
    open: begin.price,
    high: hi0,
    low: lo0,
    close: end.price,
    confirmX: asOf,
  );
  final out = <K1Bar>[head0];
  // idx=1：右组极值 → 之后到 asOf 的方向极值（顶后向上取最高、底后向下取最低）。
  if (end.idx < asOf) {
    final tail = preFirstTrueExtreme(bars, end.idx + 1, asOf, high: top);
    if (tail != null && tail.idx > end.idx) {
      final hi1 = end.price > tail.price ? end.price : tail.price;
      final lo1 = end.price < tail.price ? end.price : tail.price;
      // 2026-12-26 A1 用户确认：Kn>0 动态尾段统一无上下影线包络，
      // 开=起点极值、收=当前方向极值；[close] 形参仅为兼容旧调用保留。
      out.add(
        K1Bar(
          idx: 1,
          dir: top ? 1 : -1,
          x1: end.idx,
          x2: asOf,
          open: end.price,
          high: hi1,
          low: lo1,
          close: tail.price,
          confirmX: asOf + 1,
        ),
      );
    }
  }
  return out;
}

/// idx=1（全层同构 · 2026-11-26 用户确认）：上一层首框多于 1 根且已盖二元素章时生成。
/// - 价位：首框内真实极值 → 右组内真实反向极值；
/// - 时间：从**首框右端**起（首根不压缩），到右组极值所在 K；
/// - 右组盖上顶/底章前动态（confirmX=asOf+1），盖章后终点定住（confirmX=终点）。
K1Bar? buildPreFirstSecondBar({
  required List<KlineBar> bars,
  required List<KlineCombineFrame> parentFrames,
  required int asOf,
  /// 上一窗口最新一根 K 的收盘（含动态，2026-12-07 用户明确 · 全层同构）。
  /// 仅右组未盖章（idx=1 动态）时生效，夹在 idx=1 的高低内；右组盖章后 idx=1 已是实线，
  /// 收盘定住为右组极值价，不再随上一层变化。不传则取右组极值价（原口径）。
  double? close,
}) {
  if (bars.isEmpty || parentFrames.length < 2) return null;
  final first = parentFrames.first;
  final right = parentFrames[1];
  if (preFirstHeadIsSingle(first) || !_preFirstFxStamped(first.fx)) {
    return null;
  }
  final top = first.fx == 'TOP';
  final pole = preFirstTrueExtreme(bars, first.x1, first.x2, high: top);
  // 2026-12-26 用户确认（全层同构）：
  // 二元素分型成立时，起点从首框极点 pole.idx 起（不再从首框右端 first.x2 起）；
  // 终点扫描从 pole.idx 起至 rightFixed ? right.x2 : asOf。
  final x1 = pole?.idx ?? (first.x2 >= bars.length ? bars.length - 1 : first.x2);
  final rightFixed = _preFirstFxStamped(right.fx);
  final rStart = x1;
  var rangeEnd = rightFixed ? right.x2 : asOf;
  if (rangeEnd >= bars.length) rangeEnd = bars.length - 1;
  final end = preFirstTrueExtreme(bars, rStart, rangeEnd, high: !top);
  if (pole == null || end == null) return null;
  var xEnd = end.idx;
  if (!rightFixed && rangeEnd > xEnd) xEnd = rangeEnd;
  // 2026-12-26 方案 1 用户确认（与 Rust pipeline.rs 同源，全层同构）：
  // 右组反向极值落在首框交界根（xEnd <= x1）时不再丢弃 idx=1（否则会吞掉上一层
  // 第一条连线），而是依次把右端延到右组框右沿 right.x2 / asOf，保证非零跨度。
  var x2 = xEnd;
  if (x2 <= x1) {
    if (right.x2 > x1) {
      x2 = right.x2 >= bars.length ? bars.length - 1 : right.x2;
    }
    if (x2 <= x1) {
      final safeAsOf = asOf >= bars.length ? bars.length - 1 : asOf;
      if (safeAsOf > x1) x2 = safeAsOf;
    }
  }
  if (x2 <= x1) return null;
  final hi = pole.price > end.price ? pole.price : end.price;
  final lo = pole.price < end.price ? pole.price : end.price;
  // 2026-12-26 A1 用户确认：Kn>0 动态尾段统一无上下影线包络，
  // 开=起点极值、收=当前方向极值；[close] 形参仅为兼容旧调用保留。
  return K1Bar(
    idx: 1,
    dir: top ? -1 : 1,
    x1: x1,
    x2: x2,
    open: pole.price,
    high: hi,
    low: lo,
    close: end.price,
    confirmX: rightFixed ? end.idx : asOf + 1,
  );
}

/// 首分型前各层统一取轨（全层同构 · 2026-11-26 用户确认）。
///
/// 窗口 Kn 只看上一层**画面上的合并框** [parentFrames]；K1/K2/…/Kn、单图/子窗口、
/// K 线与合并框都从这里取，不再分层各写一套。
/// - 上一层没有框，或首框只有 1 根且未盖章 → `[]`（本层不出生）；
/// - 首框只有 1 根且已盖章 → 右组未盖章时只有 idx=0（开口射线，动态；收 = 上一层最新一根 K 的收盘 [tailClose]）；
///   右组盖章后切两段：idx=0 定住实线 + idx=1 动态（[buildPreFirstSingleHeadSplit]）；
/// - 首框多于 1 根、未盖章 → idx=0 = 首框合成（真实高低），动态；
/// - 首框多于 1 根、已盖章 → idx=0 转确认 + idx=1 + [legs]（续接腿 idx≥2）。
List<K1Bar> buildPreFirstUnifiedUnits({
  required List<KlineBar> bars,
  required List<KlineCombineFrame> parentFrames,
  required int asOf,
  double? headOpen,
  double? headClose,
  double? tailClose,
  int? firstParentUnitX2,
  List<K1Bar> legs = const [],
}) {
  if (parentFrames.isEmpty || bars.isEmpty || asOf < 0) return const [];
  final head = parentFrames.first;
  if (preFirstHeadIsSingle(head)) {
    // 右组盖章后才切两段（2026-12-14 用户明确 · 全层同构）；未盖章仍走开口射线。
    final split = buildPreFirstSingleHeadSplit(
      bars: bars,
      parentFrames: parentFrames,
      asOf: asOf,
      close: tailClose,
    );
    if (split != null) return split;
    final b = buildPreFirstSingleHeadBar(
      bars: bars,
      head: head,
      asOf: asOf,
      close: tailClose,
    );
    return b == null ? const [] : <K1Bar>[b];
  }
  final second = buildPreFirstSecondBar(
    bars: bars,
    parentFrames: parentFrames,
    asOf: asOf,
    close: tailClose,
  );
  final h0 = buildPreFirstHeadComposite(
    bars: bars,
    parentHead: head,
    asOf: asOf,
    confirmed: second != null,
    open: headOpen,
    close: headClose,
    firstParentUnitX2: firstParentUnitX2,
  );
  if (h0 == null) {
    // 2026-12-26 用户确认（全层同构）：首框二元素成立且构建线起点位于首框首 K（pole.idx == x1），
    // 已取消首框合成，直接用首构建线（second）及后续腿从 idx=0 起编号生成本层 K 线。
    if (second == null) return const [];
    final raw = <K1Bar>[second, ...legs];
    final out = <K1Bar>[];
    var nextIdx = 0;
    for (final l in raw) {
      out.add(K1Bar(
        idx: nextIdx++,
        dir: l.dir,
        x1: l.x1,
        x2: l.x2,
        open: l.open,
        high: l.high,
        low: l.low,
        close: l.close,
        confirmX: l.confirmX,
      ));
    }
    return clampUnitSpans(out);
  }
  if (second == null) {
    // 第二根因零跨度被丢弃（与首根/续接腿重合按一条 K 线处理）时，
    // 后续续接腿接管并从 idx=1 起顺序编号，禁止留下单元空档（全层同构）。
    final usable = <K1Bar>[
      for (final l in legs)
        if (l.x2 > l.x1 && l.x1 >= h0.x2) l,
    ];
    if (usable.isEmpty) return <K1Bar>[h0];
    // 后面已有续接腿时首根不再是「仅一根动态」：转为已确认，避免视图层只保留末根。
    final head0 = K1Bar(
      idx: h0.idx,
      dir: h0.dir,
      x1: h0.x1,
      x2: h0.x2,
      open: h0.open,
      high: h0.high,
      low: h0.low,
      close: h0.close,
      confirmX: asOf,
    );
    final out = <K1Bar>[head0];
    var nextIdx = 1;
    for (final l in usable) {
      out.add(K1Bar(
        idx: nextIdx++,
        dir: l.dir,
        x1: l.x1,
        x2: l.x2,
        open: l.open,
        high: l.high,
        low: l.low,
        close: l.close,
        confirmX: l.confirmX,
      ));
    }
    return clampUnitSpans(out);
  }
  return <K1Bar>[h0, second, ...legs];
}

/// 窗内已有 ≥2 根单元时，用父层盖章框推出的续接腿接管 idx≥2 的部分
/// （2026-12-07 用户明确 · 全层同构；12-07 晚修正 K0 idx=189 的错位）。
///
/// - 保留 [units] 里 idx<2 的单元（首根与第二根，已按父层首框重算）；
/// - idx≥2 的部分以 [legs] 为准：引擎冻结单元的 idx 与父层框推出的腿 idx **不是同一套编号**
///   （002003 1m K0 idx=189：引擎 idx=2 是 `162..189`，而腿的 idx=2 是 `127..136`），
///   按 idx 去重、混排会把腿 2 顶掉，序列变成 `162..189, 136..162, 162..179`，
///   相邻两根被压到同一交界 K，宽度掉到下限；
/// - 引擎 idx≥2 的单元只有在**整条腿链之后**才保留（x1 ≥ 腿链最后右端，且 idx 不与腿重复），
///   防止腿链提前中断时（锚未盖章 / 跨度退化）把后面的单元一并丢掉。
///
/// [legs] 里没有 idx≥2 的腿时原样返回 [units]（同一个对象）。
List<K1Bar> appendDynamicLegs({
  required List<K1Bar> units,
  required List<K1Bar> legs,
}) {
  if (units.isEmpty || legs.isEmpty) return units;
  final chain = <K1Bar>[for (final l in legs) if (l.idx >= 2) l];
  if (chain.isEmpty) return units;
  var chainEnd = chain.first.x2;
  final chainIdx = <int>{};
  for (final l in chain) {
    if (l.x2 > chainEnd) chainEnd = l.x2;
    chainIdx.add(l.idx);
  }
  final merged = <K1Bar>[
    for (final u in units)
      if (u.idx < 2) u,
    ...chain,
    for (final u in units)
      if (u.idx >= 2 && u.x1 >= chainEnd && !chainIdx.contains(u.idx)) u,
  ];
  return clampUnitSpans(merged);
}

/// 单元序列「时间不相交」收口（2026-12-11 根除 K3 idx=1/2 时间错位）。
///
/// 展示轨由三种来源拼成（引擎单元、父层首框重算的 idx=0/1、续接腿 idx≥2），
/// 拼接处若不校验，后一根的起点可能落在前一根内部——最典型的是某层只有 2 根引擎
/// 单元、第 2 根还在进行中：它的跨度盖到 asOf，而续接腿从右组极点起，直接插进它里面，
/// 画出来就是「idx=1 时间被拉长 + idx=2 与之重叠」。
///
/// 这里统一按 x1 升序逐对收口：`前一根.x2` 不得大于 `后一根.x1`，越界就把前一根右端
/// 收到后一根起点（只改时间跨度，不动开高低收）。全层同构，合并框轨与蜡烛轨共用。
List<K1Bar> clampUnitSpans(List<K1Bar> units) {
  if (units.length < 2) return units;
  final out = <K1Bar>[...units];
  var changed = false;
  for (var i = 0; i + 1 < out.length; i++) {
    final cur = out[i];
    final next = out[i + 1];
    if (cur.x2 <= next.x1) continue;
    final x2 = next.x1 > cur.x1 ? next.x1 : cur.x1;
    out[i] = K1Bar(
      idx: cur.idx,
      dir: cur.dir,
      x1: cur.x1,
      x2: x2,
      open: cur.open,
      high: cur.high,
      low: cur.low,
      close: cur.close,
      confirmX: cur.confirmX,
    );
    changed = true;
  }
  return changed ? out : units;
}

/// 末根动态腿（idx≥2 且 confirmX > asOf）：2026-12-26 A1 用户确认，
/// Kn>0 动态尾段统一无上下影线包络（开=起点极值、收=当前方向极值），
/// 不再用上一窗口最新收盘覆盖 close，避免产生上下影线；原样返回 [chain]。
List<K1Bar> followTailCloseOnLastLeg(
  List<K1Bar> chain, {
  required int asOf,
  double? tailClose,
}) =>
    chain;

/// 首分型前二元素章的预告线（构建中虚线通道，2026-11-19 全层同构）。
///
/// - 顶分型：首框最高价 ↔ 当前最低；
/// - 底分型：首框最低价 ↔ 当前最高；
/// - 端点每步按 `asOf` 跟当前极值更新；返回 null 表示无预告线
///   （无两元素章 / 首框越界 / 两端点重合）。
///
/// 正式连线仍守「单框不画 / 两端同框不画 / 首框同根极值不画内线」三条禁令；
/// 本函数只负责「预告线」这一独立通道。
DisplayBuildingLine? computePreFirstFractalTipLine({
  required List<KlineBar> bars,
  required KlineCombineFrame first,
  required int asOf,
}) {
  if (bars.isEmpty) return null;
  final fx = first.fx;
  if (fx != 'TOP' && fx != 'BOTTOM') return null;
  final x1 = first.x1 < 0 ? 0 : first.x1;
  final x2 = first.x2 < 0
      ? 0
      : (first.x2 >= bars.length ? bars.length - 1 : first.x2);
  if (x1 > x2 || x1 >= bars.length) return null;
  final asOfX = asOf < 0 ? 0 : (asOf >= bars.length ? bars.length - 1 : asOf);

  // 起点：框内极值所在根（同价取首根）。
  var beginIdx = x1;
  if (fx == 'TOP') {
    for (var i = x1; i <= x2; i++) {
      if ((bars[i].high - first.high).abs() < 1e-12) {
        beginIdx = i;
        break;
      }
    }
  } else {
    for (var i = x1; i <= x2; i++) {
      if ((bars[i].low - first.low).abs() < 1e-12) {
        beginIdx = i;
        break;
      }
    }
  }
  final beginPrice = fx == 'TOP' ? first.high : first.low;

  // 终点：首框末根之后到 asOf 的同向极值（首次）。
  int? endIdx;
  double? endPrice;
  if (fx == 'TOP') {
    var low = double.infinity;
    for (var i = x2; i <= asOfX; i++) {
      if (bars[i].low < low) {
        low = bars[i].low;
        endIdx = i;
      }
    }
    if (low.isFinite) endPrice = low;
  } else {
    var high = double.negativeInfinity;
    for (var i = x2; i <= asOfX; i++) {
      if (bars[i].high > high) {
        high = bars[i].high;
        endIdx = i;
      }
    }
    if (high.isFinite) endPrice = high;
  }
  if (endIdx == null || endPrice == null) return null;
  if (beginIdx == endIdx && (beginPrice - endPrice).abs() < 1e-12) {
    return null;
  }

  return DisplayBuildingLine(
    begin: LevelLineEndpoint(barIdx: beginIdx, price: beginPrice),
    end: LevelLineEndpoint(barIdx: endIdx, price: endPrice),
    dir: fx == 'TOP' ? -1 : 1,
    unitIdx: -1,
    anchorX: beginIdx,
    beginSrc: 'judgment',
    endSrc: 'open',
    asSolid: false,
    isOpenTip: true,
  );
}


LevelLineEndpoint? seedBoxDepartEndpoint({
  required List<KlineBar> bars,
  required int seedBoxX1,
  required int seedBoxX2,
  required double seedBoxHigh,
  required double seedBoxLow,
  required int leaveDir,
}) {
  if (bars.isEmpty || leaveDir == 0) return null;
  final x1 = seedBoxX1 < 0 ? 0 : seedBoxX1;
  final x2 = seedBoxX2 < 0 ? 0 : seedBoxX2;
  if (x1 > x2 || x2 >= bars.length) return null;
  if (leaveDir > 0) {
    // 升段起点=框低（与 kn_segment_open 同口径）
    for (var j = x1; j <= x2; j++) {
      if ((bars[j].low - seedBoxLow).abs() < 1e-12) {
        return LevelLineEndpoint(barIdx: j, price: seedBoxLow);
      }
    }
  } else {
    for (var j = x1; j <= x2; j++) {
      if ((bars[j].high - seedBoxHigh).abs() < 1e-12) {
        return LevelLineEndpoint(barIdx: j, price: seedBoxHigh);
      }
    }
  }
  return null;
}

/// 主图是否绘制种子框/种子相虚线。
/// 「层级早生成动态单元」开启时，首段由预锚动态单元接管，种子框、种子开口与 ABC 全部不画；
/// 关闭时保持经典种子绘制。只影响主图绘制，不影响种子数据与相邻比例指标。
bool seedPhaseVisible({required bool earlyDynamicUnit}) => !earlyDynamicUnit;

/// 合并帧剔除「本层种子框」首组（全层同构，K0/K1/K2…/Kn 同一口径）。
///
/// 层级早生成开启时，首段由预锚动态单元接管，种子框不再绘制；而该层合并帧的
/// 第一组与种子框同矩形（同 x 区间、同 high/low），必须一并跳过，否则同一只框
/// 仍会以「合并框」名义留在图上。开关关闭时原样返回，保持经典种子绘制。
List<KlineCombineFrame> combineFramesWithoutSeed({
  required List<KlineCombineFrame> frames,
  required LevelSnap? snap,
  required bool earlyDynamicUnit,
}) {
  if (!earlyDynamicUnit || frames.isEmpty || snap == null) return frames;
  if (snap.seedBoxSeq < 0) return frames;
  final first = frames.first;
  final sameAsSeed = first.x1 == snap.seedBoxX1 &&
      first.x2 == snap.seedBoxX2 &&
      (first.high - snap.seedBoxHigh).abs() < 1e-9 &&
      (first.low - snap.seedBoxLow).abs() < 1e-9;
  return sameAsSeed ? frames.sublist(1) : frames;
}

/// 种子 UNKNOWN 开口虚线（方案2·D2·S-b，**全层同构**：K1/K2/…/Kn 同一函数、同口径）：
/// - 仅 `firstFxState==UNKNOWN` 且 `seedLeaveDir!=0`（已有 group1，「离开种子」方向）；
/// - 仅 group0 时 leaveDir=0 → 不画连线，只留虚线种子框；
/// - begin=框内出发极值（升=框低，降=框高）；
/// - 尾端从 `seed_box_x2` **外**扫 `(seed_x2, asOf]` 首次同向极值（buildingTailEndpoint）；
/// - 进入 JUDGE/CONFIRM 后本函数返回 null，让位种子 ABC。
DisplayBuildingLine? computeSeedUnknownOpenTip({
  required List<KlineBar> bars,
  required int asOf,
  required int seedBoxX1,
  required int seedBoxX2,
  required double seedBoxHigh,
  required double seedBoxLow,
  required int seedLeaveDir,
  required String firstFxState,
  required bool seedConfirmed,
}) {
  if (seedConfirmed || firstFxState != 'UNKNOWN') return null;
  if (seedLeaveDir == 0) return null;
  if (seedBoxX1 < 0 || seedBoxX2 < 0) return null;
  if (!seedBoxHigh.isFinite || !seedBoxLow.isFinite) return null;
  if (bars.isEmpty || asOf < 0 || asOf >= bars.length) return null;
  // S-b：必须扫到框右沿之外；asOf 仍在框内则无开口
  if (asOf <= seedBoxX2) return null;

  final begin = seedBoxDepartEndpoint(
    bars: bars,
    seedBoxX1: seedBoxX1,
    seedBoxX2: seedBoxX2,
    seedBoxHigh: seedBoxHigh,
    seedBoxLow: seedBoxLow,
    leaveDir: seedLeaveDir,
  );
  if (begin == null) return null;

  final end = buildingTailEndpoint(
    bars: bars,
    afterConfirmX: seedBoxX2,
    asOfX: asOf,
    buildingDir: seedLeaveDir,
  );
  if (end == null) return null;
  if (begin.barIdx == end.barIdx && (begin.price - end.price).abs() < 1e-12) {
    return null;
  }

  return DisplayBuildingLine(
    begin: begin,
    end: end,
    dir: seedLeaveDir,
    unitIdx: -1,
    anchorX: begin.barIdx,
    beginSrc: 'seed',
    endSrc: 'open',
    asSolid: false,
    isOpenTip: true,
  );
}

/// 展示轨构建中连线：动态KN几何 + 当下分型判断拆段；
/// 确认优先改实线/纠端点；判断失效（live 不再出现）则自动合并回退；不回写结构。
class DisplayBuildingLine {
  final LevelLineEndpoint begin;
  final LevelLineEndpoint end;
  /// 升=+1，降=-1
  final int dir;
  /// 关联的虚拟单元序号；没有对应单元时为 -1。
  final int unitIdx;
  /// 起点锚点 x
  final int anchorX;
  /// 端点是否被确认纠正
  final bool corrected;
  /// begin/end 来源：confirm | judgment | open | dynamic
  final String beginSrc;
  final String endSrc;
  /// true=本段画实线（确认段或判断↔判断定格）；false=虚线
  final bool asSolid;
  /// 开口到 asOf 的尖端段
  final bool isOpenTip;

  const DisplayBuildingLine({
    required this.begin,
    required this.end,
    required this.dir,
    required this.unitIdx,
    required this.anchorX,
    this.corrected = false,
    this.beginSrc = 'dynamic',
    this.endSrc = 'dynamic',
    this.asSolid = false,
    this.isOpenTip = false,
  });
}

class _DashPole {
  final int poleX;
  final String fx;
  final LevelLineEndpoint endpoint;
  /// confirm | judgment
  final String src;
  /// 判断触发步（confirm 时=确认 x）
  final int triggerX;
  /// 判断中组右沿（confirm=-1）
  final int fractalX2;
  /// 右组左沿（confirm=-1；刚确认时可用 triggerX 充当）
  final int rightX1;
  /// 右组右沿
  final int rightX2;

  const _DashPole({
    required this.poleX,
    required this.fx,
    required this.endpoint,
    required this.src,
    required this.triggerX,
    this.fractalX2 = -1,
    this.rightX1 = -1,
    this.rightX2 = -1,
  });
}

LevelLineEndpoint? _k0ConfirmEndpoint(
  List<KlineBar> bars,
  K0ConfirmSignal conf,
) {
  final poleIdx = fractalExtremeBarIdx(bars, conf);
  if (poleIdx == null) return null;
  final price = poleBarPrice(bars, poleIdx, conf.fx);
  if (price == null) return null;
  return LevelLineEndpoint(barIdx: poleIdx, price: price);
}

/// as-of 内全部确认极点（按确认步排序；同 fx 后者覆盖）。
({List<_DashPole> poles, Set<String> spans}) _collectConfirmPoles({
  required List<KlineBar> bars,
  required int asOf,
  required List<LevelConfirm> levelConfirms,
  required List<K0ConfirmSignal> k0Confirms,
}) {
  final raw = <_DashPole>[];
  final weak = <bool>[];
  final spans = <String>{};
  for (final c in levelConfirms) {
    if (c.x > asOf) continue;
    if (c.fx != 'TOP' && c.fx != 'BOTTOM') continue;
    final ep = levelConfirmEndpoint(bars, c);
    if (ep == null) continue;
    // 2026-12-02 用户确认：只丢「used=false 且位置反了」的那一条，
    // 其余 used=false 照旧进极点链——189 步那条 44→104→117→127→136→162
    // 的锯齿折线就是靠它们连起来的，一刀切会把整链删空。
    // 「位置反了」不只认序号：序号在后、价位却被前一极点包含（顶比前底低 /
    // 底比前顶高）的 used=false 确认同样要丢，否则会画出一条方向与价位相反的
    // 实线（002003 1m K2 的 4@11.51→217@11.39 标上行实为下跌）。
    if (!c.used && raw.isNotEmpty) {
      final prev = raw.last;
      if (ep.barIdx <= prev.poleX) continue;
      final contained =
          (prev.fx == 'TOP' && c.fx == 'BOTTOM' && ep.price >= prev.endpoint.price) ||
              (prev.fx == 'BOTTOM' && c.fx == 'TOP' && ep.price <= prev.endpoint.price);
      if (contained) continue;
    }
    raw.add(_DashPole(
      poleX: ep.barIdx,
      fx: c.fx,
      endpoint: ep,
      src: 'confirm',
      triggerX: c.x,
    ));
    weak.add(!c.used);
    spans.add('${c.fx}|${c.fractalX1}|${c.fractalX2}');
  }
  if (raw.isEmpty) {
    for (final c in k0Confirms) {
      if (c.x > asOf) continue;
      if (c.fx != 'TOP' && c.fx != 'BOTTOM') continue;
      final ep = _k0ConfirmEndpoint(bars, c);
      if (ep == null) continue;
      raw.add(_DashPole(
        poleX: ep.barIdx,
        fx: c.fx,
        endpoint: ep,
        src: 'confirm',
        triggerX: c.x,
      ));
      weak.add(false);
      spans.add('${c.fx}|${c.fractalX1}|${c.fractalX2}');
    }
  }
  final idx = List<int>.generate(raw.length, (i) => i);
  idx.sort((i, j) => raw[i].triggerX.compareTo(raw[j].triggerX));
  // 交替：同向连续只留后者
  final out = <_DashPole>[];
  final outWeak = <bool>[];
  for (final i in idx) {
    final p = raw[i];
    if (out.isNotEmpty && out.last.fx == p.fx) {
      out[out.length - 1] = p;
      outWeak[outWeak.length - 1] = weak[i];
    } else {
      out.add(p);
      outWeak.add(weak[i]);
    }
  }
  // 收口纠偏（2026-12-02 用户确认）：链尾若是一条 used=false 的「包含」确认
  // （底高于前一顶 / 顶低于前一底），它会把真极点挡在链外、让首条虚线从错位置起。
  // 例：128 步 44 顶(11.97) 后面挂一条 used=false 底 104(12.08)，真顶 93(12.33)
  // 因此进不了链。丢它，链尾回落到前一个极点，真顶才能接上来。
  // 只处理链尾，189 步那种中间锯齿（104 后面还有 117/127/136/160）不受影响。
  if (out.length >= 2 && outWeak.last) {
    final prev = out[out.length - 2];
    final last = out.last;
    final contained = (prev.fx == 'TOP' &&
            last.fx == 'BOTTOM' &&
            last.endpoint.price >= prev.endpoint.price) ||
        (prev.fx == 'BOTTOM' &&
            last.fx == 'TOP' &&
            last.endpoint.price <= prev.endpoint.price);
    if (contained) {
      out.removeLast();
      outWeak.removeLast();
    }
  }
  return (poles: out, spans: spans);
}

/// 判断极点：扫 (prevPole, judgment.x] 内方向首极值（钉在判断触发步，不随 asOf 拉长）。
/// 对齐提交 10ead1f 画线口径·改版v2（出现分型判断时的虚线拆段）。
_DashPole? _judgmentPole({
  required List<KlineBar> bars,
  required _DashPole prev,
  required FractalJudgmentEvent j,
}) {
  if (j.fx != 'TOP' && j.fx != 'BOTTOM') return null;
  if (j.x <= prev.poleX) return null;
  final dir = j.fx == 'TOP' ? 1 : -1;
  final ep = buildingTailEndpoint(
    bars: bars,
    afterConfirmX: prev.poleX,
    asOfX: j.x,
    buildingDir: dir,
  );
  if (ep == null) return null;
  return _DashPole(
    poleX: ep.barIdx,
    fx: j.fx,
    endpoint: ep,
    src: 'judgment',
    triggerX: j.x,
    fractalX2: j.fractalX2,
    rightX1: j.rightX1,
    rightX2: j.rightX2,
  );
}

bool _frozenCoversPoles({
  required List<K1Bar> virtualUnits,
  required Set<int> frozenIdx,
  required int a,
  required int b,
}) {
  final lo = a < b ? a : b;
  final hi = a > b ? a : b;
  for (final u in virtualUnits) {
    if (!frozenIdx.contains(u.idx)) continue;
    if (u.x1 == lo && u.x2 == hi) return true;
    if (u.x1 == hi && u.x2 == lo) return true;
  }
  return false;
}



/// 首个判断极点（尚无确认时）：钉在中组 [fractalX1,fractalX2] 内方向极值；
/// 无中组则扫 (0, j.x]。与有确认时 `_judgmentPole` 同钉死语义。
_DashPole? _firstJudgmentPole({
  required List<KlineBar> bars,
  required FractalJudgmentEvent j,
}) {
  if (j.fx != 'TOP' && j.fx != 'BOTTOM') return null;
  final dir = j.fx == 'TOP' ? 1 : -1;
  final int after;
  final int asOfScan;
  if (j.fractalX1 >= 0 && j.fractalX2 >= j.fractalX1) {
    after = j.fractalX1 - 1;
    asOfScan = j.fractalX2;
  } else {
    after = -1;
    asOfScan = j.x;
  }
  if (asOfScan < 0) return null;
  final ep = buildingTailEndpoint(
    bars: bars,
    afterConfirmX: after,
    asOfX: asOfScan,
    buildingDir: dir,
  );
  if (ep == null) return null;
  return _DashPole(
    poleX: ep.barIdx,
    fx: j.fx,
    endpoint: ep,
    src: 'judgment',
    triggerX: j.x,
    fractalX2: j.fractalX2,
    rightX1: j.rightX1,
    rightX2: j.rightX2,
  );
}

/// 同向判断是否推进了极值：顶更高 / 底更低才算新顶点（2026-12-02 用户确认）。
bool _poleAdvancesInSameDir(_DashPole prev, _DashPole p) {
  if (prev.fx != p.fx) return true;
  if (p.fx == 'TOP') return p.endpoint.price > prev.endpoint.price;
  if (p.fx == 'BOTTOM') return p.endpoint.price < prev.endpoint.price;
  return true;
}

/// 把判断列表并入极点链（同 fx 后者覆盖）；[seedFirst]=尚无确认时用中组首极点。
void _appendJudgmentPoles({
  required List<KlineBar> bars,
  required List<_DashPole> poles,
  required List<FractalJudgmentEvent> js,
  required bool seedFirst,
}) {
  for (final j in js) {
    if (poles.isEmpty) {
      if (!seedFirst) continue;
      final p = _firstJudgmentPole(bars: bars, j: j);
      if (p != null) poles.add(p);
      continue;
    }
    final prev = poles.last;
    if (j.fx == prev.fx) {
      if (prev.src == 'judgment') poles.removeLast();
      if (poles.isEmpty) {
        if (!seedFirst) continue;
        final p = _firstJudgmentPole(bars: bars, j: j);
        if (p != null) poles.add(p);
        continue;
      }
      final refreshedPrev = poles.last;
      final p = _judgmentPole(bars: bars, prev: refreshedPrev, j: j);
      // 2026-12-02 用户确认：同向判断不创新极值时不单独成段。
      // 例：高高档 002003 1m 的 K1 到 188 步，前顶 136/12.11 之后
      // 一条 truncated 顶章只扫出 138/12.10，画出 136→138 的同向小段，
      // 到 189 步又消失。顶不更高 / 底不更低的同向判断，直接不入链。
      if (p == null || !_poleAdvancesInSameDir(refreshedPrev, p)) {
        // 原来是判断极点，被同向新判断顶掉却没算出新极点：还原，别丢顶点
        if (prev.src == 'judgment') poles.add(prev);
        continue;
      }
      poles.add(p);
      continue;
    }
    final p = _judgmentPole(bars: bars, prev: prev, j: j);
    if (p != null) poles.add(p);
  }
}

/// 极点链 → 闭段 + 开口尖端（收束的分型连线实；开口虚）。
List<DisplayBuildingLine> _linesFromPoles({
  required List<KlineBar> bars,
  required int asOf,
  required List<_DashPole> poles,
  required List<K1Bar> virtualUnits,
  required Set<int> frozenIdx,
  required List<FractalJudgmentEvent> js,
}) {
  if (poles.isEmpty) return const [];

  final out = <DisplayBuildingLine>[];
  for (var i = 0; i + 1 < poles.length; i++) {
    final a = poles[i];
    final b = poles[i + 1];
    if (a.poleX == b.poleX) continue;

    final bothConfirm = a.src == 'confirm' && b.src == 'confirm';
    if (bothConfirm &&
        _frozenCoversPoles(
          virtualUnits: virtualUnits,
          frozenIdx: frozenIdx,
          a: a.poleX,
          b: b.poleX,
        )) {
      continue; // 冻结实线已画
    }

    // 收束段：两端都是分型（确认或已钉死的判断）→ 实线。
    // 开口尖端另画，继续虚线。
    final bothFractal = (a.src == 'confirm' || a.src == 'judgment') &&
        (b.src == 'confirm' || b.src == 'judgment');
    final asSolid = bothFractal;
    final dir = b.fx == 'TOP' ? 1 : -1;
    out.add(DisplayBuildingLine(
      begin: a.endpoint,
      end: b.endpoint,
      dir: dir,
      unitIdx: -1,
      anchorX: a.poleX,
      corrected: a.src == 'confirm' || b.src == 'confirm',
      beginSrc: a.src,
      endSrc: b.src,
      asSolid: asSolid,
      isOpenTip: false,
    ));
  }

  // 开口尖端：最后分型极点的方向腿仍开口——一律画，扫到 asOf 取方向极值首次出现根。
  // （顶点只增不减后，判定极点不是「当步刚成立」才有效，旧极点的开口段继续跟最新 K。）
  // 扫价起点：判断极点从右组左沿前一根起扫（不扫进中组）；确认极点从极点起扫。
  final last = poles.last;
  final openDir = last.fx == 'BOTTOM' ? 1 : -1;
  final beginEp = last.endpoint;
  final scanAfter = last.src == 'judgment' && last.rightX1 >= 0
      ? last.rightX1 - 1
      : last.poleX;
  final tip = buildingTailEndpoint(
    bars: bars,
    afterConfirmX: scanAfter,
    asOfX: asOf,
    buildingDir: openDir,
  );

  if (tip != null && tip.barIdx != beginEp.barIdx) {
    out.add(DisplayBuildingLine(
      begin: beginEp,
      end: tip,
      dir: openDir,
      unitIdx: -1,
      anchorX: beginEp.barIdx,
      corrected: last.src == 'confirm',
      beginSrc: last.src,
      endSrc: 'open',
      asSolid: false,
      isOpenTip: true,
    ));
  }

  return out;
}

/// 首分型确认前的构建中虚线：区间内按方向扫「首次极值」。
///
/// 升段起点=区间内首次最低 low、终点=首次最高 high；降段对调。
/// 与首个分型之后的开口虚线同一套扫价（[buildingTailEndpoint]），
/// 端点钉在极值第一次出现的那根，不跟当根收盘价、也不跟当根最低价。
/// 两端落在同一根（还没走出第二根极值）时返回 null，不画点。
DisplayBuildingLine? _preConfirmExtremeLine(
  List<KlineBar> bars,
  K1Bar unit,
  int asOf,
) {
  if (unit.dir == 0 || bars.isEmpty) return null;
  final lo = unit.x1.clamp(0, bars.length - 1);
  final hi = (unit.x2 < asOf ? unit.x2 : asOf).clamp(0, bars.length - 1);
  if (lo > hi) return null;
  final up = unit.dir > 0;
  final begin = buildingTailEndpoint(
    bars: bars,
    afterConfirmX: lo - 1,
    asOfX: hi,
    buildingDir: up ? -1 : 1,
  );
  final end = buildingTailEndpoint(
    bars: bars,
    afterConfirmX: lo - 1,
    asOfX: hi,
    buildingDir: up ? 1 : -1,
  );
  if (begin == null || end == null) return null;
  if (begin.barIdx == end.barIdx && (begin.price - end.price).abs() < 1e-9) {
    return null;
  }
  return DisplayBuildingLine(
    begin: begin,
    end: end,
    dir: unit.dir,
    unitIdx: unit.idx,
    anchorX: begin.barIdx,
    beginSrc: 'dynamic',
    endSrc: 'dynamic',
    asSolid: false,
    isOpenTip: true,
  );
}

/// 首个分型判断出现后，判断极点之前那段收成实线。
///
/// 出发端仍按本层方向取区间内首次极值（升=首次最低 low，降=首次最高 high），
/// 到达端钉在首个判断极点。与开口虚线不重叠；两端同点不画。
DisplayBuildingLine? _seedLineBeforeFirstPole({
  required List<KlineBar> bars,
  required int asOf,
  required List<K1Bar> virtualUnits,
  required Set<int> frozenIdx,
  required _DashPole firstPole,
  bool asSolid = true,
}) {
  K1Bar? unit;
  for (final u in virtualUnits) {
    if (frozenIdx.contains(u.idx) || u.dir == 0 || u.x1 > asOf) continue;
    if (u.x1 <= firstPole.poleX) {
      unit = u;
      break;
    }
  }
  if (unit == null) return null;
  final lo = unit.x1.clamp(0, bars.length - 1);
  final hi = firstPole.poleX.clamp(0, bars.length - 1);
  if (lo > hi) return null;
  final up = unit.dir > 0;
  final begin = buildingTailEndpoint(
    bars: bars,
    afterConfirmX: lo - 1,
    asOfX: hi,
    buildingDir: up ? -1 : 1,
  );
  if (begin == null) return null;
  if (begin.barIdx == firstPole.poleX &&
      (begin.price - firstPole.endpoint.price).abs() < 1e-9) {
    return null;
  }
  return DisplayBuildingLine(
    begin: begin,
    end: firstPole.endpoint,
    dir: unit.dir,
    unitIdx: unit.idx,
    anchorX: begin.barIdx,
    beginSrc: 'dynamic',
    endSrc: 'judgment',
    asSolid: asSolid,
    isOpenTip: false,
  );
}

/// 展示轨**盖章框**的极点 barIdx 集合（12-05 盖章框口径）。
///
/// 只认盖了 TOP/BOTTOM 章的框，极点取框内极值（与 [stampedFramePole] 同源同价）。
/// 冻结段（实线通道）用它判定「两端端点是不是本层的合法顶点」——
/// 与构建线通道共用同一套顶点，冻结实线与构建虚线才画在同一处。
Set<int> stampedFramePoleIdx({
  required List<KlineBar> bars,
  required List<KlineCombineFrame> frames,
  required int asOf,
  List<K1Bar> poleUnits = const [],
  bool refineUnitEndpointToFirstBar = false,
}) {
  final out = <int>{};
  for (final f in frames) {
    if (f.fx != 'TOP' && f.fx != 'BOTTOM') continue;
    final ep = framePoleForLines(
      bars,
      f,
      asOf,
      poleUnits,
      refineUnitEndpointToFirstBar: refineUnitEndpointToFirstBar,
    );
    if (ep == null) continue;
    out.add(ep.barIdx);
  }
  return out;
}

/// 展示轨盖章框的极点——按**承载单元**取位置（2026-12-08 用户明确 · 全层同构）。
///
/// 规则：盖章框的极值（TOP 最高、BOTTOM 最低）由框内哪根**本层蜡烛单元**承载，
/// 端点就落在该单元里极值所在的那一端——升单元（收≥开）高点在 x2、低点在 x1；
/// 降单元高点在 x1、低点在 x2；单根单元（x1==x2）就是那一根。价位取单元的 high/low。
/// 并列最高/最低取框内**第一个**出现的单元。
///
/// K1 的底层单元就是 K0 原始 K 间的腿，极点本来落在 K0 根上，结果与旧口径一致；
/// K2 及以上的底层单元有跨度，端点落在单元的端点（相邻单元的交界 K），而不是单元内部
/// 某根 K0（旧口径取 K0 原始 K 的框内极值，端点会落在蜡烛竖线之外悬空）。
/// 002003 1m K0 idx=148：K2 首框 `0..136` TOP，idx=0（0..104 升）高 12.33 → 端点 104@12.33，
/// 旧口径是 93@12.33。
///
/// [units] 为空 / 框内找不到单元时返回 null，调用方退回 [stampedFramePole]。
/// 连线端点同价比较统一口径（K1 回映、开口端点、并列比较共用）。
bool _sameLinePrice(double a, double b) => (a - b).abs() <= 1e-9;

LevelLineEndpoint? stampedFramePoleByUnits(
  List<KlineBar> bars,
  KlineCombineFrame f,
  int asOf,
  List<K1Bar> units, {
  bool refineUnitEndpointToFirstBar = false,
}) {
  if (bars.isEmpty || units.isEmpty) return null;
  if (f.fx != 'TOP' && f.fx != 'BOTTOM') return null;
  final top = f.fx == 'TOP';
  final fx1 = f.x1 < 0 ? 0 : f.x1;
  var fx2 = f.x2;
  if (fx2 > asOf) fx2 = asOf;
  K1Bar? best;
  for (final u in units) {
    if (u.x1 < fx1 || u.x2 > fx2) continue;
    if (best == null || (top ? u.high > best.high : u.low < best.low)) {
      best = u;
    }
  }
  if (best == null) return null;
  final up = best.close > best.open
      ? true
      : (best.close < best.open ? false : best.dir >= 0);
  final int idx;
  if (best.x1 == best.x2) {
    idx = best.x1;
  } else if (top) {
    idx = up ? best.x2 : best.x1;
  } else {
    idx = up ? best.x1 : best.x2;
  }
  if (idx < 0 || idx >= bars.length) return null;
  final price = top ? best.high : best.low;
  if (refineUnitEndpointToFirstBar) {
    // 全层同构：各层承载单元的极值价若先在单元内部某根 K0 出现，回映到该根，
    // 让虚线开口端点、盖章极点与转实线后的顶点保持同一根（默认数据 K1 67@1.14；
    // 000009 日线 1192 的 K2 开口端点 1182@2.57）。
    final lo = best.x1 < 0 ? 0 : best.x1;
    final hi = best.x2 >= bars.length ? bars.length - 1 : best.x2;
    for (var i = lo; i <= hi; i++) {
      final v = top ? bars[i].high : bars[i].low;
      if (_sameLinePrice(v, price)) {
        return LevelLineEndpoint(barIdx: i, price: price);
      }
    }
  }
  return LevelLineEndpoint(barIdx: idx, price: price);
}

/// 连线/闸门取盖章框极点的统一入口：先按承载单元，取不到退回 K0 原始 K 的框内极值。
LevelLineEndpoint? framePoleForLines(
  List<KlineBar> bars,
  KlineCombineFrame f,
  int asOf,
  List<K1Bar> poleUnits, {
  bool refineUnitEndpointToFirstBar = false,
}) {
  return stampedFramePoleByUnits(
        bars,
        f,
        asOf,
        poleUnits,
        refineUnitEndpointToFirstBar: refineUnitEndpointToFirstBar,
      ) ??
      stampedFramePole(bars, f, asOf);
}

/// 展示轨盖章框的极点：TOP 取框内**首个**最高 high 所在根，BOTTOM 取首个最低 low。
/// 与画框同源（[preFirstTrueExtreme] 同价取先出现那根），不认引擎 `poleX`。
LevelLineEndpoint? stampedFramePole(
  List<KlineBar> bars,
  KlineCombineFrame f,
  int asOf,
) {
  if (bars.isEmpty) return null;
  if (f.fx != 'TOP' && f.fx != 'BOTTOM') return null;
  final x1 = f.x1 < 0 ? 0 : f.x1;
  var x2 = f.x2 >= bars.length ? bars.length - 1 : f.x2;
  if (x2 > asOf) x2 = asOf;
  if (x1 > x2 || x1 >= bars.length) return null;
  final ex = preFirstTrueExtreme(bars, x1, x2, high: f.fx == 'TOP');
  if (ex == null) return null;
  return LevelLineEndpoint(barIdx: ex.idx, price: ex.price);
}

/// 展示轨盖章框口径（2026-12-05 用户确认 · 全层同构）：
/// **顶点只认展示轨上盖了 TOP/BOTTOM 章的合并框**，每只盖章框贡献一个顶点
/// （框内极值），相邻两只盖章框之间有且仅有一条线；末段从最后盖章框极点
/// 连到「最后盖章框之后最新合并框内的开口方向极值首现根」画开口虚线
/// （2026-12-16 口径：终点在最新合并框内取，不回分型自身框内扫价）。
///
/// 由此「一顶一底分型之间只存在一条连线」由结构保证，不再依赖
/// `_poleAdvancesInSameDir` / 链尾纠偏 / 钉住链拼接那一套补丁；
/// 引擎确认（含 `used=false` 弱确认）与判定事件不再单独产顶点，
/// 它们只决定「这只框盖没盖章」。
List<DisplayBuildingLine> linesFromStampedFrames({
  required List<KlineBar> bars,
  required int asOf,
  required List<KlineCombineFrame> frames,
  List<K1Bar> virtualUnits = const [],
  Set<int> frozenIdx = const {},
  List<K1Bar> poleUnits = const [],
  bool refineUnitEndpointToFirstBar = false,
}) {
  final poles = <LevelLineEndpoint>[];
  final fxs = <String>[];
  var lastStampedFrameIndex = -1;
  for (var fi = 0; fi < frames.length; fi++) {
    final f = frames[fi];
    if (f.fx != 'TOP' && f.fx != 'BOTTOM') continue;
    final ep = framePoleForLines(
      bars,
      f,
      asOf,
      poleUnits,
      refineUnitEndpointToFirstBar: refineUnitEndpointToFirstBar,
    );
    if (ep == null) continue;
    if (poles.isNotEmpty && poles.last.barIdx == ep.barIdx) {
      // 相邻两只盖章框的极点落在同一根交界 K：不出重复顶点（零长度线），
      // 但最后盖章框的身份必须推进到后者——否则开口方向停在旧框、起点价也错。
      poles[poles.length - 1] = ep;
      fxs[fxs.length - 1] = f.fx;
      lastStampedFrameIndex = fi;
      continue;
    }
    poles.add(ep);
    fxs.add(f.fx);
    lastStampedFrameIndex = fi;
  }
  if (poles.isEmpty) return const [];

  final out = <DisplayBuildingLine>[];
  for (var i = 0; i + 1 < poles.length; i++) {
    final a = poles[i];
    final b = poles[i + 1];
    if (a.barIdx == b.barIdx) continue;
    // 这段已由冻结实线（结构段 / k0Lines）画过 → 不重复画。
    if (_frozenCoversPoles(
      virtualUnits: virtualUnits,
      frozenIdx: frozenIdx,
      a: a.barIdx,
      b: b.barIdx,
    )) {
      continue;
    }
    // 两端都是盖章框 → 这条分型连线已定型，画实线。
    out.add(DisplayBuildingLine(
      begin: a,
      end: b,
      dir: b.price >= a.price ? 1 : -1,
      unitIdx: -1,
      anchorX: a.barIdx,
      corrected: true,
      beginSrc: 'confirm',
      endSrc: 'confirm',
      asSolid: true,
      isOpenTip: false,
    ));
  }

  // 开口尖端：最后盖章框极点 → 最后盖章框之后最新合并框内的开口方向极值首现根，虚线。
  final last = poles.last;
  final openDir = fxs.last == 'BOTTOM' ? 1 : -1;
  // 更新框必须是未盖章框：最右框若本身已盖章，就没有可承接开口虚线的「更新框」。
  final latestFx = frames.isEmpty ? 'UNKNOWN' : frames.last.fx;
  final latestIsStamped = latestFx == 'TOP' || latestFx == 'BOTTOM';
  final hasNewerFrame = lastStampedFrameIndex >= 0 &&
      lastStampedFrameIndex + 1 < frames.length &&
      !latestIsStamped;
  LevelLineEndpoint? tip;
  if (hasNewerFrame) {
    // 2026-12-16 口径：终点在分型之后的最新合并框内取，不再从最后极点扫回分型自身框。
    // 有更新框时即使新框里只剩与起点同一根（交界 K 恰好是分型极点）也不回退旧扫价——
    // 旧扫价会扫回分型自身框，违反本次口径；此时 helper 返回 null，即不画这条虚线。
    tip = latestFrameOpenTipEndpoint(
      bars: bars,
      frames: frames,
      lastStampedFrameIndex: lastStampedFrameIndex,
      openDir: openDir,
      asOf: asOf,
      startPoleBarIdx: last.barIdx,
      poleUnits: poleUnits,
      refineUnitEndpointToFirstBar: refineUnitEndpointToFirstBar,
    );
  } else {
    // 防御兜底：最后盖章框右侧暂无更新框（正常展示轨通常不会出现），沿用旧扫价。
    tip = buildingTailEndpoint(
      bars: bars,
      afterConfirmX: last.barIdx,
      asOfX: asOf,
      buildingDir: openDir,
    );
  }
  if (tip != null && tip.barIdx != last.barIdx) {
    out.add(DisplayBuildingLine(
      begin: last,
      end: tip,
      dir: openDir,
      unitIdx: -1,
      anchorX: last.barIdx,
      corrected: true,
      beginSrc: 'confirm',
      endSrc: 'open',
      asSolid: false,
      isOpenTip: true,
    ));
  }
  return out;
}

/// 末段开口尖端终点（2026-12-16 用户确认 · 全层同构；2026-12-16 步骤 B 改按承载单元取价）。
///
/// 规则：最后盖章框之后**最右一只未盖章合并框**（`frames.last`）内，
/// 按开口方向取方向极值首次出现根——底分型向上取最高价首现根，顶分型向下取最低价首现根；
/// 扫描区间用最新框自身的 `[x1, x2]` 全段（含与前框的交界 K），截到 asOf；同价取先出现根。
///
/// 承载单元口径（与 [stampedFramePoleByUnits] 同规则）：
/// - 传入 `poleUnits` 时，优先完整落在 `[x1, x2]` 内的单元；
/// - 没有完整落入的，再取左端落在框内、右端可能被 asOf 截断的单元（正在形成的单元也算）；
/// - 单元极值端点：升单元高点在 x2、低点在 x1；降单元高点在 x1、低点在 x2；
///   单根单元（x1==x2）就是这一根；跳过与起点同根（`startPoleBarIdx`）；
/// - 最新框内一个单元都没有时才退回 K0 原始 K 扫价；有单元但无可用端点（只剩起点同根）返回 null。
///
/// 更新框必须是未盖章框；无更新框（最后盖章框就是最右框）返回 null，由调用方退回旧扫价兜底。
LevelLineEndpoint? latestFrameOpenTipEndpoint({
  required List<KlineBar> bars,
  required List<KlineCombineFrame> frames,
  required int lastStampedFrameIndex,
  required int openDir,
  required int asOf,
  required int startPoleBarIdx,
  List<K1Bar> poleUnits = const [],
  bool refineUnitEndpointToFirstBar = false,
}) {
  if (bars.isEmpty || frames.isEmpty || openDir == 0) return null;
  if (lastStampedFrameIndex < 0 || lastStampedFrameIndex + 1 >= frames.length) {
    return null;
  }
  final latest = frames.last;
  if (latest.fx == 'TOP' || latest.fx == 'BOTTOM') return null;
  var x1 = latest.x1 < 0 ? 0 : latest.x1;
  var x2 = latest.x2 >= bars.length ? bars.length - 1 : latest.x2;
  if (x2 > asOf) x2 = asOf;
  if (x1 > x2 || x1 >= bars.length) return null;
  final wantHigh = openDir > 0;

  // 承载单元优先：先完整落在最新框内的单元，再退而取左端在框内的单元。
  if (poleUnits.isNotEmpty) {
    final complete = <K1Bar>[];
    final leftInside = <K1Bar>[];
    for (final u in poleUnits) {
      if (u.x1 >= x1 && u.x2 <= x2) {
        complete.add(u);
      } else if (u.x1 >= x1 && u.x1 <= x2) {
        leftInside.add(u);
      }
    }
    final candidates = complete.isNotEmpty ? complete : leftInside;
    if (candidates.isNotEmpty) {
      LevelLineEndpoint? best;
      for (final u in candidates) {
        var ep = _openTipEndpointFromUnit(u, wantHigh: wantHigh);
        if (ep == null) continue;
        // 全层同构：承载单元的极值价可能先在单元内部某根 K0 出现，
        // 回映到该单元跨度内同价首现的 K0 根，与 K0 原始 K 扫价一致。
        if (refineUnitEndpointToFirstBar) {
          final lo = u.x1 > x1 ? u.x1 : x1;
          final hi = (u.x2 < x2 ? u.x2 : x2);
          int? first;
          for (final b in bars) {
            if (b.idx < lo || b.idx > hi) continue;
            if (b.idx == startPoleBarIdx) continue;
            final p = wantHigh ? b.high : b.low;
            if (_sameLinePrice(p, ep.price) &&
                (first == null || b.idx < first)) {
              first = b.idx;
            }
          }
          if (first != null) {
            ep = LevelLineEndpoint(barIdx: first, price: ep.price);
          }
        }
        if (ep.barIdx < x1 || ep.barIdx > x2) continue;
        if (ep.barIdx == startPoleBarIdx) continue;
        if (best == null || _openTipEndpointBetter(
              ep,
              best,
              wantHigh: wantHigh,
            )) {
          best = ep;
        }
      }
      return best;
    }
  }

  int? bestIdx;
  double? bestPrice;
  for (final b in bars) {
    if (b.idx < x1 || b.idx > x2) continue;
    // 交界 K 恰好是分型极点（与起点同根）：跳过，避免零长度线。
    if (b.idx == startPoleBarIdx) continue;
    final p = wantHigh ? b.high : b.low;
    if (bestPrice == null || (wantHigh ? p > bestPrice : p < bestPrice)) {
      bestPrice = p;
      bestIdx = b.idx;
    }
  }
  if (bestIdx == null || bestPrice == null) return null;
  return LevelLineEndpoint(barIdx: bestIdx, price: bestPrice);
}

/// 单元极值端点：升单元高 x2 / 低 x1；降单元高 x1 / 低 x2；单根取本根。
LevelLineEndpoint? _openTipEndpointFromUnit(
  K1Bar u, {
  required bool wantHigh,
}) {
  if (u.x1 < 0 || u.x2 < 0) return null;
  final up = u.close > u.open
      ? true
      : (u.close < u.open ? false : u.dir >= 0);
  final int idx;
  if (u.x1 == u.x2) {
    idx = u.x1;
  } else if (wantHigh) {
    idx = up ? u.x2 : u.x1;
  } else {
    idx = up ? u.x1 : u.x2;
  }
  return LevelLineEndpoint(barIdx: idx, price: wantHigh ? u.high : u.low);
}

/// 同价取先出现根（barIdx 小者优先），否则取更极端价。
bool _openTipEndpointBetter(
  LevelLineEndpoint a,
  LevelLineEndpoint b, {
  required bool wantHigh,
}) {
  if (_sameLinePrice(a.price, b.price)) return a.barIdx < b.barIdx;
  return wantHigh ? a.price > b.price : a.price < b.price;
}

/// 首分型前（展示轨无盖章框）：按本层未冻虚拟单元方向扫区间首次极值。
List<DisplayBuildingLine> preFirstDynamicLines({
  required List<KlineBar> bars,
  required int asOf,
  required List<K1Bar> virtualUnits,
  required Set<int> frozenIdx,
}) {
  final out = <DisplayBuildingLine>[];
  for (final u in virtualUnits) {
    if (frozenIdx.contains(u.idx) || u.x1 > asOf || u.dir == 0) continue;
    // 首分型前没有极点可钉：按本层单元方向扫区间首次极值。
    // 升段 low→high，降段 high→low；与首个分型之后的开口虚线同一套扫价。
    // 两端同点（还没走出第二根极值）不画线。
    // 首框多于 1 个单元时，内核单元 idx=1 的时间从首框右端起（2026-11-28），
    // 但连线端点仍钉在首框内真实极值首次出现那根：扫价起点回退到首框左端（全层同构）。
    var scan = u;
    if (u.idx == 1) {
      for (final v in virtualUnits) {
        // 首框合成段：连线 idx=0 终点（首框内真实极值根）早于单元 idx=1 起点（首框右端）。
        if (v.idx == 0 && frozenIdx.contains(0) && v.x2 < u.x1) {
          scan = K1Bar(
            idx: u.idx,
            dir: u.dir,
            x1: v.x2,
            x2: u.x2,
            open: u.open,
            high: u.high,
            low: u.low,
            close: u.close,
            confirmX: u.confirmX,
          );
          break;
        }
      }
    }
    final line = _preConfirmExtremeLine(bars, scan, asOf);
    if (line != null) out.add(line);
  }
  return out;
}

/// 判定事件去重：同一分型在活动单元生长期可能以不同 rightX 跨度重复进历史，
/// 按 (fx, fractalX1, fractalX2) 合并、保留 rightX2 最大者（最完整的右组）。
List<FractalJudgmentEvent> _dedupeJudgmentEvents(
  List<FractalJudgmentEvent> js,
) {
  if (js.length <= 1) return js;
  final best = <String, FractalJudgmentEvent>{};
  for (final j in js) {
    final k = '${j.fx}|${j.fractalX1}|${j.fractalX2}';
    final cur = best[k];
    if (cur == null || j.rightX2 > cur.rightX2) best[k] = j;
  }
  final out = best.values.toList()
    ..sort((a, b) => a.x.compareTo(b.x));
  return out;
}

/// 动态KN + 当下分型判断拆段的构建中连线（全层同构）。
///
/// [liveJudgments]：分型极点来源。绘制路径喂累积判定历史（judgmentHistoryByKn，
/// 只增不删，顶点不回撤）；无会话历史的入口退回 as-of 重放（健壮兜底）。
/// 口径（全层同构 · 2026-11-24 顶点只增不减）：
/// - 判断极点钉在 (上一极点, judgment.x] 扫价（buildingTailEndpoint），不随 asOf 拉长；
/// - 尚无确认时：首判断用中组极点起链，画判断↔判断实 / 判断开口虚（与有确认同构）；
/// - 右组=分型第三元素的 K0 跨度 [rightX1,rightX2]
///   （K0 例确认@8 → [8,8]；K1 例判断@58 → [55,58]）；
/// - 开口尖端一律从最后分型极点扫到 asOf、取方向极值首次出现根
///   （顶点只增不减后，开口段持续跟到最新 K，不再按 rightX 封顶）；
/// - 收束段（确认或判定极点，两端都是分型）画实线；开口尖端虚线。
List<DisplayBuildingLine> computeDisplayBuildingLines({
  required List<KlineBar> bars,
  required int asOf,
  required List<K1Bar> virtualUnits,
  required Set<int> frozenIdx,
  List<LevelConfirm> levelConfirms = const [],
  List<K0ConfirmSignal> k0Confirms = const [],
  List<FractalJudgmentEvent> liveJudgments = const [],
  bool seedBeforeFirstPoleSolid = true,
  /// 展示轨合并框（`_displayCombineFrames(displayKn)`）。传了就走
  /// 「顶点只认盖章框」口径（2026-12-05 用户确认）；不传退回旧极点链。
  List<KlineCombineFrame> displayFrames = const [],
  /// 盖章框极点按承载单元取位置时用的本窗蜡烛单元（窗口 Kn = 结构层 kn-1）；
  /// 空则退回 K0 原始 K 的框内极值。
  List<K1Bar> poleUnits = const [],
  /// 全层同构：承载单元极值端点回映到单元跨度内同价首现的 K0 根（K1/K2/… 同一口径）。
  bool refineUnitEndpointToFirstBar = false,
}) {
  if (bars.isEmpty || asOf < 0 || asOf >= bars.length) return const [];

  // 展示轨盖章框口径：顶点 = 盖章框序列，每框一个框内极值；
  // 相邻两框之间有且仅有一条线，末段接开口虚线。
  // 一只盖章框都没有（首分型前）→ 退回本层未冻单元的动态段。
  if (displayFrames.isNotEmpty) {
    final stamped = linesFromStampedFrames(
      bars: bars,
      asOf: asOf,
      frames: displayFrames,
      virtualUnits: virtualUnits,
      frozenIdx: frozenIdx,
      poleUnits: poleUnits,
      refineUnitEndpointToFirstBar: refineUnitEndpointToFirstBar,
    );
    if (stamped.isNotEmpty) return stamped;
    return preFirstDynamicLines(
      bars: bars,
      asOf: asOf,
      virtualUnits: virtualUnits,
      frozenIdx: frozenIdx,
    );
  }

  final confirmResult = _collectConfirmPoles(
    bars: bars,
    asOf: asOf,
    levelConfirms: levelConfirms,
    k0Confirms: k0Confirms,
  );
  final confirmPoles = confirmResult.poles;
  // 已被确认覆盖的分型跨度：同 fx+同跨度的判定事件是同一枚分型的
  // 确认前重发，不得再生成判定极点（否则确认极点后会叠出幻影同向极点，
  // 例：K0 idx=34 BOTTOM@34 确认后 BOTTOM@30..33(T) 仍放行 → 假实线段）。
  final confirmedSpans = confirmResult.spans;

  final List<FractalJudgmentEvent> js;
  final List<_DashPole> poles;

  if (confirmPoles.isEmpty) {
    // 尚无确认：仍消费判断极点（全层同构）；无判断才退化到未冻虚拟单元
    js = _dedupeJudgmentEvents([
      for (final j in liveJudgments)
        if (j.x <= asOf && (j.fx == 'TOP' || j.fx == 'BOTTOM')) j,
    ]);
    poles = <_DashPole>[];
    _appendJudgmentPoles(
      bars: bars,
      poles: poles,
      js: js,
      seedFirst: true,
    );

    if (poles.isEmpty) {
      final out = <DisplayBuildingLine>[];
      for (final u in virtualUnits) {
        if (frozenIdx.contains(u.idx) || u.x1 > asOf || u.dir == 0) continue;
        // 首分型前没有极点可钉：按本层单元方向扫区间首次极值。
        // 升段 low→high，降段 high→low；与首个分型之后的开口虚线同一套扫价。
        // 两端同点（还没走出第二根极值）不画线。
        // 首框多于 1 个单元时，内核单元 idx=1 的时间从首框右端起（2026-11-28），
        // 但连线端点仍钉在首框内真实极值首次出现那根：扫价起点回退到首框左端（全层同构）。
        var scan = u;
        if (u.idx == 1) {
          for (final v in virtualUnits) {
            // 首框合成段：连线 idx=0 终点（首框内真实极值根）早于单元 idx=1 起点（首框右端）。
            if (v.idx == 0 && frozenIdx.contains(0) && v.x2 < u.x1) {
              scan = K1Bar(
                idx: u.idx,
                dir: u.dir,
                x1: v.x2,
                x2: u.x2,
                open: u.open,
                high: u.high,
                low: u.low,
                close: u.close,
                confirmX: u.confirmX,
              );
              break;
            }
          }
        }
        final line = _preConfirmExtremeLine(bars, scan, asOf);
        if (line != null) out.add(line);
      }
      return out;
    }

    // 首个分型判断出现时，判断极点之前那段不再整段丢掉。
    // K1 这一段保持虚线：顶分型前最低点 → 顶分型最高点。
    final seeded = _seedLineBeforeFirstPole(
      bars: bars,
      asOf: asOf,
      virtualUnits: virtualUnits,
      frozenIdx: frozenIdx,
      firstPole: poles.first,
      asSolid: seedBeforeFirstPoleSolid,
    );
    return [
      ?seeded,
      ..._linesFromPoles(
        bars: bars,
        asOf: asOf,
        poles: poles,
        virtualUnits: virtualUnits,
        frozenIdx: frozenIdx,
        js: js,
      ),
    ];
  } else {
    poles = <_DashPole>[...confirmPoles];
    final lastConfirmTrig = confirmPoles.last.triggerX;
    // 截断章与三元素章/确认同级永久：盖章步早于末确认触发步、但结构位置在其后
    // 的截断事件不得被 triggerX 过滤（例：K0 idx=31 顶确认触发后，idx=30 截断
    // 底章会被误滤导致实线段+上行虚线整条塌缩）。仍要求盖章步在末确认极点之后，
    // 由 _judgmentPole 的 j.x>prev.poleX 与同 fx 替换兜底结构顺序。
    final lastConfirmPoleX = confirmPoles.last.poleX;
    js = _dedupeJudgmentEvents([
      for (final j in liveJudgments)
        if (j.x <= asOf &&
            (j.x > lastConfirmTrig ||
                (j.truncated && j.x > lastConfirmPoleX)) &&
            (j.fx == 'TOP' || j.fx == 'BOTTOM') &&
            !(j.fractalX1 >= 0 &&
                j.fractalX2 >= j.fractalX1 &&
                confirmedSpans.contains('${j.fx}|${j.fractalX1}|${j.fractalX2}')))
          j,
    ]);
    _appendJudgmentPoles(
      bars: bars,
      poles: poles,
      js: js,
      seedFirst: false,
    );
  }

  return _linesFromPoles(
    bars: bars,
    asOf: asOf,
    poles: poles,
    virtualUnits: virtualUnits,
    frozenIdx: frozenIdx,
    js: js,
  );
}
/// 口径A（2026-12-03 用户确认 · 全层同构）：每只合并框只出一个顶点（框内极高/极低），
/// 连线只在相邻两只框之间；同一只框内部的线不再单独成段。
///
/// 虚实按框定：两端框都已有分型章（顶/底）才算线定型 → 实线；
/// 只要有一端还是 UNKNOWN，就仍是构建中的虚线。
/// 例（002003 1m K1）：133 第二框未成章 → `93→127` 虚线；134 该框盖上底章 → 转实线，
/// 并接 `127→134` 的开口尖端。
List<DisplayBuildingLine> snapBuildingLinesToAdjacentFrames({
  required List<DisplayBuildingLine> lines,
  required List<KlineCombineFrame> frames,
  required List<KlineBar> bars,
}) {
  if (lines.isEmpty || bars.isEmpty) return lines;
  if (frames.length < 2) return const [];

  // 相邻两框共享边界 bar（左框 x2 == 右框 x1）。端点若落在这根上，线的几何
  // 会整体缩进右邻框内部（K1 首根构建虚线首尾都落在第二框里，2026-12-03 用户反馈）。
  // 这里先标出所有「被两只及以上框覆盖」的 bar：取极值优先避开，框归属也认它。
  final sharedBars = <int>{};
  for (var i = 0; i < frames.length; i++) {
    for (var j = i + 1; j < frames.length; j++) {
      var lo = frames[i].x1 > frames[j].x1 ? frames[i].x1 : frames[j].x1;
      var hi = frames[i].x2 < frames[j].x2 ? frames[i].x2 : frames[j].x2;
      if (lo < 0) lo = 0;
      if (hi >= bars.length) hi = bars.length - 1;
      for (var b = lo; b <= hi; b++) {
        sharedBars.add(b);
      }
    }
  }

  /// 框归属：独占根直接归本框；共享边界根归先出现（左）的那只框。
  int? frameOf(int barIdx) {
    int? first;
    for (var i = 0; i < frames.length; i++) {
      final f = frames[i];
      if (barIdx < f.x1 || barIdx > f.x2) continue;
      if (!sharedBars.contains(barIdx)) return i;
      first ??= i;
    }
    return first;
  }

  bool hasFx(KlineCombineFrame f) => f.fx == 'TOP' || f.fx == 'BOTTOM';

  LevelLineEndpoint? extreme(KlineCombineFrame f, {required bool high}) {
    final lo = f.x1 < 0 ? 0 : f.x1;
    final hi = f.x2 >= bars.length ? bars.length - 1 : f.x2;
    if (lo > hi) return null;
    // 先只在「本框独占」的 bar 里取极值：极值恰在共享边界根时，端点会滑进右邻框，
    // 看上去就是「一条线的首尾都在同一只框内」。本框只有共享边界 bar（单根框）时
    // 退回全区间，否则该层没有端点、整根线消失。
    int? bestIdx;
    for (final exclusiveOnly in const [true, false]) {
      for (var i = lo; i <= hi; i++) {
        if (exclusiveOnly && sharedBars.contains(i)) continue;
        if (bestIdx == null) {
          bestIdx = i;
          continue;
        }
        final v = high ? bars[i].high : bars[i].low;
        final b = high ? bars[bestIdx].high : bars[bestIdx].low;
        if (high ? v > b : v < b) bestIdx = i;
      }
      if (bestIdx != null) break;
    }
    if (bestIdx == null) return null;
    return LevelLineEndpoint(barIdx: bestIdx, price: high ? f.high : f.low);
  }

  bool startsAtHigh(KlineCombineFrame f, DisplayBuildingLine l) {
    if (f.fx == 'TOP') return true;
    if (f.fx == 'BOTTOM') return false;
    final dh = (l.begin.price - f.high).abs();
    final dl = (l.begin.price - f.low).abs();
    return dh <= dl;
  }

  final picked = <String, DisplayBuildingLine>{};
  final order = <String>[];
  int score(DisplayBuildingLine x) => x.asSolid ? 2 : (x.isOpenTip ? 1 : 0);

  // 口径 A：**每只合并框只出一个顶点**（框内最早出现的极高/极低）。
  // 同一只框可能被多条输入线、以及相邻两条拆段分别当成起点/终点；若各算各的
  // 方向，同一框就会给出两个不同价的顶点——画面上从上一框同一端点分叉出两条线
  // （002003 K0 idx=423 用户反馈）。这里按框缓存首个决定的方向与端点，后到的复用。
  final framePole = <int, LevelLineEndpoint>{};

  LevelLineEndpoint? poleOf(int idx, {required bool preferHigh}) {
    final cached = framePole[idx];
    if (cached != null) return cached;
    final f = frames[idx];
    final high = f.fx == 'TOP'
        ? true
        : f.fx == 'BOTTOM'
            ? false
            : preferHigh;
    final ep = extreme(f, high: high);
    if (ep != null) framePole[idx] = ep;
    return ep;
  }

  for (final l in lines) {
    final fi = frameOf(l.begin.barIdx);
    final fj = frameOf(l.end.barIdx);
    if (fi == null || fj == null) continue;
    if (fi == fj) continue;
    // 一条线可能横跨多只框（结构极点 → 当前极值，中间没再出分型）。
    // 口径 A 只连相邻框：按中间每只框的极值拆成逐段折线，而不是整条丢弃。
    // 002003 扩展区间 K1 idx=622..632 的 93→524 跨 5 框被丢，整段没有 K1 连线
    // （2026-12-03 用户反馈）。
    final step = fj > fi ? 1 : -1;
    var cur = fi;
    var curHigh = startsAtHigh(frames[fi], l);
    while (cur != fj) {
      final nxt = cur + step;
      final fA = frames[cur];
      final fB = frames[nxt];
      final aHigh = curHigh;
      final bHigh = fB.fx == 'TOP'
          ? true
          : fB.fx == 'BOTTOM'
              ? false
              : !aHigh;
      final aEp = poleOf(cur, preferHigh: aHigh);
      final bEp = poleOf(nxt, preferHigh: bHigh);
      if (aEp == null || bEp == null || aEp.barIdx == bEp.barIdx) {
        cur = nxt;
        curHigh = bHigh;
        continue;
      }
      final key = cur < nxt ? '$cur|$nxt' : '$nxt|$cur';
      final solid = hasFx(fA) && hasFx(fB);
      final isLast = nxt == fj;
      final line = DisplayBuildingLine(
        begin: aEp,
        end: bEp,
        dir: bEp.price >= aEp.price ? 1 : -1,
        unitIdx: l.unitIdx,
        anchorX: aEp.barIdx,
        corrected: solid,
        beginSrc: l.beginSrc,
        endSrc: solid ? l.endSrc : 'open',
        asSolid: solid,
        // 只有末段承接原线的开口标记；中间段是框间连接段，不是开口尖端。
        isOpenTip: !solid && isLast && l.isOpenTip,
      );
      final old = picked[key];
      if (old == null) {
        picked[key] = line;
        order.add(key);
      } else if (score(line) > score(old)) {
        picked[key] = line;
      }
      cur = nxt;
      curHigh = bHigh;
    }
  }

  // 链首缺前一段（跳步 / 钉住链清空后 fresh 从框中段起画）：两端都有分型章时，
  // 按两只框的极点补一条跨框线，补完仍只连相邻框。只补链首前一对，不连锁，
  // 避免与已冻结的结构段重复铺满整层。
  int? minFrame;
  for (final k in order) {
    final fi = int.parse(k.split('|').first);
    final fj = int.parse(k.split('|').last);
    final lo = fi < fj ? fi : fj;
    if (minFrame == null || lo < minFrame) minFrame = lo;
  }
  if (minFrame != null && minFrame > 0) {
    final prevFrame = frames[minFrame - 1];
    final curFrame = frames[minFrame];
    final key = '${minFrame - 1}|$minFrame';
    if (!picked.containsKey(key) && hasFx(prevFrame) && hasFx(curFrame)) {
      final aEp = poleOf(minFrame - 1, preferHigh: prevFrame.fx == 'TOP');
      final bEp = poleOf(minFrame, preferHigh: curFrame.fx == 'TOP');
      if (aEp != null && bEp != null && aEp.barIdx != bEp.barIdx) {
        picked[key] = DisplayBuildingLine(
          begin: aEp,
          end: bEp,
          dir: bEp.price >= aEp.price ? 1 : -1,
          unitIdx: -1,
          anchorX: aEp.barIdx,
          corrected: true,
          beginSrc: 'confirm',
          endSrc: 'confirm',
          asSolid: true,
          isOpenTip: false,
        );
        order.insert(0, key);
      }
    }
  }
  return [for (final k in order) picked[k]!];
}
