import 'pre_first_fractal_compute.dart';
import '../models/bar_crosshair_feature.dart';
import '../models/fractal_judgment_event.dart';
import '../models/k1_bar.dart';
import '../models/kline_bar.dart';
import '../models/kline_combine_frame.dart';
import '../models/level_models.dart';
import '../models/pre_first_fractal_mode.dart';
import 'chart_view_compute.dart';
import 'first_fractal_rule.dart';
import 'k1_combine_compute.dart';
import 'level_unit_bar_view_compute.dart';

/// 退化种子（单根、高低相等）会把下沿抬成实体价，挡住后面的取高。
/// 旁边已有跨多根的动态 K 时丢掉这颗针，让最低价留在那根 K 上。
List<K1Bar> _dropDegenerateSeed(List<K1Bar> units) {
  final hasSpan = units.any((u) => u.x2 > u.x1);
  if (!hasSpan) return units;
  final kept = units.where((u) => u.x2 > u.x1 || u.high != u.low).toList();
  return kept.isEmpty ? units : kept;
}

/// 按 asOf 构造统一展示轨的工厂：回测求值 / 十字 / 诊断共用同一入口，
/// 内部固定取父层 K{n+1} 的展示框与承载单元（禁止调用方自传本层框）。
typedef DisplayTrackAt = DisplayTrackComputer Function(int asOf);

/// 展示轨计算公共入口：从主图私有逻辑原样抽出，行为零变化。
///
/// 汇总了「某层实际画出来的合并框」与「某结构层的蜡烛单元视图」，
/// 供主图绘制与比值/斜率/节奏/回归/回测共用，避免各自维护一套展示轨。
class DisplayTrackComputer {
  DisplayTrackComputer({
    required this.bars,
    required this.levels,
    required this.barFeatures,
    required this.combineFrames,
    required this.k1CombineFrames,
    this.segAsOf,
    this.subWindow = false,
    this.earlyDynamicUnit = true,
    this.preFirstFractalMode = PreFirstFractalMode.defaultMode,
    this.truncationCheck = true,
    Map<int, List<FractalJudgmentEvent>>? displayJudgmentEvents,
  }) : displayJudgmentEvents = displayJudgmentEvents ?? {};

  final List<KlineBar> bars;
  final List<LevelBundle> levels;
  final List<BarCrosshairFeature> barFeatures;
  final List<KlineCombineFrame> combineFrames;
  final List<KlineCombineFrame> k1CombineFrames;
  final int? segAsOf;
  final bool subWindow;
  final bool earlyDynamicUnit;
  final PreFirstFractalMode preFirstFractalMode;
  final bool truncationCheck;

  /// 展示轨合并框重放发射的分型判断事件（displayKn → 事件列表）。
  final Map<int, List<FractalJudgmentEvent>> displayJudgmentEvents;

  /// 该层「视觉合并框」缓存：合并框绘制与「只有 1 个合并框不画连线」共用一份结果。
  final Map<int, List<KlineCombineFrame>> _displayFramesMemo = {};

  /// 各结构层蜡烛单元缓存：同一展示轨实例内比值/斜率/节奏/回归共用一份结果。
  final Map<int, List<LevelUnitBarView>> _unitViewsMemo = {};
  /// 各层承载单元（K1Bar）缓存：frames / poleUnits 多次读取同一层时不重复构造。
  final Map<int, List<K1Bar>> _poleUnitsMemo = {};
  /// `asOfLevelVirtualK1Bars` 结果缓存（按 `level|asOf`）：
  /// 展示框、承载单元、首分型前开口跨度会反复取同一层同一 asOf 的基础单元。
  final Map<String, List<K1Bar>> _asOfVirtualUnitsMemo = {};

  /// 首分型前统一取轨判为「本层不出生」的窗口号（随缓存键一起清空）。
  final Set<int> _preFirstUnborn = {};

  /// 缓存键：步进/十字线/as-of/层数/模式任一变化都必须重算。
  /// 注意不能把 displayKn 放进公共键，否则逐层访问会互相清空缓存。
  String? _displayFramesMemoKey;

  String _trackStateKey() => '${segAsOf ?? -1}|${bars.length}|'
      '${bars.isEmpty ? -1 : bars.last.idx}|${combineFrames.length}|'
      '${levels.length}|$earlyDynamicUnit|${preFirstFractalMode.name}|'
      '$subWindow|$truncationCheck';

  void _ensureTrackState() {
    final key = _trackStateKey();
    if (_displayFramesMemoKey == key) return;
    _displayFramesMemo.clear();
    _unitViewsMemo.clear();
    _poleUnitsMemo.clear();
    _asOfVirtualUnitsMemo.clear();
    _preFirstUnborn.clear();
    _displayFramesMemoKey = key;
  }

  /// 取 displayKn 层实际画出来的合并框列表（全模式、全层同构）。
  List<KlineCombineFrame> displayFrames(int displayKn) {
    _ensureTrackState();
    final cached = _displayFramesMemo[displayKn];
    if (cached != null) return cached;
    List<KlineCombineFrame> frames;
    if (displayKn <= 0) {
      frames = _mergePreFractalFrames(combineFrames);
    } else if (displayKn == 1 && !earlyDynamicUnit) {
      frames = k1CombineFrames;
    } else {
      frames = _levelDisplayCombineFrames(displayKn);
      // 无 levels 单元的旧回退：K1 仍以永久合并帧为准。
      // 首分型前「本层不出生」时不回退（否则永久帧会把不该出现的框画回来）。
      if (frames.isEmpty && displayKn == 1 && !_preFirstUnborn.contains(1)) {
        frames = k1CombineFrames;
      }
    }
    // 同一段被两只框表示时只留外层那只（典型：预锚/活跃单元与已冻结单元同 x1）。
    frames = _dropCoveredCombineFrames(frames);
    _displayFramesMemo[displayKn] = frames;
    return frames;
  }

  /// 窗口 Kn 的蜡烛单元（结构层 kn-1），供连线/闸门按「承载单元」取盖章框极点用。
  /// K0 没有本层单元，返回空。
  List<K1Bar> poleUnitsOfLevel(int displayKn) {
    if (displayKn < 1) return const [];
    final cached = _poleUnitsMemo[displayKn];
    if (cached != null) return cached;
    final out = <K1Bar>[
      for (final v in unitViewsForLevel(displayKn - 1))
        K1Bar(
          idx: v.bar.idx,
          dir: v.bar.dir,
          x1: v.bar.x1,
          x2: v.bar.x2,
          open: v.bar.open,
          high: v.bar.high,
          low: v.bar.low,
          close: v.bar.close,
          confirmX: v.bar.confirmX,
        ),
    ];
    _poleUnitsMemo[displayKn] = out;
    return out;
  }

  /// 取某结构层 `unitLevel` 的单元 view（用于合并框横向对齐 / KN 指标画淡实体），
  /// 含十字线 as-of 重算。**参数是结构层（单元所在层），不是窗口号**：
  /// 窗口 Kn 的 K 蜡烛传 `kn-1`，K1 窗口的 level 0 同口径。
  List<LevelUnitBarView> unitViewsForLevel(int unitLevel) {
    _ensureTrackState();
    final cached = _unitViewsMemo[unitLevel];
    if (cached != null) return cached;
    final computed = _computeUnitViewsForLevel(unitLevel);
    _unitViewsMemo[unitLevel] = computed;
    return computed;
  }

  /// 取某结构层展示轨的基础虚拟单元（全模式、全层同构）。
  ///
  /// 子窗口（层级分窗 / K 线画板）无论是否开启十字线，都必须按「bars 末根 asOf」
  /// 用 [asOfLevelVirtualK1Bars]（含构建中）重建，不能因为 `segAsOf == null`
  /// 退回引擎快照 [levelBundleVirtualK1Bars]：否则步进末态与十字线停在末根时，
  /// Kn 蜡烛会拿到不同的单元跨度（2026-12-18 修复：K2 首单元 0..5 vs 0..11）。
  /// 首分型前动态链等改写都在这个基础列表上做，绝不跳过 as-of 重建。
  /// 单图仍保持原口径（不走子窗口分支）。
  List<K1Bar> _baseVirtualUnits(int unitLevel, LevelBundle bundle) {
    final asOf = segAsOf;
    if (asOf != null) {
      return _asOfVirtualUnits(unitLevel, asOf);
    }
    if (subWindow && bars.isNotEmpty) {
      return _asOfVirtualUnits(unitLevel, bars.last.idx);
    }
    return levelBundleVirtualK1Bars(bundle);
  }

  /// 按 asOf 重建某结构层基础虚拟单元（同层同 asOf 只算一次）。
  ///
  /// 冻结历史直接取本层 `unitBars` 的真实冻结区间（按 confirmX/x2 <= asOf 过滤），
  /// 不能用 `asOfLevelSegments` 的极点段代替单元——那段只保存结构极点跨度，
  /// 首段会出现 `0..0` 退化跨度，导致后续按父层极点重复派生单元、裁出零跨度鬼单元。
  List<K1Bar> _asOfVirtualUnits(int unitLevel, int asOf) {
    final key = '$unitLevel|$asOf';
    final cached = _asOfVirtualUnitsMemo[key];
    if (cached != null) return cached;
    LevelBundle? bundle;
    for (final b in levels) {
      if (b.level == unitLevel) {
        bundle = b;
        break;
      }
    }
    if (bundle == null) return const [];
    final out = <K1Bar>[
      for (final u in bundle.unitBars)
        if (u.confirmX <= asOf && u.x2 <= asOf) levelUnitToK1Bar(u),
    ];
    LevelSnap? snap;
    if (asOf < barFeatures.length && barFeatures[asOf].idx == asOf) {
      for (final ls in barFeatures[asOf].levels) {
        if (ls.level == unitLevel) {
          snap = ls;
          break;
        }
      }
    } else {
      for (final f in barFeatures) {
        if (f.idx != asOf) continue;
        for (final ls in f.levels) {
          if (ls.level == unitLevel) {
            snap = ls;
            break;
          }
        }
        if (snap != null) break;
      }
    }
    final unitIdx = snap?.unitIdx;
    if (unitIdx != null) {
      final s = snap!;
      final contained = out.any((v) => v.idx == unitIdx && v.x2 >= s.unitX2);
      if (!contained && s.unitX1 >= 0 && s.unitX2 >= s.unitX1) {
        out.add(K1Bar(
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
    }
    if (out.isEmpty) {
      final fallback = asOfLevelVirtualK1Bars(
        levels: levels,
        barFeatures: barFeatures,
        level: unitLevel,
        asOf: asOf,
        includeBuilding: true,
      );
      _asOfVirtualUnitsMemo[key] = fallback;
      return fallback;
    }
    _asOfVirtualUnitsMemo[key] = out;
    return out;
  }

  List<LevelUnitBarView> _computeUnitViewsForLevel(int unitLevel) {
    LevelBundle? bundle;
    for (final b in levels) {
      if (b.level == unitLevel) {
        bundle = b;
        break;
      }
    }
    if (bundle == null) return const [];
    final asOf = segAsOf;
    var virtualUnits = _baseVirtualUnits(unitLevel, bundle);
    // 本层引擎单元数（动态链 / 统一取轨替换之前），与合并框轨同一个数；
    // _withK2Dynamic 的闸门必须与合并框轨共用同一判据（2026-12-16）。
    final engineUnitCount = virtualUnits.length;
    final dynChainModeAllowed =
        preFirstDynamicChainModeAllowed(preFirstFractalMode);
    // 首分型前各层统一取轨（全层同构 · 2026-11-26 用户确认）：与合并框轨同一个函数。
    final asOfU = asOf ?? (bars.isEmpty ? -1 : bars.last.idx);
    final unified = preFirstUnits(unitLevel + 1, asOfU, virtualUnits);
    if (unified != null) {
      if (unified.isEmpty) return const [];
      return levelUnitViewsFromVirtualK1Bars(
        unified,
        frozenIdx: confirmedUnitIdx(unified, asOfU),
      );
    }
    // 首分型前「父层首框 → 本层动态 K」（2026-11-19 全层同构）：
    // - 本层还没有任何单元 → 用父层首框生成首根（固定映射）；
    // - 本层只有首根且父层已出两元素章 → 追加第二根（极值区间）。
    // 动态 K 不下传：父层只取 `displayFrames(unitLevel)`，不再往上递归。
    //
    // K1 窗口（unitLevel == 0，本层 K 在结构层 0）同样适用（2026-11-26 用户确认）：
    // 原先 `unitLevel >= 1` 的层级特例让 K1 直接画引擎单元——父层首框只有 1 根时，
    // 引擎若冻结了零长度首段，K1 左侧就多出一根「一字单元」。层级特例违反全层同构，去掉。
    List<K1Bar>? candleDyn;
    var waitConfirm = false;
    if (earlyDynamicUnit) {
      // 窗口 Kn 的 K 在结构层 kn-1。它的上一层是窗口 K(n-1)，也就是 displayKn=unitLevel。
      final parentFrames = displayFrames(unitLevel);
      final asOfX = asOf ?? (bars.isEmpty ? -1 : bars.last.idx);
      if (parentFrames.isNotEmpty && asOfX >= 0) {
        final dyn = buildPreFirstDynamicK1Bars(
          bars: bars,
          parentFrames: parentFrames,
          asOf: asOfX,
        );
        final parentHead = parentFrames.first;
        final parentPreFirst = parentHead.beforeFirstStandardFx ||
            fxIsUnknownCodeUnit(parentHead.fx);
        if (unitLevel == 0) {
          // K1 窗口：与合并框轨同源。
          // 1) 退化种子（单根、高低相等的一字单元）旁边已有跨多根的 K 时丢掉；
          // 2) 父层首框只有 1 根 → 本层只有 idx=0 这一根动态 K（AGENTS「首分型前
          //    动态 K」第 4 条）；引擎若冻结了零长度首段，该一字单元一律不画，
          //    两种取轨路径（asOf 重算 / bundle）都回到 dyn；
          // 3) 首框多于 1 根且已出二元素章 → 末根夹到框右端并补第二根。
          // 档位闸门与合并框轨一致：只有高高/低低走这里，种子框按引擎原框画。
          if (dynChainModeAllowed) {
            virtualUnits = _dropDegenerateSeed(virtualUnits);
            final parentSingleBar = parentHead.x2 <= parentHead.x1;
            if (dyn.isNotEmpty && parentSingleBar && virtualUnits.length <= 1) {
              candleDyn = dyn;
              virtualUnits = dyn;
            } else if (dyn.isNotEmpty &&
                !parentPreFirst &&
                virtualUnits.length == 1 &&
                dyn.length >= 2 &&
                !fxIsUnknownCodeUnit(parentHead.fx)) {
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
        } else if (dyn.isNotEmpty && dynChainModeAllowed) {
          candleDyn = dyn;
          // 与合并框轨同一条闸门（preFirstDynChainAllowed）：本层已有 2 根及以上
          // 单元时不得再用动态链整轨替换，否则蜡烛停在首链末端、框与连线却继续
          // （2026-12-03 K2/K3 后段「有框有线、没有 K」）。
          final dynAllowed = preFirstDynChainAllowed(
            ownUnitCount: virtualUnits.length,
            earlyDynamicUnit: earlyDynamicUnit,
            unifiedApplied: false,
          );
          // 开口跨度改成上一层首框的固定映射；本层已有的其它 K 不动。
          if (dynAllowed && virtualUnits.isEmpty) {
            virtualUnits = dyn;
          } else if (dynAllowed &&
              !parentPreFirst &&
              virtualUnits.length == 1 &&
              dyn.length == 2 &&
              !fxIsUnknownCodeUnit(parentHead.fx)) {
            virtualUnits = <K1Bar>[...virtualUnits, dyn[1]];
          }
        }
      }
    }
    // K2 及以上：再上一层还没有二元素章，说明上一层还没有确认 K，本层动态 K 不出生。
    if (earlyDynamicUnit && unitLevel >= 1) {
      final ready = _pairFxStamped(unitLevel - 1);
      if (!ready) {
        waitConfirm = true;
        virtualUnits = const [];
      } else {
        final asOfX = asOf ?? (bars.isEmpty ? -1 : bars.last.idx);
        final spanned = _openingSpanOfParent(unitLevel, asOfX);
        // 同上：本层已有 2 根及以上单元时，开口跨度不得覆盖整轨。
        final dynAllowed = preFirstDynChainAllowed(
          ownUnitCount: virtualUnits.length,
          earlyDynamicUnit: earlyDynamicUnit,
          unifiedApplied: false,
        );
        // 档位闸门与合并框轨一致：种子框档不生成/不替换动态链。
        if (dynChainModeAllowed && dynAllowed && spanned != null) {
          virtualUnits = spanned;
        } else if (dynChainModeAllowed &&
            dynAllowed &&
            candleDyn != null &&
            candleDyn.isNotEmpty) {
          virtualUnits = candleDyn;
        }
      }
    }
    if (waitConfirm) return const [];
    if (virtualUnits.isNotEmpty) {
      final parentHeadFrames = displayFrames(unitLevel);
      final parentFormal = parentHeadFrames.isNotEmpty &&
          !parentHeadFrames.first.beforeFirstStandardFx;
      if (parentFormal) {
        // 首根重算必须先于尾段派生：否则尾段仍按引擎旧首框起算，
        // 重算后首框扩张会与尾段/冻结单元重叠（全层同构，禁止层级特例）。
        virtualUnits = _rebaseHeadOnParentFrame(
          virtualUnits,
          unitLevel: unitLevel,
        );
      }
      virtualUnits = _syncTailUnitsWithParentDisplay(
        unitLevel,
        asOf ?? (bars.isEmpty ? -1 : bars.last.idx),
        virtualUnits,
      );
    }
    if (virtualUnits.isEmpty &&
        bundle.unitBars.isEmpty &&
        bundle.activeUnit == null &&
        bundle.pendingUnit == null) {
      return const [];
    }
    if (asOf != null) {
      final frozenIdx = <int>{
        // 与 virtualUnits 同层：该层已冻结段 idx（段 idx 与单元 idx 一对一）
        for (final s in asOfLevelSegments(
          levels: levels,
          level: unitLevel,
          asOf: asOf,
        ))
          s.idx,
      };
      // 展示轨按上一层盖章极点新切出的已确认尾段（confirmX <= asOf）也要进冻结侧，
      // 否则会和后面的动态单元一起被当成「仅一根 active」，前一根被丢掉。
      if (virtualUnits.isNotEmpty && virtualUnits.last.confirmX > asOf) {
        for (final u in virtualUnits) {
          if (u.confirmX <= asOf) frozenIdx.add(u.idx);
        }
      }
      return _withK2Dynamic(
        unitLevel,
        levelUnitViewsFromVirtualK1Bars(
          _rebaseHeadOnParentFrame(
            _boxedCandleUnits(virtualUnits, bundle, asOf),
            unitLevel: unitLevel,
          ),
          frozenIdx: frozenIdx,
        ),
        asOf,
        engineUnitCount: engineUnitCount,
      );
    } else if (subWindow && bars.isNotEmpty) {
      // 子窗口展示轨：蜡烛必须与合并框同源，且与十字线停在末根完全一致。
      // 基础虚拟单元已由 [_baseVirtualUnits] 按 bars 末根 asOf 重建（含构建中）；
      // 首分型前动态链只在这个基础上改写，不得退回 `unitBars + activeUnit`。
      final tail = bars.last.idx;
      final frozenIdx = <int>{
        for (final s in asOfLevelSegments(
          levels: levels,
          level: unitLevel,
          asOf: tail,
        ))
          s.idx,
      };
      if (virtualUnits.isNotEmpty && virtualUnits.last.confirmX > tail) {
        for (final u in virtualUnits) {
          if (u.confirmX <= tail) frozenIdx.add(u.idx);
        }
      }
      return _withK2Dynamic(
        unitLevel,
        levelUnitViewsFromVirtualK1Bars(
          _rebaseHeadOnParentFrame(
            _boxedCandleUnits(
              virtualUnits,
              bundle,
              tail,
            ),
            unitLevel: unitLevel,
          ),
          frozenIdx: frozenIdx,
        ),
        tail,
        engineUnitCount: engineUnitCount,
      );
    } else {
      final tail = bars.isNotEmpty ? bars.last.idx : 0;
      final baseUnits = virtualUnits.isNotEmpty
          ? virtualUnits
          : levelBundleVirtualK1Bars(bundle);
      final boxedUnits = _rebaseHeadOnParentFrame(
        _boxedCandleUnits(baseUnits, bundle, tail),
        unitLevel: unitLevel,
      );
      return _withK2Dynamic(
        unitLevel,
        levelUnitViewsFromVirtualK1Bars(
          boxedUnits,
          frozenIdx: confirmedUnitIdx(boxedUnits, tail),
        ),
        tail,
        engineUnitCount: engineUnitCount,
      );
    }
  }

  /// 上一层（Kn-1）画面上最新一根 K 的收盘（含动态）；K1 的上一层是 K0 原始 K，返回 null。
  double? _parentTailClose(int parentDisplayKn, int asOf) {
    if (parentDisplayKn < 1) return null;
    LevelUnitBar? last;
    for (final v in unitViewsForLevel(parentDisplayKn - 1)) {
      if (v.bar.x1 <= asOf) last = v.bar;
    }
    return last?.close;
  }

  /// 开口那根后面补动态 K 链：第 1 根（上一层首框极点 → 右组极点），
  /// 右组盖章转确认后由 [_knDynamicLegs] 续接 idx=2、3…。
  List<LevelUnitBarView> _withK2Dynamic(
    int unitLevel,
    List<LevelUnitBarView> views,
    int asOf, {
    required int engineUnitCount,
  }) {
    if (views.isEmpty || asOf < 0) return views;
    final gate = preFirstCandleDynamicGate(
      unitLevel: unitLevel,
      engineUnitCount: engineUnitCount,
      viewCount: views.length,
      earlyDynamicUnit: earlyDynamicUnit,
      preFirstFractalMode: preFirstFractalMode,
    );
    if (gate == PreFirstCandleDynamicGate.none) return views;
    // 首分型前动态链只属于首分型前；上一层首框已走出标准分型后，尾段统一由
    // [_syncTailUnitsWithParentDisplay] 按上一层展示轨盖章极点派生（全层同构）。
    final parentFrames = displayFrames(unitLevel);
    if (parentFrames.isNotEmpty &&
        !parentFrames.first.beforeFirstStandardFx) {
      return views;
    }
    if (gate == PreFirstCandleDynamicGate.appendLegs) {
      final extraLegs = _knDynamicLegs(unitLevel, asOf);
      if (extraLegs.isEmpty) return views;
      final units = <K1Bar>[
        for (final v in views)
          K1Bar(
            idx: v.bar.idx,
            dir: v.bar.dir,
            x1: v.bar.x1,
            x2: v.bar.x2,
            open: v.bar.open,
            high: v.bar.high,
            low: v.bar.low,
            close: v.bar.close,
            confirmX: v.bar.confirmX,
          ),
      ];
      final appended = appendDynamicLegs(units: units, legs: extraLegs);
      if (identical(appended, units)) return views;
      final extended = followTailCloseOnLastLeg(
        appended,
        asOf: asOf,
        tailClose: _parentTailClose(unitLevel, asOf),
      );
      final last = extended.length - 1;
      final frozenIdx = <int>{
        for (var i = 0; i < extended.length; i++)
          if (i < last || extended[i].confirmX <= asOf) extended[i].idx,
      };
      return levelUnitViewsFromVirtualK1Bars(extended, frozenIdx: frozenIdx);
    }
    final second = _k2SecondDynamicBar(unitLevel, asOf, tail: true);
    if (second == null) return views;
    final legs = _knDynamicLegs(unitLevel, asOf);
    final chain = followTailCloseOnLastLeg(
      <K1Bar>[second, ...legs],
      asOf: asOf,
      tailClose: legs.isEmpty ? null : _parentTailClose(unitLevel, asOf),
    );
    final head = views.single.bar;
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
    final frozenIdx = <int>{head.idx};
    for (final u in chain) {
      if (u.confirmX <= asOf) frozenIdx.add(u.idx);
    }
    return levelUnitViewsFromVirtualK1Bars(
      <K1Bar>[headBar, ...chain],
      frozenIdx: frozenIdx,
    );
  }

  /// 首分型前本层动态链（蜡烛轨与合并框轨同源，2026-11-24）。
  List<K1Bar>? _preFirstDynChain(
    int unitLevel,
    LevelBundle bundle,
    int asOfX,
  ) {
    if (unitLevel < 1 || asOfX < 0) return null;
    final spanned = _openingSpanOfParent(unitLevel, asOfX);
    if (spanned == null || spanned.isEmpty) return null;
    final second = _k2SecondDynamicBar(unitLevel, asOfX, tail: true);
    if (second == null) return null;
    final legs = _knDynamicLegs(unitLevel, asOfX);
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

  /// 第 1 根动态 K：上一层首框多于 1 根且已有二元素时，从分型极点到右组极点。
  K1Bar? _k2SecondDynamicBar(int parentDisplayKn, int asOf, {bool tail = false}) {
    if (parentDisplayKn < 0 || asOf < 0 || bars.isEmpty) return null;
    final tailClose = tail ? _parentTailClose(parentDisplayKn, asOf) : null;
    return buildPreFirstSecondBar(
      bars: bars,
      parentFrames: displayFrames(parentDisplayKn),
      asOf: asOf,
      close: tailClose,
    );
  }

  /// 全层同构：本层单元尾段由上一层展示轨的盖章框极点派生。
  ///
  /// K0→K1 本来就由引擎按上一窗口（K0 展示合并框）的实时状态推进；K1→K2、
  /// K2→K3… 也必须同一口径：上一层画面刚盖出的分型极点（含由动态 K 参与盖出的章）
  /// 要立刻成为本层 K 的转折点，而不是等 Rust 上一层确认后下一拍才传下来。
  ///
  /// 只改「最后一个已冻结单元之后」的尾段：已冻结的历史单元保持原样；
  /// 从最后一个冻结单元收盘（上一层已盖章极点）起，按上一层展示轨的盖章极点顺序
  /// 依次切出已确认子单元（路线 A：开/收取起/终极点价、高/低取起终点包络），
  /// 最后接一根进行中的动态子单元（到 asOf，2026-12-26 A1：无上下影线包络 + 共享同侧极值）。
  List<K1Bar> _syncTailUnitsWithParentDisplay(
    int unitLevel,
    int asOf,
    List<K1Bar> units,
  ) {
    if (unitLevel < 0 || asOf < 0 || units.isEmpty || bars.isEmpty) {
      return units;
    }
    final parentFrames = displayFrames(unitLevel);
    if (parentFrames.isEmpty) return units;
    // 首分型前走各自既定动态链口径，这里只接管正式分型阶段。
    if (parentFrames.first.beforeFirstStandardFx) return units;
    final frozenIdx = <int>{
      for (final s in asOfLevelSegments(
        levels: levels,
        level: unitLevel,
        asOf: asOf,
      ))
        s.idx,
    };
    if (frozenIdx.isEmpty) return units;

    final parentUnits =
        unitLevel >= 1 ? poleUnitsOfLevel(unitLevel) : const <K1Bar>[];
    final poles = <LevelLineEndpoint>[];
    final fxs = <String>[];
    final poleFrameX2 = <int>[];
    for (final f in parentFrames) {
      if (f.fx != 'TOP' && f.fx != 'BOTTOM') continue;
      final ep = framePoleForLines(
        bars,
        f,
        asOf,
        parentUnits,
        refineUnitEndpointToFirstBar: true,
      );
      if (ep == null) continue;
      if (poles.isNotEmpty && poles.last.barIdx == ep.barIdx) {
        poles[poles.length - 1] = ep;
        fxs[fxs.length - 1] = f.fx;
        poleFrameX2[poleFrameX2.length - 1] = f.x2;
        continue;
      }
      poles.add(ep);
      fxs.add(f.fx);
      poleFrameX2.add(f.x2);
    }
    if (poles.isEmpty) return units;

    // 首框重算后，引擎已冻结的后续单元若仍按旧首框起点生成，会和重算后的
    // 首框重叠（如 601098 idx3239 K5 的 0..1618 与 508..2617）。
    // 冻结历史保留，但重叠左段裁到前一根右沿并按父层区间/极点重算四价；
    // 完全被前一根覆盖的冻结单元按同一根 K 线处理直接丢弃（全层同构）。
    final keptFrozen = <K1Bar>[];
    var overlapAdjusted = false;
    var gapAdjusted = false;
    for (final u in units) {
      if (!frozenIdx.contains(u.idx)) continue;
      if (keptFrozen.isEmpty) {
        keptFrozen.add(u);
        continue;
      }
      final prev = keptFrozen.last;
      if (u.x2 <= prev.x2) {
        overlapAdjusted = true;
        continue;
      }
      if (u.x1 < prev.x2) {
        overlapAdjusted = true;
        final rebuilt = _reclipOverlappedFrozenUnit(
          unit: u,
          prev: prev,
          poles: poles,
        );
        if (rebuilt != null) keptFrozen.add(rebuilt);
        continue;
      }
      if (u.x1 > prev.x2) {
        // 首框重算缩窄后，引擎冻结单元仍可能按旧首框右沿起算，
        // 在 prev.x2 与 u.x1 之间留下空隙（如 300949 idx539 K4 的 65→405）。
        // 必须先用父层盖章极点补齐缺失腿；补不齐则丢弃这份旧锚冻结段，
        // 由后面的父层极点统一派生，禁止把带空隙的旧单元直接当锚点保留。
        gapAdjusted = true;
        var bx = prev.x2;
        var bp = _unitPolePrice(prev, poles);
        for (final p in poles) {
          if (p.barIdx <= bx || p.barIdx > u.x1) continue;
          keptFrozen.add(_derivedDisplayLeg(
            idx: -1,
            prevX: bx,
            prevPrice: bp,
            p: p,
          ));
          bx = p.barIdx;
          bp = p.price;
        }
        if (bx != u.x1 || u.x2 <= bx) continue;
        keptFrozen.add(u);
        continue;
      }
      keptFrozen.add(u);
    }
    if (keptFrozen.isEmpty) return units;
    var normalizedFrozen = keptFrozen;
    if (gapAdjusted) {
      // 补腿后必须重排 idx，保持单元序列连续（冻结单元的原值除 idx 外不改）。
      var seq = keptFrozen.first.idx;
      normalizedFrozen = <K1Bar>[
        for (final u in keptFrozen)
          K1Bar(
            idx: seq++,
            dir: u.dir,
            x1: u.x1,
            x2: u.x2,
            open: u.open,
            high: u.high,
            low: u.low,
            close: u.close,
            confirmX: u.confirmX,
          ),
      ];
    }
    final anchor = normalizedFrozen.last;

    // 2026-12-26 选项 A 用户确认（全层同构 · 修复 300418 K0 idx=13 误判）：
    // 父层已盖章的反向极点若恰落在 anchor.x2 上（如 000735 K0 idx=20：K1 框 1
    // [17..19] 盖 BOTTOM 章且 pole=17@10.41），不能被 `p.barIdx > anchor.x2` 过滤掉；
    // 判定「本柱末端方向」用 anchor.dir（而非 fxs.first：普通 Action::First 的 fxs.first
    // 是起点而非终点！），且严格要求 poleFrameX2[i] > anchor.x2（防止把本柱自身右沿
    // 的极点如 300418 K1 TOP@12 [11..12] 误判为反向新极点）。
    final anchorEndTop = anchor.dir >= 0;
    final anchorEndPrice = anchor.close;
    bool isBoundaryReversePole(int i) {
      final p = poles[i];
      if (p.barIdx != anchor.x2) return false;
      if (poleFrameX2[i] <= anchor.x2) return false;
      final isReverseFx = anchorEndTop ? fxs[i] == 'BOTTOM' : fxs[i] == 'TOP';
      if (!isReverseFx) return false;
      return (p.price - anchorEndPrice).abs() > 1e-9;
    }

    final newerIdx = <int>[
      for (var i = 0; i < poles.length; i++)
        if (poles[i].barIdx > anchor.x2 || isBoundaryReversePole(i)) i,
    ];

    final out = <K1Bar>[
      if (overlapAdjusted || gapAdjusted)
        ...normalizedFrozen
      else
        for (final u in units)
          if (u.idx <= anchor.idx) u,
    ];
    var nextIdx = anchor.idx + 1;
    var prevX = anchor.x2;
    var prevPrice = anchor.close;
    LevelLineEndpoint? anchorPole;
    for (var i = 0; i < poles.length; i++) {
      if (poles[i].barIdx == anchor.x2 && !isBoundaryReversePole(i)) {
        anchorPole = poles[i];
        break;
      }
    }
    if (anchorPole == null && anchor.idx == 0 && anchor.x2 > anchor.x1) {
      // 首框合成单元右沿是合并框边界，不一定恰好是分型极点所在根。
      // 必须按父层首框 fx 取对应极点（TOP→高点、BOTTOM→低点），不能只看
      // anchor.dir：重算后的首单元可能 dir=-1，但父层首框仍是 TOP，
      // 按低点匹配会漏掉高点极点并退回收盘（如 300949 idx504 K4）。
      final headFx = fxs.isNotEmpty ? fxs.first : '';
      bool samePrice(double a, double b) => (a - b).abs() <= 1e-9;
      for (var i = 0; i < poles.length; i++) {
        if (isBoundaryReversePole(i)) continue;
        final p = poles[i];
        if (p.barIdx < anchor.x1 || p.barIdx > anchor.x2) continue;
        if ((headFx == 'TOP' && samePrice(p.price, anchor.high)) ||
            (headFx == 'BOTTOM' && samePrice(p.price, anchor.low))) {
          anchorPole = p;
          break;
        }
      }
      if (anchorPole == null) {
        for (var i = 0; i < poles.length; i++) {
          if (isBoundaryReversePole(i)) continue;
          final p = poles[i];
          if (p.barIdx < anchor.x1 || p.barIdx > anchor.x2) continue;
          if (samePrice(p.price, anchor.high) ||
              samePrice(p.price, anchor.low)) {
            anchorPole = p;
            break;
          }
        }
      }
    }
    if (anchorPole != null) prevPrice = anchorPole.price;
    for (final i in newerIdx) {
      final p = poles[i];
      int? x2Override;
      if (p.barIdx <= prevX) {
        if (!isBoundaryReversePole(i)) continue;
        final maxEnd = asOf < bars.length ? asOf : bars.length - 1;
        var ext = poleFrameX2[i];
        if (ext > maxEnd) ext = maxEnd;
        if (ext <= prevX) ext = maxEnd;
        if (ext <= prevX) continue;
        x2Override = ext;
      }
      final leg = _alignSameSideWithPrev(
        out.isEmpty ? null : out.last,
        _derivedDisplayLeg(
          idx: nextIdx++,
          prevX: prevX,
          prevPrice: prevPrice,
          p: p,
          x2Override: x2Override,
        ),
      );
      out.add(leg);
      prevX = x2Override ?? p.barIdx;
      prevPrice = p.price;
    }

    // 关键：即使没有比锚点更靠右的新父层极点（newer 为空），也必须按父层区间
    // 真实极值重建/校准进行中尾段。不能直接 return units 沿用引擎活动单元——
    // 否则单图步进会保留引擎 active 的旧 open/high/low（如 300949 idx71 K3
    // 的 open/high=143、low=52.65，漏掉边界 K 47 的 52.58）。
    // 2026-12-26 A1 用户确认：动态尾段统一无上下影线包络 + 与前一根共享同侧极值。
    if (prevX < asOf) {
      final openDir = fxs.last == 'BOTTOM' ? 1 : -1;
      final range = _parentRangeExtremes(unitLevel, prevX, asOf);
      var open = prevPrice;
      if (out.isNotEmpty) {
        final prev = out.last;
        const eps = 1e-9;
        if ((prev.high - open).abs() > eps && (prev.low - open).abs() > eps) {
          open = openDir >= 0 ? prev.low : prev.high;
        }
      }
      final double high;
      final double low;
      final double close;
      if (openDir >= 0) {
        final rHi = range?.high ?? open;
        high = rHi > open ? rHi : open;
        low = open;
        close = high;
      } else {
        final rLo = range?.low ?? open;
        high = open;
        low = rLo < open ? rLo : open;
        close = low;
      }
      out.add(K1Bar(
        idx: nextIdx,
        dir: openDir,
        x1: prevX,
        x2: asOf,
        open: open,
        high: high,
        low: low,
        close: close,
        confirmX: asOf + 1,
      ));
    }
    return out;
  }

  /// 相邻单元同侧极值衔接（与 Rust `kn_align_same_side_open` 同源 · 2026-12-26 方案 A）。
  K1Bar _alignSameSideWithPrev(K1Bar? prev, K1Bar cur) {
    if (prev == null) return cur;
    const eps = 1e-9;
    if ((prev.high - cur.high).abs() <= eps ||
        (prev.low - cur.low).abs() <= eps) {
      return cur;
    }
    final up = cur.close > cur.open
        ? true
        : (cur.close < cur.open ? false : cur.dir >= 0);
    final double open;
    if (cur.close > prev.high + eps) {
      open = prev.low;
    } else if (cur.close < prev.low - eps) {
      open = prev.high;
    } else {
      open = up ? prev.low : prev.high;
    }
    final close = cur.close;
    final high = open > close ? open : close;
    final low = open < close ? open : close;
    final dir = close > open ? 1 : (close < open ? -1 : (up ? 1 : -1));
    return K1Bar(
      idx: cur.idx,
      dir: dir,
      x1: cur.x1,
      x2: cur.x2,
      open: open,
      high: high,
      low: low,
      close: close,
      confirmX: cur.confirmX,
    );
  }

  ({double high, double low})? _parentRangeExtremes(
    int parentDisplayKn,
    int x1,
    int x2,
  ) {
    final lo = x1 < 0 ? 0 : x1;
    final hi = x2 >= bars.length ? bars.length - 1 : x2;
    if (lo > hi) return null;
    double? high;
    double? low;
    void take(double h, double l) {
      if (high == null || h > high!) high = h;
      if (low == null || l < low!) low = l;
    }

    if (parentDisplayKn < 1) {
      for (var i = lo; i <= hi; i++) {
        take(bars[i].high, bars[i].low);
      }
    } else {
      bool any = false;
      for (final v in unitViewsForLevel(parentDisplayKn - 1)) {
        final u = v.bar;
        if (u.x1 < lo || u.x2 > hi) continue;
        take(u.high, u.low);
        any = true;
      }
      if (!any) {
        for (final v in unitViewsForLevel(parentDisplayKn - 1)) {
          final u = v.bar;
          if (u.x2 < lo || u.x1 > hi) continue;
          take(u.high, u.low);
          any = true;
        }
      }
      if (!any) {
        for (var i = lo; i <= hi; i++) {
          take(bars[i].high, bars[i].low);
        }
      }
    }
    if (high == null || low == null) return null;
    return (high: high!, low: low!);
  }

  /// 按父层盖章极点派生一条腿（正式分型阶段尾段口径）。
  ///
  /// 路线 A（2026-12-25 用户确认 · 与引擎 `kn_confirmed_unit_ohlcv` 同口径）：
  /// 已确认子单元开/收取起/终极点价，高/低取起终点价包络，不扫区间真实极值；
  /// 相邻已确认单元共享同一极点价 → 相邻 K 线必有一端（H 或 L）相等。
  K1Bar _derivedDisplayLeg({
    required int idx,
    required int prevX,
    required double prevPrice,
    required LevelLineEndpoint p,
    int? x2Override,
  }) {
    final high = prevPrice > p.price ? prevPrice : p.price;
    final low = prevPrice < p.price ? prevPrice : p.price;
    final dir = p.price >= prevPrice ? 1 : -1;
    return K1Bar(
      idx: idx,
      dir: dir,
      x1: prevX,
      x2: x2Override ?? p.barIdx,
      open: prevPrice,
      high: high,
      low: low,
      close: p.price,
      confirmX: p.barIdx,
    );
  }

  /// 前一根单元端点对应的父层极点价：优先右端精确对齐的极点，
  /// 否则在单元框内取与端点同极值的父层极点（高低两端都匹配，不依赖
  /// 重算后可能失真的 unit.dir）；找不到退回收盘。
  double _unitPolePrice(K1Bar unit, List<LevelLineEndpoint> poles) {
    for (final p in poles) {
      if (p.barIdx == unit.x2) return p.price;
    }
    for (final p in poles) {
      if (p.barIdx < unit.x1 || p.barIdx > unit.x2) continue;
      if ((p.price - unit.high).abs() <= 1e-9 ||
          (p.price - unit.low).abs() <= 1e-9) {
        return p.price;
      }
    }
    return unit.close;
  }

  /// 引擎冻结单元左端与重算后的前一根单元重叠：保留右端与 idx/确认步，
  /// 左端裁到前一根右沿，按前一根端点极点价 + 单元终点极点价重算四价。
  /// 路线 A（2026-12-25）：低/高取起终点价包络，不扫区间真实极值。
  K1Bar? _reclipOverlappedFrozenUnit({
    required K1Bar unit,
    required K1Bar prev,
    required List<LevelLineEndpoint> poles,
  }) {
    final nx1 = prev.x2;
    final nx2 = unit.x2;
    if (nx1 >= nx2) return null;
    final startPrice = _unitPolePrice(prev, poles);
    var endPrice = unit.close;
    for (final p in poles) {
      if (p.barIdx == nx2) {
        endPrice = p.price;
        break;
      }
    }
    final high = startPrice > endPrice ? startPrice : endPrice;
    final low = startPrice < endPrice ? startPrice : endPrice;
    final dir = endPrice >= startPrice ? 1 : -1;
    return K1Bar(
      idx: unit.idx,
      dir: dir,
      x1: nx1,
      x2: nx2,
      open: startPrice,
      high: high,
      low: low,
      close: endPrice,
      confirmX: unit.confirmX,
    );
  }

  /// idx>=2 的续接动态 K（2026-11-24 口径，全层同构）。
  List<K1Bar> _knDynamicLegs(int parentDisplayKn, int asOf) {
    if (parentDisplayKn < 0 || asOf < 0 || bars.isEmpty) return const [];
    final frames = displayFrames(parentDisplayKn);
    if (frames.length < 2) return const [];
    final legs = <K1Bar>[];
    for (var j = 2; j <= frames.length; j++) {
      final anchor = frames[j - 1];
      final afx = anchor.fx;
      if ((afx != 'TOP' && afx != 'BOTTOM') || anchor.x2 <= anchor.x1) break;
      final anchorTop = afx == 'TOP';
      final polePrice = anchorTop ? anchor.high : anchor.low;
      final poleIdx = _barWithPrice(
        anchor.x1,
        anchor.x2,
        polePrice,
        useHigh: anchorTop,
      );
      if (poleIdx < 0) break;
      final dirUp = !anchorTop;
      K1Bar? leg;
      if (j < frames.length) {
        final endFrame = frames[j];
        final efx = endFrame.fx;
        if ((efx == 'TOP' || efx == 'BOTTOM') && endFrame.x2 > endFrame.x1) {
          final endPrice = dirUp ? endFrame.high : endFrame.low;
          final endIdx = _barWithPrice(
            endFrame.x1,
            endFrame.x2,
            endPrice,
            useHigh: dirUp,
          );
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
      leg ??= _openEndedDynamicLeg(
        idx: j,
        dir: dirUp ? 1 : -1,
        poleIdx: poleIdx,
        polePrice: polePrice,
        asOf: asOf,
      );
      if (leg == null) break;
      legs.add(leg);
    }
    return legs;
  }

  K1Bar? _openEndedDynamicLeg({
    required int idx,
    required int dir,
    required int poleIdx,
    required double polePrice,
    required int asOf,
  }) {
    int? extremeIdx;
    double? extremePrice;
    if (dir > 0) {
      var hi = double.negativeInfinity;
      for (var i = poleIdx; i <= asOf && i < bars.length; i++) {
        if (bars[i].high > hi) {
          hi = bars[i].high;
          extremeIdx = i;
          extremePrice = hi;
        }
      }
    } else {
      var lo = double.infinity;
      for (var i = poleIdx; i <= asOf && i < bars.length; i++) {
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
    final endX = extremeIdx > asOf ? extremeIdx : asOf;
    return K1Bar(
      idx: idx,
      dir: dir,
      x1: poleIdx,
      x2: endX,
      open: polePrice,
      high: polePrice > extremePrice ? polePrice : extremePrice,
      low: polePrice < extremePrice ? polePrice : extremePrice,
      close: extremePrice,
      confirmX: asOf + 1,
    );
  }

  int _barWithPrice(int x1, int x2, double price, {required bool useHigh}) {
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

  /// 虚拟 K1 bar → LevelUnitBarView（冻在 unitBars，未冻当 active）。
  List<LevelUnitBarView> levelUnitViewsFromVirtualK1Bars(
    List<K1Bar> units, {
    required Set<int> frozenIdx,
  }) {
    if (units.isEmpty) return const [];
    final frozenBars = <LevelUnitBar>[];
    LevelUnitBar? active;
    for (final u in units) {
      final bar = LevelUnitBar(
        idx: u.idx,
        dir: u.dir,
        x1: u.x1,
        x2: u.x2,
        open: u.open,
        high: u.high,
        low: u.low,
        close: u.close,
        confirmX: u.confirmX,
      );
      if (frozenIdx.contains(u.idx)) {
        frozenBars.add(bar);
      } else {
        active = bar;
      }
    }
    return buildLevelUnitBarViews(frozenBars, activeUnit: active);
  }

  /// **仅用于 K 蜡烛**，合并框与连线保持原单元列表口径。
  List<K1Bar> _boxedCandleUnits(
    List<K1Bar> units,
    LevelBundle bundle,
    int asOf,
  ) {
    if (units.isEmpty || bars.isEmpty) return units;
    LevelConfirm? firstFx;
    for (final c in bundle.confirms) {
      if (c.used) {
        firstFx = c;
        break;
      }
    }
    if (firstFx == null) return units;
    final firstFxX1 = firstFx.fractalX1;
    final firstFxX2 = firstFx.fractalX2;
    if (firstFxX2 < firstFxX1 || firstFxX1 < 0) return units;
    return boxedFirstFractalCandleBars(
      units: units,
      bars: bars,
      firstFractalX1: firstFxX1,
      firstFractalX2: firstFxX2,
      asOf: asOf,
    );
  }

  /// 首分型前各层统一取轨入口（全层同构 · 2026-11-26 用户确认）。
  List<K1Bar>? preFirstUnits(int kn, int asOfX, List<K1Bar> engineUnits) {
    if (!earlyDynamicUnit || kn < 1 || asOfX < 0 || bars.isEmpty) return null;
    if (preFirstFractalMode != PreFirstFractalMode.highHigh &&
        preFirstFractalMode != PreFirstFractalMode.lowLow) {
      return null;
    }
    final parent = displayFrames(kn - 1);
    if (parent.isEmpty) return null;
    final head = parent.first;
    final engineCount = _dropDegenerateSeed(engineUnits).length;
    if (!preFirstUnifiedAllowed(
      engineUnitCount: engineCount,
      headBeforeFirstStandardFx: head.beforeFirstStandardFx,
    )) {
      return null;
    }
    double? headOpen;
    double? headClose;
    double? tailClose;
    int? firstParentUnitX2;
    if (kn >= 2 && parent.isNotEmpty) {
      final h = head;
      LevelUnitBar? fu;
      LevelUnitBar? lu;
      LevelUnitBar? last;
      for (final v in unitViewsForLevel(kn - 2)) {
        final u = v.bar;
        if (u.x1 <= asOfX) last = u;
        if (u.x1 < h.x1 || u.x2 > h.x2) continue;
        fu ??= u;
        lu = u;
      }
      headOpen = fu?.open;
      headClose = lu?.close;
      tailClose = last?.close;
      firstParentUnitX2 = fu?.x2;
    }
    return buildPreFirstUnifiedUnits(
      bars: bars,
      parentFrames: parent,
      asOf: asOfX,
      headOpen: headOpen,
      headClose: headClose,
      tailClose: tailClose,
      firstParentUnitX2: firstParentUnitX2,
      legs: _knDynamicLegs(kn - 1, asOfX),
    );
  }

  /// 本层首根 K（idx=0）按父层展示轨首框重算跨度与高/低（2026-12-06 用户明确 · 全层同构）。
  List<K1Bar> _rebaseHeadOnParentFrame(
    List<K1Bar> units, {
    required int unitLevel,
  }) {
    if (units.isEmpty) return units;
    if (unitLevel < 1) return units;
    final parentFrames = displayFrames(unitLevel);
    if (parentFrames.isEmpty) return units;
    final head = parentFrames.first;
    if (head.fx != 'TOP' && head.fx != 'BOTTOM') return units;
    final used = _usedConfirmOfLevel(unitLevel);
    if (used == null) return units;
    if (used.fractalX1 == head.x1 && used.fractalX2 == head.x2) return units;
    final x1 = head.x1 < 0 ? 0 : head.x1;
    var x2 = head.x2 >= bars.length ? bars.length - 1 : head.x2;
    final asOf = segAsOf;
    if (asOf != null && x2 > asOf) x2 = asOf;
    if (x2 <= x1 || x1 >= bars.length) return units;
    var high = bars[x1].high;
    var low = bars[x1].low;
    for (var i = x1 + 1; i <= x2; i++) {
      if (bars[i].high > high) high = bars[i].high;
      if (bars[i].low < low) low = bars[i].low;
    }
    double? headOpen;
    double? headClose;
    int? firstParentUnitX2;
    for (final v in unitViewsForLevel(unitLevel - 1)) {
      final c = v.bar;
      if (c.x1 < head.x1 || c.x2 > head.x2) continue;
      headOpen ??= c.open;
      firstParentUnitX2 ??= c.x2;
      headClose = c.close;
    }
    // 首分型前父层首框扩张后，后续旧引擎单元可能落在新首框内部（如 000563
    // idx2153 K5 的 0..1518 与 718..1150/1150..1518）或仍按旧首框起点生成。
    // 不能只替换 idx=0 再原样保留 rest；必须按当前父层首框、右组与续接腿
    // 统一重建本层单元序列（全层同构，共享路径）。
    final asOfX = asOf ?? (bars.isEmpty ? -1 : bars.last.idx);
    if (head.beforeFirstStandardFx && asOfX >= 0) {
      final rebuilt = buildPreFirstUnifiedUnits(
        bars: bars,
        parentFrames: parentFrames,
        asOf: asOfX,
        headOpen: headOpen,
        headClose: headClose,
        tailClose: _parentTailClose(unitLevel, asOfX),
        firstParentUnitX2: firstParentUnitX2,
        legs: _knDynamicLegs(unitLevel, asOfX),
      );
      if (rebuilt.isNotEmpty) return rebuilt;
    }
    final rest = units.skip(1).toList();
    final u = units.first;
    // 2026-12-25 首根 idx=0 无影线包络口径；2026-12-26 用户确认（全层同构）：
    // H/L 仍扫完整 [x1..x2]（首框内全部 K），时间跨度右沿调节到极点根 pole.idx
    // （当 pole.idx > x1）。
    final top = head.fx == 'TOP';
    final dir = top ? 1 : -1;
    final pole = preFirstTrueExtreme(bars, x1, x2, high: top);
    final spanX2 = (pole != null && pole.idx > x1) ? pole.idx : x2;
    return <K1Bar>[
      K1Bar(
        idx: u.idx,
        dir: dir,
        x1: x1,
        x2: spanX2,
        open: top ? low : high,
        high: high,
        low: low,
        close: top ? high : low,
        confirmX: u.confirmX,
      ),
      ...rest,
    ];
  }

  /// 该结构层「已用于段端点」的首个确认（引擎确认记录的分型框跨度来源）。
  LevelConfirm? _usedConfirmOfLevel(int unitLevel) {
    for (final b in levels) {
      if (b.level != unitLevel) continue;
      for (final c in b.confirms) {
        if (c.used) return c;
      }
      return null;
    }
    return null;
  }

  /// 已确认（confirmX <= asOf）的单元 idx：进冻结侧画实线，其余为动态虚线。
  Set<int> confirmedUnitIdx(List<K1Bar> units, int asOf) =>
      {for (final u in units) if (u.confirmX <= asOf) u.idx};

  /// 这一层首框是否已经盖上二元素分型。下一层的确认 K、再下一层的动态 K 都等这个章。
  bool _pairFxStamped(int displayKn) {
    if (displayKn < 0) return false;
    final frames = displayFrames(displayKn);
    if (frames.isEmpty) return false;
    final fx = frames.first.fx;
    return fx == 'TOP' || fx == 'BOTTOM';
  }

  /// 上一层画面上的确认 K 和动态 K，合成下一层那一根首动态 K。
  List<K1Bar>? _openingSpanOfParent(int parentKn, int asOf) {
    final parentLevel = parentKn - 1;
    if (parentLevel < 0 || asOf < 0) return null;
    LevelBundle? bundle;
    for (final b in levels) {
      if (b.level == parentLevel) {
        bundle = b;
        break;
      }
    }
    if (bundle == null) return null;
    final raw = _asOfVirtualUnits(parentLevel, asOf);
    final shown = _boxedCandleUnits(raw, bundle, asOf);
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
    // 2026-12-25 首根 idx=0 无影线包络口径：高/低仍取合成区间真实极值；
    // 开/收改为两端极值，方向按最高/最低谁先出现（同根兜底阳线）。
    var firstHi = -1;
    var firstLo = -1;
    for (var i = 0; i < shown.length; i++) {
      final u = shown[i];
      if (firstHi < 0 && (u.high - high).abs() < 1e-9) firstHi = i;
      if (firstLo < 0 && (u.low - low).abs() < 1e-9) firstLo = i;
    }
    final dir = firstHi >= 0 && firstLo >= 0 && firstHi < firstLo ? -1 : 1;
    final open = (dir > 0 ? low : high).clamp(low, high).toDouble();
    final close = (dir > 0 ? high : low).clamp(low, high).toDouble();
    final confirmed = _k2SecondDynamicBar(parentKn, asOf) != null;
    return <K1Bar>[
      K1Bar(
        idx: 0,
        dir: dir,
        x1: x1,
        x2: x2,
        open: open,
        high: high,
        low: low,
        close: close,
        confirmX: confirmed ? asOf : asOf + 1,
      ),
    ];
  }

  List<KlineCombineFrame> _mergePreFractalFrames(
    List<KlineCombineFrame> frames,
  ) {
    return applyPreFirstFractalMode(
      frames,
      mode: preFirstFractalMode,
      subWindow: subWindow,
      earlyDynamicUnit: earlyDynamicUnit,
    );
  }

  /// 丢弃「被后面某只框完全覆盖」的重叠框。
  List<KlineCombineFrame> _dropCoveredCombineFrames(
    List<KlineCombineFrame> frames,
  ) {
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

  /// 展示轨合并框（与主图同一套虚拟单元，不另立口径）。
  List<KlineCombineFrame> _levelDisplayCombineFrames(int kn) {
    final unitLevel = kn - 1;
    LevelBundle? bundle;
    for (final b in levels) {
      if (b.level == unitLevel) {
        bundle = b;
        break;
      }
    }
    if (bundle == null) return const [];

    final asOf = segAsOf;
    final barsForCombine =
        asOf != null ? bars.where((b) => b.idx <= asOf).toList() : bars;
    var virtualUnits = _baseVirtualUnits(unitLevel, bundle);
    final asOfU = asOf ?? (bars.isEmpty ? -1 : bars.last.idx);
    final unified = preFirstUnits(kn, asOfU, virtualUnits);
    if (unified != null) {
      if (unified.isEmpty || barsForCombine.isEmpty) {
        _preFirstUnborn.add(kn);
        return const [];
      }
      virtualUnits = unified;
    }
    if (virtualUnits.isEmpty || barsForCombine.isEmpty) return const [];
    final engineUnitCount = virtualUnits.length;

    if (preFirstDynChainAllowed(
          ownUnitCount: engineUnitCount,
          earlyDynamicUnit: earlyDynamicUnit,
          unifiedApplied: unified != null,
        ) &&
        kn >= 1) {
      final parentFrames = displayFrames(kn - 1);
      final asOfX = asOf ?? (bars.isEmpty ? -1 : bars.last.idx);
      if (parentFrames.isNotEmpty && asOfX >= 0) {
        final dyn = buildPreFirstDynamicK1Bars(
          bars: bars,
          parentFrames: parentFrames,
          asOf: asOfX,
        );
        if (dyn.isNotEmpty) {
          final parentHead = parentFrames.first;
          if (preFirstDynamicChainModeAllowed(preFirstFractalMode)) {
            virtualUnits = _dropDegenerateSeed(virtualUnits);
            if (unitLevel >= 1) {
              final chain = _preFirstDynChain(unitLevel, bundle, asOfX);
              if (chain != null) {
                virtualUnits = chain;
              } else {
                final spanned = _openingSpanOfParent(unitLevel, asOfX);
                virtualUnits =
                    (spanned != null && spanned.isNotEmpty) ? spanned : dyn;
              }
            } else if (virtualUnits.length == 1 &&
                dyn.length == 2 &&
                !fxIsUnknownCodeUnit(parentHead.fx)) {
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

    final parentPreFirst = displayFrames(unitLevel).isNotEmpty &&
        displayFrames(unitLevel).first.beforeFirstStandardFx;
    if (!parentPreFirst && virtualUnits.isNotEmpty) {
      // 合并框轨与蜡烛轨同源：正式分型阶段必须先做首框重算，再派生尾段，
      // 否则首框跨度与尾段/冻结单元脱节，合并框会裂框或盖错章（全层同构）。
      virtualUnits = _rebaseHeadOnParentFrame(
        virtualUnits,
        unitLevel: unitLevel,
      );
    }
    if (parentPreFirst &&
        preFirstEngineUnitsUseParentHead(
          unitLevel: unitLevel,
          engineUnitCount: engineUnitCount,
          earlyDynamicUnit: earlyDynamicUnit,
          unifiedApplied: unified != null,
        )) {
      virtualUnits = appendDynamicLegs(
        units: _rebaseHeadOnParentFrame(virtualUnits, unitLevel: unitLevel),
        legs: _knDynamicLegs(unitLevel, asOfU),
      );
    }
    if (virtualUnits.isNotEmpty) {
      virtualUnits = _syncTailUnitsWithParentDisplay(
        unitLevel,
        asOfU,
        virtualUnits,
      );
    }

    if (unified == null && kn >= 2 && earlyDynamicUnit) {
      final ready = _pairFxStamped(kn - 2);
      final asOfX = asOf ?? (bars.isEmpty ? -1 : bars.last.idx);
      final spanned = _openingSpanOfParent(kn - 1, asOfX);
      if (!ready || spanned == null) return const [];
    }

    final judgmentEvents = <FractalJudgmentEvent>[];
    final frames = computeK1CombineFrames(
      barsForCombine,
      virtualUnits,
      truncationCheck: truncationCheck,
      mode: preFirstFractalMode,
      judgmentEvents: judgmentEvents,
    );
    if (frames.isEmpty) return const [];
    displayJudgmentEvents[kn] = judgmentEvents;
    return _mergePreFractalFrames(frames);
  }
}
