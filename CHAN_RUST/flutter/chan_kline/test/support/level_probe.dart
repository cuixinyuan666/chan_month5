import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/compute/first_fractal_rule.dart';
import 'package:chan_kline/compute/fractal_judgment_compute.dart';
import 'package:chan_kline/compute/k1_combine_compute.dart';
import 'package:chan_kline/compute/pre_first_fractal_compute.dart';
import 'package:chan_kline/models/k1_bar.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_bundle.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:chan_kline/models/level_models.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:flutter_test/flutter_test.dart';


/// 层级展示轨探针（测试用，可跨文件复用）。
///
/// 镜像 painter 的展示轨重算：父层展示帧 → 动态 K 拼接 → computeK1CombineFrames，
/// 并保留展示轨重放发射的判断事件（displayJudgmentEvents）。
/// 从 k2_idx17_probe_test.dart 抽出来，供 K3/Kn 场景的断言测试共用。
class LevelProbe {
  LevelProbe(this.bars, this.bundle, {required this.asOf, this.subWindow = true});

  final List<KlineBar> bars;
  final KlineCombineBundle bundle;
  final int asOf;
  final bool subWindow;

  static const mode = PreFirstFractalMode.highHigh;
  static const earlyDynamicUnit = true;
  static const truncationCheck = true;

  final memo = <int, List<KlineCombineFrame>>{};

  /// 镜像 painter `_displayJudgmentEvents`：展示轨重放发射的判断事件。
  final displayJudgmentEvents = <int, List<FractalJudgmentEvent>>{};

  List<KlineCombineFrame> dropCovered(List<KlineCombineFrame> frames) {
    if (frames.length <= 1) return frames;
    final kept = <KlineCombineFrame>[];
    for (var i = 0; i < frames.length; i++) {
      final f = frames[i];
      var covered = false;
      for (var j = i + 1; j < frames.length; j++) {
        final g = frames[j];
        if (g.x1 <= f.x1 && g.x2 >= f.x2) {
          covered = true;
          break;
        }
      }
      if (!covered) kept.add(f);
    }
    return kept.isEmpty ? frames : kept;
  }

  List<K1Bar> dropDegenerateSeed(List<K1Bar> units) {
    final hasSpan = units.any((u) => u.x2 > u.x1);
    if (!hasSpan) return units;
    final kept = units.where((u) => u.x2 > u.x1 || u.high != u.low).toList();
    return kept.isEmpty ? units : kept;
  }

  LevelBundle? bundleAt(int level) {
    for (final b in bundle.levels) {
      if (b.level == level) return b;
    }
    return null;
  }

  List<K1Bar> boxedUnits(List<K1Bar> units, LevelBundle b, int asOfX) {
    if (units.isEmpty || bars.isEmpty) return units;
    LevelConfirm? firstFx;
    for (final c in b.confirms) {
      if (c.used) {
        firstFx = c;
        break;
      }
    }
    if (firstFx == null) return units;
    return boxedFirstFractalCandleBars(
      units: units,
      bars: bars,
      firstFractalX1: firstFx.fractalX1,
      firstFractalX2: firstFx.fractalX2,
      asOf: asOfX,
    );
  }

  bool pairFxStamped(int displayKn) {
    if (displayKn < 0) return false;
    final frames = displayCombineFrames(displayKn);
    if (frames.isEmpty) return false;
    final fx = frames.first.fx;
    return fx == 'TOP' || fx == 'BOTTOM';
  }

  List<K1Bar>? openingSpanOfParent(int parentKn, int asOfX) {
    final parentLevel = parentKn - 1;
    if (parentLevel < 0 || asOfX < 0) return null;
    final b = bundleAt(parentLevel);
    if (b == null) return null;
    final raw = asOfLevelVirtualK1Bars(
      levels: bundle.levels,
      barFeatures: bundle.barFeatures,
      level: parentLevel,
      asOf: asOfX,
      includeBuilding: true,
    );
    final shown = boxedUnits(raw, b, asOfX);
    if (shown.isEmpty) return null;
    var x1 = shown.first.x1;
    var x2 = shown.first.x2;
    var high = shown.first.high;
    var low = shown.first.low;
    for (final u in shown) {
      if (u.x1 < x1) x1 = u.x1;
      if (u.x2 > x2) x2 = u.x2;
      if (u.high > high) high = u.high;
      if (u.low < low) low = u.low;
    }
    final open = shown.first.open.clamp(low, high).toDouble();
    final close = shown.last.close.clamp(low, high).toDouble();
    final confirmed = k2SecondDynamicBar(parentKn, asOfX) != null;
    return <K1Bar>[
      K1Bar(
        idx: 0,
        dir: 1,
        x1: x1,
        x2: x2,
        open: open,
        high: high,
        low: low,
        close: close,
        confirmX: confirmed ? asOfX : asOfX + 1,
      ),
    ];
  }

  List<KlineCombineFrame> displayCombineFrames(int displayKn) {
    final cached = memo[displayKn];
    if (cached != null) return cached;
    List<KlineCombineFrame> frames;
    if (displayKn <= 0) {
      frames = applyPreFirstFractalMode(
        bundle.frames,
        mode: mode,
        subWindow: subWindow,
        earlyDynamicUnit: earlyDynamicUnit,
      );
    } else {
      frames = levelDisplayCombineFrames(displayKn);
      if (frames.isEmpty && displayKn == 1) {
        frames = bundle.k1CombineFrames;
      }
    }
    frames = dropCovered(frames);
    memo[displayKn] = frames;
    return frames;
  }

  List<K1Bar> knDynamicLegs(int parentDisplayKn, int asOfX) {
    if (parentDisplayKn < 0 || asOfX < 0 || bars.isEmpty) return const [];
    final frames = displayCombineFrames(parentDisplayKn);
    if (frames.length < 2) return const [];
    final legs = <K1Bar>[];
    for (var j = 2; j <= frames.length; j++) {
      final anchor = frames[j - 1];
      final afx = anchor.fx;
      if ((afx != 'TOP' && afx != 'BOTTOM') || anchor.x2 <= anchor.x1) break;
      final anchorTop = afx == 'TOP';
      final polePrice = anchorTop ? anchor.high : anchor.low;
      final poleIdx = barWithPrice(anchor.x1, anchor.x2, polePrice,
          useHigh: anchorTop);
      if (poleIdx < 0) break;
      final dirUp = !anchorTop;
      K1Bar? leg;
      if (j < frames.length) {
        final endFrame = frames[j];
        final efx = endFrame.fx;
        if ((efx == 'TOP' || efx == 'BOTTOM') && endFrame.x2 > endFrame.x1) {
          final endPrice = dirUp ? endFrame.high : endFrame.low;
          final endIdx = barWithPrice(endFrame.x1, endFrame.x2, endPrice,
              useHigh: dirUp);
          if (endIdx < 0) break;
          leg = K1Bar(
            idx: j,
            dir: dirUp ? 1 : -1,
            x1: poleIdx < endIdx ? poleIdx : endIdx,
            x2: poleIdx > endIdx ? poleIdx : endIdx,
            open: polePrice,
            high: polePrice > endPrice ? polePrice : endPrice,
            low: polePrice < endPrice ? polePrice : endPrice,
            close: endPrice,
            confirmX: endIdx,
          );
        }
      }
      leg ??= openEndedDynamicLeg(
        idx: j,
        dir: dirUp ? 1 : -1,
        poleIdx: poleIdx,
        polePrice: polePrice,
        asOfX: asOfX,
      );
      if (leg == null) break;
      legs.add(leg);
    }
    return legs;
  }

  K1Bar? openEndedDynamicLeg({
    required int idx,
    required int dir,
    required int poleIdx,
    required double polePrice,
    required int asOfX,
  }) {
    int? extremeIdx;
    double? extremePrice;
    if (dir > 0) {
      var hi = double.negativeInfinity;
      for (var i = poleIdx; i <= asOfX && i < bars.length; i++) {
        if (bars[i].high > hi) {
          hi = bars[i].high;
          extremeIdx = i;
          extremePrice = hi;
        }
      }
    } else {
      var lo = double.infinity;
      for (var i = poleIdx; i <= asOfX && i < bars.length; i++) {
        if (bars[i].low < lo) {
          lo = bars[i].low;
          extremeIdx = i;
          extremePrice = lo;
        }
      }
    }
    if (extremeIdx == null || extremePrice == null || extremeIdx <= poleIdx) {
      return null;
    }
    // 末根进行中 K 的右端跟到当前根（2026-12-11 用户确认），与 painter 同口径。
    final endX = extremeIdx > asOfX ? extremeIdx : asOfX;
    return K1Bar(
      idx: idx,
      dir: dir,
      x1: poleIdx,
      x2: endX,
      open: polePrice,
      high: polePrice > extremePrice ? polePrice : extremePrice,
      low: polePrice < extremePrice ? polePrice : extremePrice,
      close: extremePrice,
      confirmX: asOfX + 1,
    );
  }

  int barWithPrice(int x1, int x2, double price, {required bool useHigh}) {
    if (bars.isEmpty) return -1;
    final a = x1 < 0 ? 0 : x1;
    var b = x2;
    if (b >= bars.length) b = bars.length - 1;
    if (a > b || a >= bars.length) return -1;
    for (var i = a; i <= b; i++) {
      final p = useHigh ? bars[i].high : bars[i].low;
      if ((p - price).abs() < 1e-9) return i;
    }
    return -1;
  }

  K1Bar? k2SecondDynamicBar(int parentDisplayKn, int asOfX) {
    if (parentDisplayKn < 0 || asOfX < 0 || bars.isEmpty) return null;
    // 镜像 widget：与首分型前统一取轨同一个 idx=1 口径（2026-11-26 全层同构）。
    return buildPreFirstSecondBar(
      bars: bars,
      parentFrames: displayCombineFrames(parentDisplayKn),
      asOf: asOfX,
    );
  }

  List<KlineCombineFrame> levelDisplayCombineFrames(int kn) {
    final unitLevel = kn - 1;
    final b = bundleAt(unitLevel);
    if (b == null) return const [];
    final barsForCombine = bars.where((x) => x.idx <= asOf).toList();
    var virtualUnits = asOfLevelVirtualK1Bars(
      levels: bundle.levels,
      barFeatures: bundle.barFeatures,
      level: unitLevel,
      asOf: asOf,
      includeBuilding: true,
    );
    if (virtualUnits.isEmpty || barsForCombine.isEmpty) return const [];

    if (earlyDynamicUnit && kn >= 1) {
      final parentFrames = displayCombineFrames(kn - 1);
      if (parentFrames.isNotEmpty) {
        final dyn = buildPreFirstDynamicK1Bars(
          bars: bars,
          parentFrames: parentFrames,
          asOf: asOf,
        );
        if (dyn.isNotEmpty) {
          final parentHead = parentFrames.first;
          if (mode == PreFirstFractalMode.highHigh ||
              mode == PreFirstFractalMode.lowLow) {
            virtualUnits = dropDegenerateSeed(virtualUnits);
            if (unitLevel >= 1) {
              final chain = preFirstDynChain(unitLevel, asOf);
              if (chain != null) {
                virtualUnits = chain;
              } else {
                final spanned = openingSpanOfParent(unitLevel, asOf);
                virtualUnits =
                    (spanned != null && spanned.isNotEmpty) ? spanned : dyn;
              }
            } else if (dyn.length == 2 && !fxIsUnknownCodeUnit(parentHead.fx)) {
              final end = parentHead.x2;
              virtualUnits = [
                for (final u in virtualUnits)
                  if (u.x1 <= end && u.x2 > end)
                      K1Bar(
                        idx: u.idx,
                        dir: u.dir,
                        x1: u.x1,
                        x2: end,
                        open: u.open,
                        high: u.high,
                        low: u.low,
                        close: u.close,
                        confirmX: u.confirmX,
                      )
                    else
                      u,
              ];
              final hasSecond = virtualUnits.any((u) => u.x1 >= end);
              if (!hasSecond) {
                virtualUnits = <K1Bar>[...virtualUnits, dyn[1]];
              }
            }
          }
        }
      }
    }

    if (kn >= 2 && earlyDynamicUnit) {
      final ready = pairFxStamped(kn - 2);
      final spanned = openingSpanOfParent(kn - 1, asOf);
      if (!ready || spanned == null) return const [];
    }

    final jEvents = <FractalJudgmentEvent>[];
    final displayFrames = computeK1CombineFrames(
      barsForCombine,
      virtualUnits,
      truncationCheck: truncationCheck,
      mode: mode,
      judgmentEvents: jEvents,
    );
    if (displayFrames.isEmpty) return const [];
    displayJudgmentEvents[kn] = jEvents;
    return applyPreFirstFractalMode(
      displayFrames,
      mode: mode,
      subWindow: subWindow,
      earlyDynamicUnit: earlyDynamicUnit,
    );
  }

  /// K2 窗口蜡烛（unitLevel=1）最终 K1Bar 列表（含 _withK2Dynamic 补的第 1 根及续接腿）。
  /// 镜像 `_levelUnitViewsForLevel` + `_withK2Dynamic` 的最终 K1Bar 列表。
  /// [unitLevel] 是结构层：K2 窗口=1，K3 窗口=2，K1 窗口=0。
  List<K1Bar> knCandleUnits(int unitLevel) {
    final b = bundleAt(unitLevel);
    if (b == null) return const [];
    var virtualUnits = asOfLevelVirtualK1Bars(
      levels: bundle.levels,
      barFeatures: bundle.barFeatures,
      level: unitLevel,
      asOf: asOf,
      includeBuilding: true,
    );
    List<K1Bar>? candleDyn;
    var waitConfirm = false;
    if (earlyDynamicUnit && unitLevel >= 1) {
      final parentFrames = displayCombineFrames(unitLevel);
      if (parentFrames.isNotEmpty) {
        final dyn = buildPreFirstDynamicK1Bars(
          bars: bars,
          parentFrames: parentFrames,
          asOf: asOf,
        );
        if (dyn.isNotEmpty) {
          candleDyn = dyn;
          final parentHead = parentFrames.first;
          final parentPreFirst = parentHead.beforeFirstStandardFx ||
              fxIsUnknownCodeUnit(parentHead.fx);
          if (virtualUnits.isEmpty) {
            virtualUnits = dyn;
          } else if (!parentPreFirst &&
              virtualUnits.length == 1 &&
              dyn.length == 2 &&
              !fxIsUnknownCodeUnit(parentHead.fx)) {
            virtualUnits = <K1Bar>[...virtualUnits, dyn[1]];
          }
        }
      }
    }
    if (earlyDynamicUnit && unitLevel >= 1) {
      final ready = pairFxStamped(unitLevel - 1);
      if (!ready) {
        waitConfirm = true;
        virtualUnits = const [];
      } else {
        final spanned = openingSpanOfParent(unitLevel, asOf);
        if (spanned != null) {
          virtualUnits = spanned;
        } else if (candleDyn != null && candleDyn.isNotEmpty) {
          virtualUnits = candleDyn;
        }
      }
    }
    if (waitConfirm) return const [];
    final boxed = boxedUnits(virtualUnits, b, asOf);
    if (boxed.length != 1) return boxed;
    final second = k2SecondDynamicBar(unitLevel, asOf);
    if (second == null) return boxed;
    final legs = knDynamicLegs(unitLevel, asOf);
    final chain = <K1Bar>[second, ...legs];
    final head = boxed.single;
    final cut = chain.first.x1;
    final headEnd = head.x2 > cut && head.x1 <= cut ? cut : head.x2;
    final headBar = K1Bar(
      idx: head.idx,
      dir: head.dir,
      x1: head.x1,
      x2: headEnd,
      open: head.open,
      high: head.high,
      low: head.low,
      close: head.close,
      confirmX: head.confirmX,
    );
    return <K1Bar>[headBar, ...chain];
  }

  /// 镜像 widget `_preFirstDynChain`：开口跨度 + idx=1 + 续接腿。
  List<K1Bar>? preFirstDynChain(int unitLevel, int asOfX) {
    if (unitLevel < 1 || asOfX < 0) return null;
    final spanned = openingSpanOfParent(unitLevel, asOfX);
    if (spanned == null || spanned.isEmpty) return null;
    final second = k2SecondDynamicBar(unitLevel, asOfX);
    if (second == null) return null;
    final legs = knDynamicLegs(unitLevel, asOfX);
    final head = spanned.first;
    final cut = second.x1;
    final headEnd = head.x2 > cut && head.x1 <= cut ? cut : head.x2;
    final headBar = K1Bar(
      idx: head.idx,
      dir: head.dir,
      x1: head.x1,
      x2: headEnd,
      open: head.open,
      high: head.high,
      low: head.low,
      close: head.close,
      confirmX: head.confirmX,
    );
    return <K1Bar>[headBar, second, ...legs];
  }


  int poleIdxInFrame(int x1, int x2, {required bool useHigh}) {
    final a = x1 < 0 ? 0 : x1;
    var b = x2;
    if (b >= bars.length) b = bars.length - 1;
    if (a > b || a >= bars.length) return -1;
    var best = a;
    var bp = useHigh ? double.negativeInfinity : double.infinity;
    for (var i = a; i <= b; i++) {
      final p = useHigh ? bars[i].high : bars[i].low;
      if (useHigh ? p > bp : p < bp) {
        bp = p;
        best = i;
      }
    }
    return best;
  }
}

