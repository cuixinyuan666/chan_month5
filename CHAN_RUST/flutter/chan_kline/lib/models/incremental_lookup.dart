import '../compute/adjacent_ratio_compute.dart';
import '../compute/chenhao_chip_compute.dart';
import '../compute/class_n_bs_compute.dart';
import '../compute/demark_compute.dart';
import '../compute/display_track_compute.dart';
import '../compute/divergence_compute.dart';
import '../compute/divergence_freeze_store.dart';
import '../compute/fractal_judgment_compute.dart';
import '../compute/fx_extend_line_compute.dart';
import '../compute/fx_pole_snug_compute.dart';
import '../compute/wnmr_segment_compute.dart';
import '../compute/kn_volume_series_compute.dart';
import '../compute/line_slope_compute.dart';
import '../compute/math_classic_compute.dart';
import '../compute/math_series_freeze_store.dart';
import '../compute/pre_first_fractal_compute.dart';
import '../compute/step_rhythm_compute.dart';
import '../compute/trend_line_compute.dart';
import '../compute/trend_model_compute.dart';
import '../ml/ml_bs_code.dart';
import 'bar_feature_lookup.dart';
import 'bar_crosshair_feature.dart';
import 'buy1_frame.dart';
import 'buy2_frame.dart';
import 'buy_n_frame.dart';
import 'chart_indicator.dart';
import 'k0_confirm_signal.dart';
import 'k0_line.dart';
import 'kline_bar.dart';
import 'kline_combine_bundle.dart';
import 'kline_combine_frame.dart';
import 'level_models.dart';
import 'math_indicator_config.dart';
import 'pre_first_fractal_mode.dart';
import 'sell1_frame.dart';
import 'sell2_frame.dart';
import 'sell_n_frame.dart';
import 'zs_frame.dart';
import '../compute/zs_signal_compute.dart';

/// 增量 Lookup：只写脏区间。全量组黄金参考仍是 [BarFeatureLookup.build]。
class IncrementalBarFeatureLookup {
  final Map<int, Map<String, dynamic>> byIdx = {};
  int _step = -1;
  int totalLevels = 0;
  int maxBsClass = 9;
  int _gen = 0;

  /// 窗口化种子：只建 [windowStart, windowEnd] 的行；其它位置按块调用 [_seed]
  /// 延迟补建。`_fullRows=true` 表示整表已在 byIdx 中。
  _LookupSeed? _seed;
  bool _fullRows = true;
  int _minBarIdx = 0;
  int _maxBarIdx = -1;
  static const int _windowBlock = 256;

  bool get isFull => _fullRows;

  final Set<String> _sureZs = {};
  final Map<String, ({int x1, int x2, int kn})> _unsureZs = {};

  /// 未确认中枢框上一次写进 lookup 的 seq（key 同 [_unsureZs]）。
  /// 框合并后 seq 会变，靠它把「旧 seq 盖住的那一段」清干净（V6）。
  final Map<String, int> _lastUnsureSeqByKey = {};
  final Set<String> _writtenHist = {};
  MathIndicatorConfig _mathCfg = const MathIndicatorConfig();
  MathSeriesFreezeStore? _mathFreeze;
  DivergenceFreezeStore? _diverFreeze;
  /// K0 量/笔增量缓存：每步只追加当根，禁止每步重扫全部 chip_tick_bins。
  final List<double> _k0Vol = [];
  final List<double> _k0Buy = [];
  final List<double> _k0Sell = [];
  final List<double> _k0Gray = [];
  final List<double> _k0Tick = [];
  final List<double> _k0BuyTick = [];
  final List<double> _k0SellTick = [];
  final List<double> _k0GrayTick = [];
  /// 回归通道已回写区间（按显示层）：父层端点一动整条换新，
  /// 增量必须「先清旧段再写新段」，否则新旧两条通道的值会混在同一层。
  final Map<int, ({int x1, int x2})> _regressSpan = {};

  /// 首分型前合并框口径（设置项）：tooltip 的 MG/MD 与主图绘制同源。
  PreFirstFractalMode _preFirstFractalMode = PreFirstFractalMode.defaultMode;
  bool _preFirstFractalSubWindow = false;
  bool _preFirstFractalEarly = true;
  bool _truncationCheck = true;

  /// 当前首分型前口径（供上层判断是否需要重种）。
  PreFirstFractalMode get preFirstFractalMode => _preFirstFractalMode;

  /// 设置首分型前口径；返回 true 表示口径变了（已写进 lookup 的 MG/MD 作废，
  /// 调用方需重建/重种）。
  bool configurePreFirstFractal({
    required PreFirstFractalMode mode,
    required bool subWindow,
    required bool earlyDynamicUnit,
  }) {
    if (_preFirstFractalMode == mode &&
        _preFirstFractalSubWindow == subWindow &&
        _preFirstFractalEarly == earlyDynamicUnit) {
      return false;
    }
    _preFirstFractalMode = mode;
    _preFirstFractalSubWindow = subWindow;
    _preFirstFractalEarly = earlyDynamicUnit;
    return true;
  }

  /// 按当前口径把 bundle 的合并框重排（K0 / 各层 / K1），其它字段不动。
  ({List<KlineCombineFrame> k0, List<LevelBundle> levels, List<KlineCombineFrame> k1})
      _pfOf(KlineCombineBundle b) {
    return (
      k0: applyPreFirstFractalMode(
        b.frames,
        mode: _preFirstFractalMode,
        subWindow: _preFirstFractalSubWindow,
        earlyDynamicUnit: _preFirstFractalEarly,
      ),
      levels: applyPreFirstFractalToLevels(
        b.levels,
        mode: _preFirstFractalMode,
        subWindow: _preFirstFractalSubWindow,
        earlyDynamicUnit: _preFirstFractalEarly,
      ),
      k1: applyPreFirstFractalMode(
        b.k1CombineFrames,
        mode: _preFirstFractalMode,
        subWindow: _preFirstFractalSubWindow,
        earlyDynamicUnit: _preFirstFractalEarly,
      ),
    );
  }

  int get gen => _gen;
  int get step => _step;
  bool get isEmpty => byIdx.isEmpty;

  void reset() {
    byIdx.clear();
    _step = -1;
    totalLevels = 0;
    maxBsClass = 9;
    _sureZs.clear();
    _unsureZs.clear();
    _lastUnsureSeqByKey.clear();
    _writtenHist.clear();
    _mathCfg = const MathIndicatorConfig();
    _mathFreeze = null;
    _diverFreeze = null;
    _k0Vol.clear();
    _k0Buy.clear();
    _k0Sell.clear();
    _k0Gray.clear();
    _k0Tick.clear();
    _k0BuyTick.clear();
    _k0SellTick.clear();
    _k0GrayTick.clear();
    _regressSpan.clear();
    _seed = null;
    _fullRows = true;
    _maxBarIdx = -1;
    _gen++;
  }

  BarFeatureLookup toLookup({
    List<CrosshairTooltipRow> zsAfterK0 = const [],
    Map<int, List<CrosshairTooltipRow>> knZsAfterKn = const {},
  }) {
    return BarFeatureLookup.fromCached(
      byIdx: byIdx,
      totalLevels: totalLevels,
      zsAfterK0: zsAfterK0,
      knZsAfterKn: knZsAfterKn,
      maxBsClass: maxBsClass,
    );
  }

  /// 确保 [idx] 这一行已在 byIdx（窗口化种子下按 256 根块延迟补建）。
  bool ensureRow(int idx) {
    if (byIdx.containsKey(idx)) return true;
    if (_fullRows || _seed == null) return false;
    if (idx < _minBarIdx || idx > _maxBarIdx) return false;
    final blockStart =
        _minBarIdx + ((idx - _minBarIdx) ~/ _windowBlock) * _windowBlock;
    var blockEnd = blockStart + _windowBlock - 1;
    if (blockEnd > _maxBarIdx) blockEnd = _maxBarIdx;
    final rows = _seed!.build(blockStart, blockEnd).byIdx;
    byIdx.addAll({for (final e in rows.entries) e.key: e.value});
    return byIdx.containsKey(idx);
  }

  /// 全量补齐（计优/回测/寻优/ML 等全历史消费者用）。
  void ensureFull() {
    if (_fullRows) return;
    final seed = _seed;
    if (seed == null) {
      _fullRows = true;
      return;
    }
    final rows = seed.build(null, null).byIdx;
    byIdx
      ..clear()
      ..addAll({for (final e in rows.entries) e.key: e.value});
    _fullRows = true;
  }

  /// 首包/回退：一次性 Full build 种仓（N=1 或 snapshot 回填）。
  void seedFromFull({
    required List<KlineBar> bars,
    required KlineCombineBundle bundle,
    Map<int, List<Buy1Frame>> buy1HistoryByKn = const {},
    Map<int, List<Sell1Frame>> sell1HistoryByKn = const {},
    Map<int, List<Buy2Frame>> buy2HistoryByKn = const {},
    Map<int, List<Sell2Frame>> sell2HistoryByKn = const {},
    Map<int, List<BuyNFrame>> buyNHistoryByKn = const {},
    Map<int, List<SellNFrame>> sellNHistoryByKn = const {},
    Map<int, List<AdjacentRatioPoint>> adjacentRatioHistoryByKn = const {},
    Map<int, List<StepRhythmLinePoint>> stepRhythmHistoryByKn = const {},
    Map<int, List<LineSlopePoint>> lineSlopeHistoryByKn = const {},
    Map<int, List<FractalJudgmentEvent>> judgmentHistoryByKn = const {},
    Map<int, List<ZsSignalEvent>> zsJudgmentHistoryByKn = const {},
    Map<int, List<ZsSignalEvent>> zsConfirmHistoryByKn = const {},
    Set<SubChartIndicator> subIndicators = const {},
    bool truncationCheck = true,
    MathIndicatorConfig mathIndicatorConfig = const MathIndicatorConfig(),
    MathSeriesFreezeStore? mathFreezeStore,
    DivergenceFreezeStore? diverFreezeStore,
    int maxBsClass = 9,
    DisplayTrackComputer? displayTrack,
    int? windowStart,
    int? windowEnd,
  }) {
    _truncationCheck = truncationCheck;
    final pf = _pfOf(bundle);
    final seed = _LookupSeed(
      bars: bars,
      bundle: bundle,
      k0: pf.k0,
      levels: pf.levels,
      k1: pf.k1,
      buy1HistoryByKn: buy1HistoryByKn,
      sell1HistoryByKn: sell1HistoryByKn,
      buy2HistoryByKn: buy2HistoryByKn,
      sell2HistoryByKn: sell2HistoryByKn,
      buyNHistoryByKn: buyNHistoryByKn,
      sellNHistoryByKn: sellNHistoryByKn,
      adjacentRatioHistoryByKn: adjacentRatioHistoryByKn,
      stepRhythmHistoryByKn: stepRhythmHistoryByKn,
      lineSlopeHistoryByKn: lineSlopeHistoryByKn,
      judgmentHistoryByKn: judgmentHistoryByKn,
      zsJudgmentHistoryByKn: zsJudgmentHistoryByKn,
      zsConfirmHistoryByKn: zsConfirmHistoryByKn,
      subIndicators: subIndicators,
      truncationCheck: truncationCheck,
      mathIndicatorConfig: mathIndicatorConfig,
      mathFreezeStore: mathFreezeStore,
      diverFreezeStore: diverFreezeStore,
      maxBsClass: maxBsClass,
      displayTrack: displayTrack,
    );
    final windowed = windowStart != null || windowEnd != null;
    final full = seed.build(
      windowed ? windowStart : null,
      windowed ? windowEnd : null,
    );
    _seed = windowed ? seed : null;
    _fullRows = !windowed;
    _minBarIdx = bars.isEmpty ? 0 : bars.first.idx;
    _maxBarIdx = bars.isEmpty ? -1 : bars.last.idx;
    byIdx
      ..clear()
      ..addAll({for (final e in full.byIdx.entries) e.key: e.value});
    _step = bars.isEmpty ? -1 : bars.last.idx;
    totalLevels = full.totalLevels;
    this.maxBsClass = full.maxBsClass;
    _sureZs.clear();
    _unsureZs.clear();
    _lastUnsureSeqByKey.clear();
    _writtenHist.clear();
    _rebuildRegressSpans();
    _bindMath(
      mathIndicatorConfig: mathIndicatorConfig,
      mathFreezeStore: mathFreezeStore,
      diverFreezeStore: diverFreezeStore,
    );
    _captureZsState(bundle);
    _markWrittenHistory(
      buy1HistoryByKn: buy1HistoryByKn,
      sell1HistoryByKn: sell1HistoryByKn,
      buy2HistoryByKn: buy2HistoryByKn,
      sell2HistoryByKn: sell2HistoryByKn,
      buyNHistoryByKn: buyNHistoryByKn,
      sellNHistoryByKn: sellNHistoryByKn,
      adjacentRatioHistoryByKn: adjacentRatioHistoryByKn,
      stepRhythmHistoryByKn: stepRhythmHistoryByKn,
      lineSlopeHistoryByKn: lineSlopeHistoryByKn,
      judgmentHistoryByKn: judgmentHistoryByKn,
      zsJudgmentHistoryByKn: zsJudgmentHistoryByKn,
      zsConfirmHistoryByKn: zsConfirmHistoryByKn,
    );
    _gen++;
  }

  /// 只更新当步脏区间。要求 [bars.last.idx] == 上一根 + 1。
  void applyStep({
    required List<KlineBar> bars,
    required KlineCombineBundle bundle,
    Map<int, List<Buy1Frame>> buy1HistoryByKn = const {},
    Map<int, List<Sell1Frame>> sell1HistoryByKn = const {},
    Map<int, List<Buy2Frame>> buy2HistoryByKn = const {},
    Map<int, List<Sell2Frame>> sell2HistoryByKn = const {},
    Map<int, List<BuyNFrame>> buyNHistoryByKn = const {},
    Map<int, List<SellNFrame>> sellNHistoryByKn = const {},
    Map<int, List<AdjacentRatioPoint>> adjacentRatioHistoryByKn = const {},
    Map<int, List<StepRhythmLinePoint>> stepRhythmHistoryByKn = const {},
    Map<int, List<LineSlopePoint>> lineSlopeHistoryByKn = const {},
    Map<int, List<FractalJudgmentEvent>> judgmentHistoryByKn = const {},
    Map<int, List<ZsSignalEvent>> zsJudgmentHistoryByKn = const {},
    Map<int, List<ZsSignalEvent>> zsConfirmHistoryByKn = const {},
    Set<SubChartIndicator> subIndicators = const {},
    bool truncationCheck = true,
    MathIndicatorConfig mathIndicatorConfig = const MathIndicatorConfig(),
    MathSeriesFreezeStore? mathFreezeStore,
    DivergenceFreezeStore? diverFreezeStore,
    int maxBsClass = 9,
    DisplayTrackComputer? displayTrack,
  }) {
    if (bars.isEmpty) return;
    _truncationCheck = truncationCheck;
    final bar = bars.last;
    final x = bar.idx;
    if (byIdx.isEmpty) {
      seedFromFull(
        bars: bars,
        bundle: bundle,
        buy1HistoryByKn: buy1HistoryByKn,
        sell1HistoryByKn: sell1HistoryByKn,
        buy2HistoryByKn: buy2HistoryByKn,
        sell2HistoryByKn: sell2HistoryByKn,
        buyNHistoryByKn: buyNHistoryByKn,
        sellNHistoryByKn: sellNHistoryByKn,
        adjacentRatioHistoryByKn: adjacentRatioHistoryByKn,
        stepRhythmHistoryByKn: stepRhythmHistoryByKn,
        lineSlopeHistoryByKn: lineSlopeHistoryByKn,
        judgmentHistoryByKn: judgmentHistoryByKn,
        zsJudgmentHistoryByKn: zsJudgmentHistoryByKn,
        zsConfirmHistoryByKn: zsConfirmHistoryByKn,
        subIndicators: subIndicators,
        truncationCheck: truncationCheck,
        mathIndicatorConfig: mathIndicatorConfig,
        mathFreezeStore: mathFreezeStore,
        diverFreezeStore: diverFreezeStore,
        maxBsClass: maxBsClass,
        displayTrack: displayTrack,
      );
      return;
    }
    if (x != _step + 1) {
      throw StateError('applyStep expected idx=${_step + 1}, got $x (reset+replay on step-back)');
    }
    BarCrosshairFeature? feat;
    if (bundle.barFeatures.isNotEmpty && bundle.barFeatures.last.idx == x) {
      feat = bundle.barFeatures.last;
    } else {
      for (var i = bundle.barFeatures.length - 1; i >= 0; i--) {
        if (bundle.barFeatures[i].idx == x) {
          feat = bundle.barFeatures[i];
          break;
        }
      }
    }
    final levelConfirmByX = <int, Map<int, LevelConfirm>>{};
    for (final lv in bundle.levels) {
      final m = <int, LevelConfirm>{};
      for (final c in lv.confirms) {
        if (c.x != x) continue;
        if (c.value == 1 || c.value == -1) m[c.x] = c;
      }
      levelConfirmByX[lv.level] = m;
    }

    byIdx[x] = {
      'idx': x,
      'time_ms': bar.timeMs,
      'time_text': bar.timeText,
      'weekday': feat?.weekday ?? '-',
      'merge_inner_seq': feat?.mergeInnerSeq ?? 0,
      'merge_count': feat?.mergeCount ?? 1,
      'merge_box_seq': feat?.mergeBoxSeq ?? -1,
      'combine_fx': feat?.combineFx ?? 'UNKNOWN',
      'combine_high': feat?.combineHigh ?? bar.high,
      'combine_low': feat?.combineLow ?? bar.low,
      'k1_idx': feat?.k1Idx,
      'k1_merge_inner_seq': feat?.k1MergeInnerSeq ?? 0,
      'k1_merge_count': feat?.k1MergeCount ?? 1,
      'k1_open': feat?.k1Open ?? 0,
      'k1_high': feat?.k1High ?? 0,
      'k1_low': feat?.k1Low ?? 0,
      'k1_close': feat?.k1Close ?? 0,
      'k1_volume': feat?.k1Volume ?? 0,
      'k1_combine_high': feat?.k1CombineHigh ?? 0,
      'k1_combine_low': feat?.k1CombineLow ?? 0,
      'k1_combine_fx': feat?.k1CombineFx ?? 'UNKNOWN',
      'levels': feat?.levels ?? const <LevelSnap>[],
      'level_confirms': {
        for (final e in levelConfirmByX.entries)
          if (e.value.containsKey(x)) e.key: e.value[x]!,
      },
      'open': bar.open,
      'high': bar.high,
      'low': bar.low,
      'close': bar.close,
      'volume': bar.volume,
      'amount': bar.amount,
      if (bar.metrics.isNotEmpty) 'metrics': Map<String, dynamic>.from(bar.metrics),
      'sub': <String, dynamic>{},
    };

    final pf = _pfOf(bundle);
    final barByIdx = <int, KlineBar>{};
    if (pf.k0.isNotEmpty) {
      final f = pf.k0.last;
      final lo = f.x1 < 0 ? 0 : f.x1;
      final hi = f.x2 < x ? f.x2 : x;
      for (var xi = lo; xi <= hi; xi++) {
        if (xi >= 0 && xi < bars.length && bars[xi].idx == xi) {
          barByIdx[xi] = bars[xi];
        }
      }
    }
    if (barByIdx[x] == null && bars.isNotEmpty) {
      barByIdx[x] = bars.last;
    }
    _patchLastCombine(pf.k0, barByIdx, x);
    _patchKnCombineBoxes(x, pf.levels, pf.k1);
    _writeKnCombineRangeAtX(bundle, bars, x);
    _writeK0ConfirmAtX(bundle.k0Confirms, x, subIndicators);
    _writeK1ConfirmAtX(bundle, x);
    _writeK0LineAtX(bundle.k0Lines, x);
    _writeK1SnapshotAtX(bundle, x);
    _writeVolumeTickAtX(bars, bundle, x);
    _writeBsAtX(
      x: x,
      buy1HistoryByKn: buy1HistoryByKn,
      sell1HistoryByKn: sell1HistoryByKn,
      buy2HistoryByKn: buy2HistoryByKn,
      sell2HistoryByKn: sell2HistoryByKn,
      buyNHistoryByKn: buyNHistoryByKn,
      sellNHistoryByKn: sellNHistoryByKn,
      buy1K0: bundle.buy1K0Frames,
      sell1K0: bundle.sell1K0Frames,
      buy2K0: bundle.buy2K0Frames,
      sell2K0: bundle.sell2K0Frames,
      buyNK0: bundle.buyNK0Frames,
      sellNK0: bundle.sellNK0Frames,
      subIndicators: subIndicators,
    );
    _writePeakDistAtX(bundle, bars, x);
    _writeJudgmentLayerInitAtX(bundle, x);
    _writeJudgmentAtX(bundle, judgmentHistoryByKn, x);
    _writeZsSignalsAtX(zsJudgmentHistoryByKn, zsConfirmHistoryByKn, x);
    _writeRatioRhythmSlopeAtX(
      adjacentRatioHistoryByKn: adjacentRatioHistoryByKn,
      stepRhythmHistoryByKn: stepRhythmHistoryByKn,
      lineSlopeHistoryByKn: lineSlopeHistoryByKn,
      x: x,
    );
    _writeTripleQuadTrendAtX(
      bars: bars,
      bundle: bundle,
      x: x,
    );
    _writeMathAll(
      bars: bars,
      bundle: bundle,
      asOf: x,
      mathIndicatorConfig: mathIndicatorConfig,
      mathFreezeStore: mathFreezeStore,
      diverFreezeStore: diverFreezeStore,
      onlyX: x,
      truncationCheck: truncationCheck,
    );
    _writeZsDirty(bundle, x);

    totalLevels = bundle.levels.length;
    var bsClassHi = maxBsClass < 3 ? 3 : maxBsClass;
    final observed = maxBuyNClassObserved(
      buyNHistoryByKn: buyNHistoryByKn,
      sellNHistoryByKn: sellNHistoryByKn,
    );
    if (observed > bsClassHi) bsClassHi = observed;
    if (bsClassHi < 9) bsClassHi = 9;
    this.maxBsClass = bsClassHi;
    _bindMath(
      mathIndicatorConfig: mathIndicatorConfig,
      mathFreezeStore: mathFreezeStore,
      diverFreezeStore: diverFreezeStore,
    );
    _step = x;
    if (!_fullRows) {
      final pf2 = _pfOf(bundle);
      _seed = _LookupSeed(
        bars: bars,
        bundle: bundle,
        k0: pf2.k0,
        levels: pf2.levels,
        k1: pf2.k1,
        buy1HistoryByKn: buy1HistoryByKn,
        sell1HistoryByKn: sell1HistoryByKn,
        buy2HistoryByKn: buy2HistoryByKn,
        sell2HistoryByKn: sell2HistoryByKn,
        buyNHistoryByKn: buyNHistoryByKn,
        sellNHistoryByKn: sellNHistoryByKn,
        adjacentRatioHistoryByKn: adjacentRatioHistoryByKn,
        stepRhythmHistoryByKn: stepRhythmHistoryByKn,
        lineSlopeHistoryByKn: lineSlopeHistoryByKn,
        judgmentHistoryByKn: judgmentHistoryByKn,
        zsJudgmentHistoryByKn: zsJudgmentHistoryByKn,
        zsConfirmHistoryByKn: zsConfirmHistoryByKn,
        subIndicators: subIndicators,
        truncationCheck: truncationCheck,
        mathIndicatorConfig: mathIndicatorConfig,
        mathFreezeStore: mathFreezeStore,
        diverFreezeStore: diverFreezeStore,
        maxBsClass: maxBsClass,
        displayTrack: displayTrack,
      );
      if (bars.isNotEmpty) {
        _minBarIdx = bars.first.idx;
        _maxBarIdx = bars.last.idx;
      }
    }
    _gen++;
  }

  /// 浅拷贝一行（含 sub），避免 asOf 覆盖写回步进仓。
  Map<String, dynamic> _cloneFeatRow(Map<String, dynamic> src) {
    final row = Map<String, dynamic>.from(src);
    final sub = src['sub'];
    if (sub is Map) {
      row['sub'] = Map<String, dynamic>.from(sub);
    }
    return row;
  }

  /// asOf 视图：冻结格只读 x<=asOf；结构用 asOf bundle 覆盖当前柱；三型/Math 只算 asOf 柱。
  /// 十字 tooltip 只读当前柱；历史格共享引用（不整表深拷贝），覆盖前 copy-on-write。
  BarFeatureLookup asOfView({
    required int asOf,
    required KlineCombineBundle asOfBundle,
    required List<KlineBar> prefixBars,
    List<CrosshairTooltipRow> zsAfterK0 = const [],
    Map<int, List<CrosshairTooltipRow>> knZsAfterKn = const {},
  }) {
    final view = <int, Map<String, dynamic>>{};
    // 窗口化：历史十字线落到尚未建表的块时，先补建该块（256 根），保证 tooltip 有值。
    if (!byIdx.containsKey(asOf)) ensureRow(asOf);
    for (final e in byIdx.entries) {
      if (e.key > asOf) continue;
      view[e.key] = e.value;
    }

    Map<String, dynamic> cow(int xi) {
      var row = view[xi];
      final src = byIdx[xi];
      if (row == null) {
        row = src != null
            ? _cloneFeatRow(src)
            : <String, dynamic>{'idx': xi, 'sub': <String, dynamic>{}};
        view[xi] = row;
        return row;
      }
      if (identical(row, src)) {
        row = _cloneFeatRow(row);
        view[xi] = row;
      }
      return row;
    }

    // 十字只改当前柱结构；禁止把末态合并框写回引擎，也禁止整表覆盖。
    cow(asOf);
    // 首分型前口径：十字 tooltip 的 MG/MD 与主图绘制同源。
    final pf = _pfOf(asOfBundle);
    final barByIdx = {for (final b in prefixBars) b.idx: b};
    for (final f in pf.k0) {
      if (asOf < f.x1 || asOf > f.x2) continue;
      var rangeHigh = double.negativeInfinity;
      var rangeLow = double.infinity;
      for (var xi = f.x1; xi <= f.x2 && xi <= asOf; xi++) {
        final b = barByIdx[xi];
        if (b == null) continue;
        if (b.high > rangeHigh) rangeHigh = b.high;
        if (b.low < rangeLow) rangeLow = b.low;
      }
      final row = cow(asOf);
      row['combine'] = {
        'x1': f.x1,
        'x2': f.x2,
        'high': f.high,
        'low': f.low,
        'fx': f.fx,
        'count': f.count,
        'in_merge': f.count > 1,
      };
      if (rangeHigh.isFinite && rangeLow.isFinite) {
        row['combine_range_high'] = rangeHigh;
        row['combine_range_low'] = rangeLow;
      }
    }
    for (final lv in pf.levels) {
      if (lv.level < 1) continue;
      for (final f in lv.combineFrames) {
        if (asOf < f.x1 || asOf > f.x2) continue;
        cow(asOf)['combine_box_${lv.level}'] = {'high': f.high, 'low': f.low};
      }
    }
    for (final f in pf.k1) {
      if (asOf < f.x1 || asOf > f.x2) continue;
      cow(asOf)['combine_box_1'] = {'high': f.high, 'low': f.low};
    }
    void paintZsAtAsOf(ZSFrame f, int kn) {
      if (asOf < f.x1 || asOf > f.x2) return;
      final sub = cow(asOf).putIfAbsent('sub', () => <String, dynamic>{})
          as Map<String, dynamic>;
      sub['zs_high_$kn'] = f.high;
      sub['zs_low_$kn'] = f.low;
      sub['zs_sure_$kn'] = f.isSure ? 1 : 0;
      sub['zs_seq_$kn'] = f.seq;
    }

    for (final f in asOfBundle.zsK0Frames) {
      paintZsAtAsOf(f, 0);
    }
    for (final lv in asOfBundle.levels) {
      for (final f in lv.zsFrames) {
        final kn = f.level >= 0 ? f.level : (lv.level + 1);
        paintZsAtAsOf(f, kn);
      }
    }
    _writeTripleQuadTrendInto(
      byIdx: view,
      bars: prefixBars,
      bundle: asOfBundle,
      x: asOf,
    );
    // asOf 当前柱 Math 按短前缀重算（对齐 Full asOf）；禁止全表三型，也禁止整表回写 Math。
    _writeMathAll(
      bars: prefixBars,
      bundle: asOfBundle,
      asOf: asOf,
      mathIndicatorConfig: _mathCfg,
      mathFreezeStore: _mathFreeze,
      diverFreezeStore: _diverFreeze,
      into: view,
      onlyX: asOf,
      truncationCheck: _truncationCheck,
    );
    _applyRegressAsOfInto(
      view: view,
      cow: cow,
      asOf: asOf,
      bars: prefixBars,
      bundle: asOfBundle,
    );
    return BarFeatureLookup.fromCached(
      byIdx: view,
      totalLevels: asOfBundle.levels.length,
      zsAfterK0: zsAfterK0,
      knZsAfterKn: knZsAfterKn,
      maxBsClass: maxBsClass,
    );
  }

  Map<String, dynamic> _sub(int x) {
    final row = byIdx.putIfAbsent(x, () => {'idx': x});
    return row.putIfAbsent('sub', () => <String, dynamic>{}) as Map<String, dynamic>;
  }

  void _patchLastCombine(
    List<KlineCombineFrame> frames,
    Map<int, KlineBar> barByIdx,
    int x,
  ) {
    if (frames.isEmpty) return;
    final f = frames.last;
    var rangeHigh = double.negativeInfinity;
    var rangeLow = double.infinity;
    for (var xi = f.x1; xi <= f.x2 && xi <= x; xi++) {
      final b = barByIdx[xi];
      if (b != null) {
        if (b.high > rangeHigh) rangeHigh = b.high;
        if (b.low < rangeLow) rangeLow = b.low;
      }
      final row = byIdx[xi];
      if (row == null) continue;
      row['combine'] = {
        'x1': f.x1,
        'x2': f.x2,
        'high': f.high,
        'low': f.low,
        'fx': f.fx,
        'count': f.count,
        'in_merge': f.count > 1,
      };
      if (xi == x && rangeHigh.isFinite && rangeLow.isFinite) {
        row['combine_range_high'] = rangeHigh;
        row['combine_range_low'] = rangeLow;
      }
    }
  }

  void _patchKnCombineBoxes(
    int x,
    List<LevelBundle> levels,
    List<KlineCombineFrame> k1,
  ) {
    for (final lv in levels) {
      if (lv.level < 1 || lv.combineFrames.isEmpty) continue;
      final f = lv.combineFrames.last;
      for (var xi = f.x1; xi <= f.x2 && xi <= x; xi++) {
        final row = byIdx[xi];
        if (row == null) continue;
        row['combine_box_${lv.level}'] = {'high': f.high, 'low': f.low};
      }
    }
    if (k1.isNotEmpty) {
      final f = k1.last;
      for (var xi = f.x1; xi <= f.x2 && xi <= x; xi++) {
        final row = byIdx[xi];
        if (row == null) continue;
        row['combine_box_1'] = {'high': f.high, 'low': f.low};
      }
    }
  }

  void _writeKnCombineRangeAtX(
    KlineCombineBundle bundle,
    List<KlineBar> bars,
    int x,
  ) {
    final row = byIdx[x];
    if (row == null) return;
    for (final lv in bundle.levels) {
      final displayKn = lv.level + 1;
      final snaps = row['levels'];
      LevelSnap? snap;
      if (snaps is List<LevelSnap>) {
        for (final s in snaps) {
          if (s.level == lv.level) {
            snap = s;
            break;
          }
        }
      }
      if (snap == null || snap.unitIdx == null || snap.combineX1 < 0) continue;
      var rangeHigh = snap.unitHigh;
      var rangeLow = snap.unitLow;
      final prev = x > 0 ? byIdx[x - 1] : null;
      if (prev != null) {
        final ps = prev['levels'];
        LevelSnap? pSnap;
        if (ps is List<LevelSnap>) {
          for (final s in ps) {
            if (s.level == lv.level) {
              pSnap = s;
              break;
            }
          }
        }
        if (pSnap != null && pSnap.combineX1 == snap.combineX1) {
          final ph = prev['combine_range_high_$displayKn'];
          final pl = prev['combine_range_low_$displayKn'];
          if (ph is num) rangeHigh = rangeHigh > ph.toDouble() ? rangeHigh : ph.toDouble();
          if (pl is num) rangeLow = rangeLow < pl.toDouble() ? rangeLow : pl.toDouble();
        }
      }
      row['combine_range_high_$displayKn'] = rangeHigh;
      row['combine_range_low_$displayKn'] = rangeLow;
    }
  }

  void _writeK0ConfirmAtX(
    List<K0ConfirmSignal> confirms,
    int x,
    Set<SubChartIndicator> subIndicators,
  ) {
    for (final sig in confirms) {
      if (sig.x != x) continue;
      final row = byIdx.putIfAbsent(x, () => {'idx': x, 'sub': <String, dynamic>{}});
      row['k0_confirm'] = {
        'x': sig.x,
        'fx': sig.fx,
        'value': sig.value,
        'fractal_x1': sig.fractalX1,
        'fractal_x2': sig.fractalX2,
        'truncated': sig.truncated,
      };
      if (subIndicators.any((e) =>
          e.kind == SubIndicatorKind.fractalConfirm && e.kn == 0)) {
        _sub(x)['k0_confirm_value'] = sig.value;
      }
    }
  }

  void _writeK1ConfirmAtX(KlineCombineBundle bundle, int x) {
    for (final sig in bundle.k1Analysis.k1Confirms) {
      if (sig.x != x) continue;
      if (sig.fx != 'TOP' && sig.fx != 'BOTTOM') continue;
      if (sig.value == 0) continue;
      byIdx.putIfAbsent(x, () => {'idx': x, 'sub': <String, dynamic>{}})['k1_confirm_signal'] = {
        'x': sig.x,
        'fx': sig.fx,
        'value': sig.value,
        'peak_k1_idx': sig.peakK1Idx,
        'fractal_x1': sig.fractalX1,
        'fractal_x2': sig.fractalX2,
      };
    }
  }

  void _writeK0LineAtX(List<K0Line> lines, int x) {
    for (var i = lines.length - 1; i >= 0; i--) {
      final seg = lines[i];
      if (x < seg.beginConfirmX || x > seg.endConfirmX) continue;
      byIdx.putIfAbsent(x, () => {'idx': x, 'sub': <String, dynamic>{}})['k0_line'] = {
        'idx': seg.idx,
        'dir': seg.dir,
        'begin_confirm_x': seg.beginConfirmX,
        'end_confirm_x': seg.endConfirmX,
        'prev_idx': seg.prevIdx,
        'next_idx': seg.nextIdx,
      };
      break;
    }
  }

  void _writeK1SnapshotAtX(KlineCombineBundle bundle, int x) {
    for (final snap in bundle.k1Analysis.barSubSnapshots) {
      if (snap.idx != x) continue;
      byIdx.putIfAbsent(x, () => {'idx': x, 'sub': <String, dynamic>{}})['k1_snapshot'] = {
        'building_seg_dir': snap.buildingSegDir,
        'first_seg_dir': snap.firstSegDir,
        'k1_confirm': snap.k1Confirm,
      };
    }
  }

  /// 量/笔：K0 缓存只追加当根；Kn 只回写末段脏窗（进行中单元），禁止每步重写全表。
  void _writeVolumeTickAtX(
    List<KlineBar> bars,
    KlineCombineBundle bundle,
    int x,
  ) {
    _ensureK0Caches(bars);
    if (bars.isEmpty) return;
    void paint(
      Map<int, List<double>> all, {
      required String prefix,
      required int from,
    }) {
      for (final e in all.entries) {
        final series = e.value;
        for (var i = from; i < bars.length; i++) {
          final xi = bars[i].idx;
          _sub(xi)['${prefix}_${e.key}'] =
              i < series.length ? series[i] : 0.0;
        }
      }
    }

    final n = bars.length;
    var tailFrom = n - 1;
    for (final lv in bundle.levels) {
      final u = lv.activeUnit;
      if (u != null && u.x1 >= 0 && u.x1 < tailFrom) {
        tailFrom = u.x1;
      }
    }
    if (tailFrom < 0) tailFrom = 0;
    if (x >= 0 && x < tailFrom) tailFrom = x;
    paint(
      _computeAllKnFromCached(k0: _k0Vol, levels: bundle.levels, bars: bars),
      prefix: 'volume',
      from: tailFrom,
    );
    paint(
      _computeAllKnFromCached(k0: _k0Buy, levels: bundle.levels, bars: bars),
      prefix: 'buy_volume',
      from: tailFrom,
    );
    paint(
      _computeAllKnFromCached(k0: _k0Sell, levels: bundle.levels, bars: bars),
      prefix: 'sell_volume',
      from: tailFrom,
    );
    paint(
      _computeAllKnFromCached(k0: _k0Gray, levels: bundle.levels, bars: bars),
      prefix: 'gray_volume',
      from: tailFrom,
    );
    paint(
      _computeAllKnFromCached(k0: _k0Tick, levels: bundle.levels, bars: bars),
      prefix: 'tick_count',
      from: tailFrom,
    );
    paint(
      _computeAllKnFromCached(k0: _k0BuyTick, levels: bundle.levels, bars: bars),
      prefix: 'buy_tick_count',
      from: tailFrom,
    );
    paint(
      _computeAllKnFromCached(k0: _k0SellTick, levels: bundle.levels, bars: bars),
      prefix: 'sell_tick_count',
      from: tailFrom,
    );
    paint(
      _computeAllKnFromCached(k0: _k0GrayTick, levels: bundle.levels, bars: bars),
      prefix: 'gray_tick_count',
      from: tailFrom,
    );
  }

  void _ensureK0Caches(List<KlineBar> bars) {
    if (bars.length < _k0Vol.length) {
      _k0Vol.clear();
      _k0Buy.clear();
      _k0Sell.clear();
      _k0Gray.clear();
      _k0Tick.clear();
      _k0BuyTick.clear();
      _k0SellTick.clear();
      _k0GrayTick.clear();
    }
    while (_k0Vol.length < bars.length) {
      final b = bars[_k0Vol.length];
      final bsg = computeK0VolumeBsgSeries([b]).first;
      _k0Vol.add(b.volume);
      _k0Buy.add(bsg.b);
      _k0Sell.add(bsg.s);
      _k0Gray.add(bsg.g);
      _k0Tick.add(computeK0TickCountSeries([b]).first);
      _k0BuyTick.add(computeK0BuyTickCountSeries([b]).first);
      _k0SellTick.add(computeK0SellTickCountSeries([b]).first);
      _k0GrayTick.add(computeK0GrayTickCountSeries([b]).first);
    }
  }

  Map<int, List<double>> _computeAllKnFromCached({
    required List<double> k0,
    required List<LevelBundle> levels,
    required List<KlineBar> bars,
  }) {
    return computeAllKnFromK0Series(
      k0Series: k0,
      levels: levels,
      bars: bars,
    );
  }

  void _writeBsAtX({
    required int x,
    required Map<int, List<Buy1Frame>> buy1HistoryByKn,
    required Map<int, List<Sell1Frame>> sell1HistoryByKn,
    required Map<int, List<Buy2Frame>> buy2HistoryByKn,
    required Map<int, List<Sell2Frame>> sell2HistoryByKn,
    required Map<int, List<BuyNFrame>> buyNHistoryByKn,
    required Map<int, List<SellNFrame>> sellNHistoryByKn,
    required List<Buy1Frame> buy1K0,
    required List<Sell1Frame> sell1K0,
    required List<Buy2Frame> buy2K0,
    required List<Sell2Frame> sell2K0,
    required List<BuyNFrame> buyNK0,
    required List<SellNFrame> sellNK0,
    required Set<SubChartIndicator> subIndicators,
  }) {
    final buy1 = Map<int, List<Buy1Frame>>.from(buy1HistoryByKn);
    final sell1 = Map<int, List<Sell1Frame>>.from(sell1HistoryByKn);
    if (buy1.isEmpty && buy1K0.isNotEmpty) buy1[0] = buy1K0;
    if (sell1.isEmpty && sell1K0.isNotEmpty) sell1[0] = sell1K0;
    final sub = _sub(x);
    for (final kn in {...buy1.keys, ...sell1.keys}) {
      for (final p in buy1[kn] ?? const <Buy1Frame>[]) {
        if (p.x != x) continue;
        final k = 'b1|$kn|${p.segIdx}|${p.label}|$x';
        if (_writtenHist.add(k)) {
          sub['buy1_$kn'] = p.label;
          sub['buy1_${kn}_code'] = MlBsCode.encode(p.label);
        }
      }
      for (final p in sell1[kn] ?? const <Sell1Frame>[]) {
        if (p.x != x) continue;
        final k = 's1|$kn|${p.segIdx}|${p.label}|$x';
        if (_writtenHist.add(k)) {
          sub['sell1_$kn'] = p.label;
          sub['sell1_${kn}_code'] = MlBsCode.encode(p.label);
        }
      }
    }
    final buy2 = Map<int, List<Buy2Frame>>.from(buy2HistoryByKn);
    final sell2 = Map<int, List<Sell2Frame>>.from(sell2HistoryByKn);
    if (buy2.isEmpty && buy2K0.isNotEmpty) buy2[0] = buy2K0;
    if (sell2.isEmpty && sell2K0.isNotEmpty) sell2[0] = sell2K0;
    for (final kn in {...buy2.keys, ...sell2.keys}) {
      for (final p in buy2[kn] ?? const <Buy2Frame>[]) {
        if (p.x != x) continue;
        final k = 'b2|$kn|${p.segIdx}|${p.label}|$x';
        if (_writtenHist.add(k)) {
          sub['buy2_$kn'] = p.label;
          sub['buy2_${kn}_code'] = MlBsCode.encode(p.label);
        }
      }
      for (final p in sell2[kn] ?? const <Sell2Frame>[]) {
        if (p.x != x) continue;
        final k = 's2|$kn|${p.segIdx}|${p.label}|$x';
        if (_writtenHist.add(k)) {
          sub['sell2_$kn'] = p.label;
          sub['sell2_${kn}_code'] = MlBsCode.encode(p.label);
        }
      }
    }
    final buyN = Map<int, List<BuyNFrame>>.from(buyNHistoryByKn);
    final sellN = Map<int, List<SellNFrame>>.from(sellNHistoryByKn);
    if (buyN.isEmpty && buyNK0.isNotEmpty) buyN[0] = buyNK0;
    if (sellN.isEmpty && sellNK0.isNotEmpty) sellN[0] = sellNK0;
    for (final kn in {...buyN.keys, ...sellN.keys}) {
      for (final p in buyN[kn] ?? const <BuyNFrame>[]) {
        if (p.x != x) continue;
        final k = 'bn|$kn|${p.cls}|${p.segIdx}|${p.label}|$x';
        if (_writtenHist.add(k)) {
          sub['buyN_${kn}_${p.cls}'] = p.label;
          sub['buyN_${kn}_${p.cls}_code'] = MlBsCode.encode(p.label);
        }
      }
      for (final p in sellN[kn] ?? const <SellNFrame>[]) {
        if (p.x != x) continue;
        final k = 'sn|$kn|${p.cls}|${p.segIdx}|${p.label}|$x';
        if (_writtenHist.add(k)) {
          sub['sellN_${kn}_${p.cls}'] = p.label;
          sub['sellN_${kn}_${p.cls}_code'] = MlBsCode.encode(p.label);
        }
      }
    }
  }

  /// 当步极点距：历史格冻结，只写 x。
  void _writePeakDistAtX(
    KlineCombineBundle bundle,
    List<KlineBar> bars,
    int x,
  ) {
    BarCrosshairFeature? feat;
    if (bundle.barFeatures.isNotEmpty && bundle.barFeatures.last.idx == x) {
      feat = bundle.barFeatures.last;
    }
    final sub = _sub(x);
    sub['fractal_peak_dist'] = feat?.fractalPeakDist ?? 0;
    sub['fractal_peak_dist_0'] = feat?.fractalPeakDist ?? 0;
    for (final lv in bundle.levels) {
      if (lv.level < 1) continue;
      var extreme = 0;
      var has = false;
      for (final c in lv.confirms) {
        if (c.x > x) break;
        if ((c.fx == 'TOP' || c.fx == 'BOTTOM') && c.poleX >= 0) {
          extreme = c.poleX;
          has = true;
        }
      }
      sub['fractal_peak_dist_${lv.level}'] = has ? x - extreme : 0;
    }
  }

  void _writeJudgmentLayerInitAtX(KlineCombineBundle bundle, int x) {
    final sub = _sub(x);
    for (var kn = 0; kn <= bundle.levels.length; kn++) {
      sub.putIfAbsent('fractal_judgment_$kn', () => 'UNKNOWN');
      sub.putIfAbsent('fractal_judgment_trunc_$kn', () => false);
    }
  }

  void _writeJudgmentAtX(
    KlineCombineBundle bundle,
    Map<int, List<FractalJudgmentEvent>> history,
    int x,
  ) {
    final sub = _sub(x);
    for (var kn = 0; kn <= bundle.levels.length; kn++) {
      sub['fractal_judgment_$kn'] = 'UNKNOWN';
      sub['fractal_judgment_trunc_$kn'] = false;
      final events = history[kn];
      if (events == null) continue;
      for (final e in events) {
        if (e.x != x) continue;
        if (e.fx != 'TOP' && e.fx != 'BOTTOM') continue;
        sub['fractal_judgment_$kn'] = e.fx;
        sub['fractal_judgment_trunc_$kn'] = e.truncated;
      }
    }
  }

  void _writeZsSignalsAtX(
    Map<int, List<ZsSignalEvent>> judgment,
    Map<int, List<ZsSignalEvent>> confirm,
    int x,
  ) {
    final sub = _sub(x);
    for (final e in judgment.entries) {
      var v = 0;
      for (final ev in e.value) {
        if (ev.x == x && ev.value != 0) v = ev.value;
      }
      sub['zs_judgment_${e.key}'] = v;
    }
    for (final e in confirm.entries) {
      var v = 0;
      for (final ev in e.value) {
        if (ev.x == x && ev.value != 0) v = ev.value;
      }
      sub['zs_confirm_${e.key}'] = v;
    }
  }

  void _writeRatioRhythmSlopeAtX({
    required Map<int, List<AdjacentRatioPoint>> adjacentRatioHistoryByKn,
    required Map<int, List<StepRhythmLinePoint>> stepRhythmHistoryByKn,
    required Map<int, List<LineSlopePoint>> lineSlopeHistoryByKn,
    required int x,
  }) {
    final sub = _sub(x);
    for (final e in adjacentRatioHistoryByKn.entries) {
      for (final p in e.value) {
        if (p.x != x) continue;
        sub['adjacent_ratio_${e.key}'] = p.ratio;
      }
    }
    for (final e in stepRhythmHistoryByKn.entries) {
      final at = e.value.where((p) => p.x == x).toList();
      sub['step_rhythm_lines_${e.key}'] = [
        for (final p in at)
          {
            'label': p.label,
            'labelInt': _rhythmLabelToInt(p.label),
            'value': p.value,
            'ratio': p.ratio,
            'dir': p.dir,
            'dirInt': p.dir == 'up' ? 1 : (p.dir == 'down' ? -1 : 0),
          },
      ];
      sub['step_rhythm_${e.key}'] = formatStepRhythmReadout(e.value, x);
    }
    for (final e in lineSlopeHistoryByKn.entries) {
      for (final p in e.value) {
        if (p.x != x) continue;
        sub['line_slope_${e.key}'] = p.slope;
      }
    }
  }

  int _rhythmLabelToInt(String? label) {
    if (label == null || label.isEmpty) return 0;
    final m = RegExp(r'^(\d+)-(\d+)$').firstMatch(label);
    if (m == null) return 0;
    return int.parse(m.group(1)!) * 10 + int.parse(m.group(2)!);
  }

  void _writeTripleQuadTrendAtX({
    required List<KlineBar> bars,
    required KlineCombineBundle bundle,
    required int x,
  }) {
    _writeTripleQuadTrendInto(byIdx: byIdx, bars: bars, bundle: bundle, x: x);
  }

  static void _writeTripleQuadTrendInto({
    required Map<int, Map<String, dynamic>> byIdx,
    required List<KlineBar> bars,
    required KlineCombineBundle bundle,
    required int x,
  }) {
    if (bars.isEmpty) return;
    if (bundle.k0Confirms.isEmpty &&
        bundle.levels.isEmpty &&
        bundle.zsK0Frames.isEmpty) {
      return;
    }
    var maxLevel = 0;
    for (final lv in bundle.levels) {
      if (lv.level > maxLevel) maxLevel = lv.level;
    }
    final row = byIdx.putIfAbsent(x, () => {'idx': x});
    final sub = row.putIfAbsent('sub', () => <String, dynamic>{})
        as Map<String, dynamic>;
    for (var dkn = 0; dkn <= maxLevel; dkn++) {
      final poles = collectLevelFxPoles(
        displayKn: dkn,
        bars: bars,
        k0Confirms: bundle.k0Confirms,
        levels: bundle.levels,
        asOf: x,
      );
      final tPx = triplePriceReadout(
        calcAllTripleGroups(poles),
        atX: x,
        focusX: x,
      );
      // 顶底对弦：与十字信息、主图轨迹同一入口（价 + 窗组标记）
      final quadGroups = calcAllQuadGroups(poles);
      final qTop = quadTopSlot(quadGroups, atX: x, focusX: x);
      final qBot = quadBottomSlot(quadGroups, atX: x, focusX: x);
      if (tPx != null) sub['fx_triple_price_$dkn'] = tPx;
      if (qTop.price != null) {
        sub['fx_quad_top_price_$dkn'] = qTop.price;
        sub['fx_quad_top_span_$dkn'] = qTop.span;
      }
      if (qBot.price != null) {
        sub['fx_quad_bottom_price_$dkn'] = qBot.price;
        sub['fx_quad_bottom_span_$dkn'] = qBot.span;
      }
      // 对弦平移线：与十字信息、主图轨迹同一入口（价 + 窗组标记）
      final chord = chordTranslatedSlot(
        calcAllChordTranslatedGroups(poles),
        atX: x,
        focusX: x,
      );
      if (chord.price != null) {
        sub['fx_chord_translated_price_$dkn'] = chord.price;
        sub['fx_chord_translated_span_$dkn'] = chord.span;
      }
    }
    for (var dkn = 0; dkn <= maxLevel; dkn++) {
      LevelBundle? level;
      for (final lv in bundle.levels) {
        if (lv.level == dkn) {
          level = lv;
          break;
        }
      }
      final segments = level?.segments ?? const <LevelSegmentN>[];
      if (segments.length < 2) continue;
      final visible = [
        for (final s in segments)
          if (s.endConfirmX <= x) s,
      ];
      for (final mark in wnmrSegmentMarks(visible)) {
        if (mark.barIndex != x) continue;
        final key = mark.side == 'buy'
            ? 'wnmr_segment_buy_$dkn'
            : 'wnmr_segment_sell_$dkn';
        sub[key] = mark.price;
      }
    }
    final trendMaxD = maxLevel >= 1 ? maxLevel - 1 : -1;
    for (var dkn = 0; dkn <= trendMaxD; dkn++) {
      final tl = trendLinePriceReadout(
        calcTrendLineGroupsForLevel(
          displayKn: dkn,
          levels: bundle.levels,
          asOf: x,
        ),
        atX: x,
        focusX: x,
      );
      if (tl.support != null) sub['trend_support_price_$dkn'] = tl.support;
      if (tl.resistance != null) sub['trend_resist_price_$dkn'] = tl.resistance;
    }
    // 底/顶极贴合线：与 Full build、十字信息、主图绘制同一入口（价格 + 父段标记）。
    for (var dkn = 0; dkn <= trendMaxD; dkn++) {
      final bottom = bottomSnugSlot(
        calcBottomSnugGroupsForLevel(
          displayKn: dkn,
          bars: bars,
          k0Confirms: bundle.k0Confirms,
          levels: bundle.levels,
          asOf: x,
        ),
        atX: x,
        focusX: x,
      );
      final top = topSnugSlot(
        calcTopSnugGroupsForLevel(
          displayKn: dkn,
          bars: bars,
          k0Confirms: bundle.k0Confirms,
          levels: bundle.levels,
          asOf: x,
        ),
        atX: x,
        focusX: x,
      );
      if (bottom.price != null) {
        sub['fx_bottom_snug_price_$dkn'] = bottom.price;
        sub['fx_bottom_snug_span_$dkn'] = bottom.span;
      }
      if (top.price != null) {
        sub['fx_top_snug_price_$dkn'] = top.price;
        sub['fx_top_snug_span_$dkn'] = top.span;
      }
    }
  }

  void _bindMath({
    required MathIndicatorConfig mathIndicatorConfig,
    MathSeriesFreezeStore? mathFreezeStore,
    DivergenceFreezeStore? diverFreezeStore,
  }) {
    _mathCfg = mathIndicatorConfig;
    _mathFreeze = mathFreezeStore;
    _diverFreeze = diverFreezeStore;
  }

  /// 全量种仓后反推各层回归通道已回写区间，供后续增量「先清旧段」用。
  void _rebuildRegressSpans() {
    _regressSpan.clear();
    for (final e in byIdx.entries) {
      final sub = e.value['sub'];
      if (sub is! Map) continue;
      for (final k in sub.keys) {
        if (k is! String || !k.startsWith('regress_mid_')) continue;
        final dkn = int.tryParse(k.substring('regress_mid_'.length));
        if (dkn == null) continue;
        final old = _regressSpan[dkn];
        _regressSpan[dkn] = old == null
            ? (x1: e.key, x2: e.key)
            : (
                x1: e.key < old.x1 ? e.key : old.x1,
                x2: e.key > old.x2 ? e.key : old.x2,
              );
      }
    }
  }

  /// 回归通道整段回写：与绘制同源（父层 K{n+1}连线最后一段 + 外推到 asOf）。
  ///
  /// 通道是「一段一换」，所以增量不能只写当根：先把上一次写过的整段清掉，
  /// 再把新段 + 外推段写进去；[trackSpan] 为 false（asOf 视图）时只修当前柱，
  /// 历史格始终共享引擎仓引用，禁止整段回写。
  void _applyRegressInto({
    required Map<int, Map<String, dynamic>> dest,
    required int dkn,
    required RegressionChannelK0Series series,
    required int asOf,
    int? onlyX,
    required bool trackSpan,
  }) {
    void clearAt(int x) {
      final row = dest[x];
      if (row == null) return;
      final sub = row['sub'];
      if (sub is! Map<String, dynamic>) return;
      sub
        ..remove('regress_mid_$dkn')
        ..remove('regress_up_$dkn')
        ..remove('regress_down_$dkn')
        ..remove('regress_span_$dkn');
    }

    int? lo;
    int? hi;
    void writeAt(int x) {
      if (x < 0 || x >= series.mid.length) return;
      final mid = series.mid[x];
      final up = series.up[x];
      final down = series.down[x];
      var row = dest[x];
      if (row == null && mid == null && up == null && down == null) return;
      row = dest.putIfAbsent(x, () => {'idx': x});
      final sub = row.putIfAbsent('sub', () => <String, dynamic>{})
          as Map<String, dynamic>;
      if (mid != null) {
        sub['regress_mid_$dkn'] = mid;
        if (series.basisX1 != null) {
          sub['regress_span_$dkn'] = series.basisX1!;
        }
        // 历史轨迹：当根写「该柱当时」的通道价；其余柱沿用 seed(FULL) 的结果，
        // 增量不整条重算（O(n²)），与 Full build 的末态历史轨迹同源。
        if (x == asOf) {
          sub['regress_hist_mid_$dkn'] = mid;
          if (up != null) sub['regress_hist_up_$dkn'] = up;
          if (down != null) sub['regress_hist_down_$dkn'] = down;
          sub['regress_hist_span_$dkn'] = series.basisX1 ?? -1;
        }
      } else {
        sub.remove('regress_mid_$dkn');
        sub.remove('regress_span_$dkn');
      }
      if (up != null) {
        sub['regress_up_$dkn'] = up;
      } else {
        sub.remove('regress_up_$dkn');
      }
      if (down != null) {
        sub['regress_down_$dkn'] = down;
      } else {
        sub.remove('regress_down_$dkn');
      }
      if (mid != null) {
        lo = lo == null ? x : (x < lo! ? x : lo!);
        hi = hi == null ? x : (x > hi! ? x : hi!);
      }
    }

    if (!trackSpan) {
      if (onlyX == null) return;
      clearAt(onlyX);
      writeAt(onlyX);
      return;
    }
    final prev = _regressSpan[dkn];
    if (prev != null) {
      for (var x = prev.x1; x <= prev.x2; x++) {
        clearAt(x);
      }
    }
    var end = asOf < series.mid.length ? asOf : series.mid.length - 1;
    if (end >= series.mid.length) end = series.mid.length - 1;
    if (end < 0 || series.mid.length <= end || series.mid[end] == null) {
      // 该层此刻没通道（父层还没连线 / 样本不足）：旧段已清空，不再回写。
      _regressSpan.remove(dkn);
      return;
    }
    // 非 null 区间连续：从右端往回扫出起点，避免每步全表扫描。
    var start = end;
    for (var x = end - 1; x >= 0; x--) {
      if (series.mid[x] != null) {
        start = x;
      } else {
        break;
      }
    }
    for (var x = start; x <= end; x++) {
      writeAt(x);
    }
    if (lo != null && hi != null) {
      _regressSpan[dkn] = (x1: lo!, x2: hi!);
    } else {
      _regressSpan.remove(dkn);
    }
  }

  /// asOf 视图·回归通道整段重算（当下性）。
  ///
  /// 通道是「一段一换」的线，seed 里的 `regress_mid/up/down` 是末态最后一段的拟合，
  /// 样本含 asOf 之后的数据；若只截取 ≤asOf 行，十字回看/步退会画出步进时不存在的
  /// 通道（未来数据）。这里按 asOf 当时重算整段并覆盖视图格（copy-on-write，不污染引擎仓）。
  void _applyRegressAsOfInto({
    required Map<int, Map<String, dynamic>> view,
    required Map<String, dynamic> Function(int) cow,
    required int asOf,
    required List<KlineBar> bars,
    required KlineCombineBundle bundle,
  }) {
    final kns = <int>{};
    for (final e in byIdx.entries) {
      final sub = e.value['sub'];
      if (sub is! Map) continue;
      for (final k in sub.keys) {
        if (k is! String || !k.startsWith('regress_mid_')) continue;
        final d = int.tryParse(k.substring('regress_mid_'.length));
        if (d != null) kns.add(d);
      }
    }
    final regressTrack = DisplayTrackComputer(
      bars: bars,
      levels: bundle.levels,
      barFeatures: bundle.barFeatures,
      combineFrames: bundle.frames,
      k1CombineFrames: bundle.k1CombineFrames,
      segAsOf: asOf,
      subWindow: _preFirstFractalSubWindow,
      earlyDynamicUnit: _preFirstFractalEarly,
      preFirstFractalMode: _preFirstFractalMode,
      truncationCheck: _truncationCheck,
    );
    for (final dkn in kns) {
      final series = computeRegressionChannelForLevel(
        displayKn: dkn,
        bars: bars,
        levels: bundle.levels,
        barFeatures: bundle.barFeatures,
        liveJudgments: collectFractalJudgmentEvents(
          kn: dkn + 1,
          bars: bars,
          levels: bundle.levels,
          barFeatures: bundle.barFeatures,
          asOf: asOf,
          truncationCheck: _truncationCheck,
        ),
        k: _mathCfg.regressK,
        asOf: asOf,
        displayFrames: regressTrack.displayFrames(dkn + 1),
        poleUnits: regressTrack.poleUnitsOfLevel(dkn + 1),
      );
      for (var xi = 0; xi <= asOf && xi < bars.length; xi++) {
        final m = xi < series.mid.length ? series.mid[xi] : null;
        final u = xi < series.up.length ? series.up[xi] : null;
        final d = xi < series.down.length ? series.down[xi] : null;
        final sub = view[xi]?['sub'];
        final has = sub is Map &&
            (sub.containsKey('regress_mid_$dkn') ||
                sub.containsKey('regress_up_$dkn') ||
                sub.containsKey('regress_down_$dkn') ||
                sub.containsKey('regress_span_$dkn'));
        if (!has && m == null && u == null && d == null) continue;
        final cs = cow(xi).putIfAbsent('sub', () => <String, dynamic>{})
            as Map<String, dynamic>;
        cs
          ..remove('regress_mid_$dkn')
          ..remove('regress_up_$dkn')
          ..remove('regress_down_$dkn')
          ..remove('regress_span_$dkn');
        if (m != null) {
          cs['regress_mid_$dkn'] = m;
          if (series.basisX1 != null) cs['regress_span_$dkn'] = series.basisX1!;
        }
        if (u != null) cs['regress_up_$dkn'] = u;
        if (d != null) cs['regress_down_$dkn'] = d;
      }
    }
  }

  void _writeMathAll({
    required List<KlineBar> bars,
    required KlineCombineBundle bundle,
    required int asOf,
    required MathIndicatorConfig mathIndicatorConfig,
    MathSeriesFreezeStore? mathFreezeStore,
    DivergenceFreezeStore? diverFreezeStore,
    Map<int, Map<String, dynamic>>? into,
    int? onlyX,
    bool truncationCheck = true,
  }) {
    if (bars.isEmpty) return;
    final dest = into ?? byIdx;
    // 陈浩筹码序列：只写当步 x（序列缓存按前缀增量推进，不重算全历史）。
    writeChenhaoFeatures(
      bars: bars,
      byIdx: dest,
      asOf: asOf,
      windowStart: onlyX ?? asOf,
      windowEnd: onlyX ?? asOf,
    );
    if (bundle.k0Confirms.isEmpty &&
        bundle.levels.isEmpty &&
        bundle.zsK0Frames.isEmpty) {
      return;
    }
    var maxLevel = 0;
    for (final lv in bundle.levels) {
      if (lv.level > maxLevel) maxLevel = lv.level;
    }
    final trendModelConfig = mathIndicatorConfig.asTrendModel;
    final displayTrack = DisplayTrackComputer(
      bars: bars,
      levels: bundle.levels,
      barFeatures: bundle.barFeatures,
      combineFrames: bundle.frames,
      k1CombineFrames: bundle.k1CombineFrames,
      segAsOf: asOf,
      subWindow: _preFirstFractalSubWindow,
      earlyDynamicUnit: _preFirstFractalEarly,
      preFirstFractalMode: _preFirstFractalMode,
      truncationCheck: truncationCheck,
    );
    void atBar(int x, void Function(Map<String, dynamic> sub) fn) {
      final row = dest.putIfAbsent(x, () => {'idx': x});
      fn(row.putIfAbsent('sub', () => <String, dynamic>{})
          as Map<String, dynamic>);
    }

    bool skipBar(int idx) =>
        idx > asOf || (onlyX != null && idx != onlyX);

    Iterable<KlineBar> barsToWrite() {
      if (onlyX == null) return bars;
      if (onlyX >= 0 &&
          onlyX < bars.length &&
          bars[onlyX].idx == onlyX) {
        return [bars[onlyX]];
      }
      if (bars.isNotEmpty && bars.last.idx == onlyX) {
        return [bars.last];
      }
      return bars.where((b) => b.idx == onlyX);
    }

    final meanMaxD = maxLevel + 1;
    for (var dkn = 0; dkn <= meanMaxD; dkn++) {
      final means = mathFreezeStore?.mean(dkn) ??
          computeMeanSeriesForLevel(
            displayKn: dkn,
            bars: bars,
            levels: bundle.levels,
            periods: trendModelConfig.meanPeriods,
            asOf: asOf,
          );
      final chans = mathFreezeStore?.channel(dkn) ??
          computeChannelSeriesForLevel(
            displayKn: dkn,
            bars: bars,
            levels: bundle.levels,
            periods: trendModelConfig.channelPeriods,
            asOf: asOf,
          );
      for (final b in barsToWrite()) {
        if (skipBar(b.idx)) continue;
        atBar(b.idx, (sub) {
          final meanParts = <String>[];
          for (final t in (means.keys.toList()..sort())) {
            final series = means[t]!;
            if (b.idx >= 0 && b.idx < series.length && series[b.idx] != null) {
              final v = series[b.idx]!;
              sub['mean_${dkn}_$t'] = v;
              meanParts.add('$t:${v.toStringAsFixed(2)}');
            }
          }
          if (meanParts.isNotEmpty) sub['mean_text_$dkn'] = meanParts.join(' ');
          final chanParts = <String>[];
          for (final t in (chans.keys.toList()..sort())) {
            final pair = chans[t]!;
            final hi = b.idx < pair.max.length ? pair.max[b.idx] : null;
            final lo = b.idx < pair.min.length ? pair.min[b.idx] : null;
            if (hi != null) sub['channel_max_${dkn}_$t'] = hi;
            if (lo != null) sub['channel_min_${dkn}_$t'] = lo;
            if (hi != null || lo != null) {
              chanParts.add(
                '$t:${hi != null ? hi.toStringAsFixed(2) : "-"}/'
                '${lo != null ? lo.toStringAsFixed(2) : "-"}',
              );
            }
          }
          if (chanParts.isNotEmpty) {
            sub['channel_text_$dkn'] = chanParts.join(' ');
          }
        });
      }
    }
    for (var dkn = 0; dkn <= maxLevel; dkn++) {
      final classicFrozenMacd = mathFreezeStore?.macd(dkn);
      final classicFrozenBoll = mathFreezeStore?.boll(dkn);
      final classicFrozenDon = mathFreezeStore?.donchian(dkn);
      final classicFrozenRsi = mathFreezeStore?.rsi(dkn);
      final classicFrozenKdj = mathFreezeStore?.kdj(dkn);
      final classic = (classicFrozenMacd != null &&
              classicFrozenBoll != null &&
              classicFrozenDon != null &&
              classicFrozenRsi != null &&
              classicFrozenKdj != null)
          ? (
              macd: classicFrozenMacd,
              boll: classicFrozenBoll,
              donchian: classicFrozenDon,
              rsi: classicFrozenRsi,
              kdj: classicFrozenKdj,
            )
          : computeClassicMathForLevel(
              displayKn: dkn,
              bars: bars,
              levels: bundle.levels,
              config: mathIndicatorConfig,
              asOf: asOf,
            );
      final demark = computeDemarkForLevel(
        displayKn: dkn,
        bars: bars,
        levels: bundle.levels,
        config: mathIndicatorConfig,
        asOf: asOf,
      );
      // 回归通道不进冻结仓：与绘制同源现算（父层 K{n+1}连线最后一段 + 外推到 asOf）。
      final regress = computeRegressionChannelForLevel(
        displayKn: dkn,
        bars: bars,
        levels: bundle.levels,
        barFeatures: bundle.barFeatures,
        liveJudgments: asOf < 0
            ? const <FractalJudgmentEvent>[]
            : collectFractalJudgmentEvents(
                kn: dkn + 1,
                bars: bars,
                levels: bundle.levels,
                barFeatures: bundle.barFeatures,
                asOf: asOf,
                truncationCheck: truncationCheck,
              ),
        k: mathIndicatorConfig.regressK,
        asOf: asOf,
        displayFrames: displayTrack.displayFrames(dkn + 1),
        poleUnits: displayTrack.poleUnitsOfLevel(dkn + 1),
      );
      _applyRegressInto(
        dest: dest,
        dkn: dkn,
        series: regress,
        asOf: asOf,
        onlyX: onlyX,
        trackSpan: into == null,
      );
      final frozenDiver = diverFreezeStore?.level(dkn);
      final diverMap = frozenDiver != null
          ? (onlyX != null
              ? frozenDiver
              : truncateDivergenceMap(frozenDiver, bars.length, asOf: asOf))
          : computeDivergenceForLevel(
              displayKn: dkn,
              bars: bars,
              levels: bundle.levels,
              zsK0Frames: bundle.zsK0Frames,
              config: mathIndicatorConfig,
              asOf: asOf,
              mathFreezeStore: mathFreezeStore,
            );
      for (final b in barsToWrite()) {
        if (skipBar(b.idx)) continue;
        final x = b.idx;
        atBar(x, (sub) {
          if (x >= 0 && x < classic.macd.dif.length) {
            final dif = classic.macd.dif[x];
            final dea = classic.macd.dea[x];
            final hist = classic.macd.macd[x];
            if (dif != null) sub['macd_dif_$dkn'] = dif;
            if (dea != null) sub['macd_dea_$dkn'] = dea;
            if (hist != null) sub['macd_hist_$dkn'] = hist;
          }
          if (x >= 0 && x < classic.boll.mid.length) {
            final mid = classic.boll.mid[x];
            final up = classic.boll.up[x];
            final down = classic.boll.down[x];
            if (mid != null) sub['boll_mid_$dkn'] = mid;
            if (up != null) sub['boll_up_$dkn'] = up;
            if (down != null) sub['boll_down_$dkn'] = down;
          }
          if (x >= 0 && x < classic.donchian.mid.length) {
            final mid = classic.donchian.mid[x];
            final up = classic.donchian.up[x];
            final down = classic.donchian.down[x];
            if (mid != null) sub['donchian_mid_$dkn'] = mid;
            if (up != null) sub['donchian_up_$dkn'] = up;
            if (down != null) sub['donchian_down_$dkn'] = down;
          }
          if (x >= 0 && x < classic.rsi.length) {
            final rsi = classic.rsi[x];
            if (rsi != null) sub['rsi_$dkn'] = rsi;
          }
          if (x >= 0 && x < classic.kdj.k.length) {
            final k = classic.kdj.k[x];
            final d = classic.kdj.d[x];
            final j = classic.kdj.j[x];
            if (k != null) sub['kdj_k_$dkn'] = k;
            if (d != null) sub['kdj_d_$dkn'] = d;
            if (j != null) sub['kdj_j_$dkn'] = j;
          }
          if (x >= 0 && x < demark.marksAt.length) {
            final marks = demark.marksAt[x];
            if (marks != null && marks.isNotEmpty) {
              sub['demark_text_$dkn'] =
                  BarFeatureLookup.formatDemarkMarks(marks);
              sub['demark_marks_$dkn'] = [
                for (final m in marks)
                  {
                    'type': m.type == 'setup'
                        ? 0
                        : (m.type == 'countdown' ? 1 : 2),
                    'dir': m.dir,
                    'idx': m.idx,
                  },
              ];
            }
          }
          for (final algo in DivergenceAlgoMeta.all) {
            final series = diverMap[algo];
            if (series == null) continue;
            if (x >= 0 && x < series.inAt.length) {
              final vin = series.inAt[x];
              final vout = series.outAt[x];
              final vr = series.ratioAt[x];
              final vf = series.diverAt[x];
              if (vin != null) sub[diverFeatureKey(algo, 'in', dkn)] = vin;
              if (vout != null) {
                sub[diverFeatureKey(algo, 'out', dkn)] = vout;
              }
              if (vr != null) sub[diverFeatureKey(algo, 'ratio', dkn)] = vr;
              sub[diverFeatureKey(algo, 'flag', dkn)] = vf;
            }
          }
        });
      }
    }
  }

  void _writeZsDirty(KlineCombineBundle bundle, int x) {
    void paint(ZSFrame f, int kn) {
      for (var xi = f.x1; xi <= f.x2 && xi <= x; xi++) {
        final row = byIdx[xi];
        if (row == null) continue;
        final sub = row.putIfAbsent('sub', () => <String, dynamic>{})
            as Map<String, dynamic>;
        sub['zs_high_$kn'] = f.high;
        sub['zs_low_$kn'] = f.low;
        sub['zs_sure_$kn'] = f.isSure ? 1 : 0;
        sub['zs_seq_$kn'] = f.seq;
      }
    }

    void clear(int x1, int x2, int kn, Set<int> seqs) {
      final lo = x1 <= x2 ? x1 : x2;
      final hi = x1 <= x2 ? x2 : x1;
      for (var xi = lo; xi <= hi; xi++) {
        final row = byIdx[xi];
        if (row == null) continue;
        final sub = row['sub'];
        if (sub is! Map<String, dynamic>) continue;
        // 只清**本框自己盖住**的格（seq 对得上）；若已被别的框接手，就不动它
        // （那个框在自己的 handle 里会写回）。
        final s = sub['zs_seq_$kn'];
        if (s is! int || !seqs.contains(s)) continue;
        sub['zs_high_$kn'] = null;
        sub['zs_low_$kn'] = null;
        sub['zs_sure_$kn'] = null;
        sub['zs_seq_$kn'] = null;
      }
    }

    void handle(ZSFrame f, int kn) {
      final key = '$kn|${f.seq}';
      if (f.isSure) {
        if (!_sureZs.contains(key)) {
          paint(f, kn);
          _sureZs.add(key);
        }
        _unsureZs.remove(key);
        _lastUnsureSeqByKey.remove(key);
        return;
      }
      // 未确认框会随段延伸被收窄/加长，同一根 K 上「当时那版」的中枢高低必须换掉，
      // 否则历史格留着上一版的中轴 —— 违反「冻结不回写」，
      // 并且会污染 ML 特征与计优统计（这两个都读这份 lookup）。
      // [2026-10-09 修 · V6] 此前 clear() 只有注释没有实现，等于不清。
      final prev = _unsureZs[key];
      final oldSeq = _lastUnsureSeqByKey[key];
      if (prev != null) clear(prev.x1, prev.x2, kn, {f.seq});
      // 合并后 seq 可能变：把旧 seq 盖住、新框又要接手的那一段也清掉。
      if (prev != null && oldSeq != null && oldSeq != f.seq) {
        clear(
          prev.x1 < f.x1 ? f.x1 : prev.x1,
          prev.x2 > f.x2 ? prev.x2 : f.x2,
          kn,
          {oldSeq},
        );
      }
      paint(f, kn);
      _unsureZs[key] = (x1: f.x1, x2: f.x2, kn: kn);
      _lastUnsureSeqByKey[key] = f.seq;
    }

    for (final f in bundle.zsK0Frames) {
      handle(f, 0);
    }
    for (final lv in bundle.levels) {
      for (final f in lv.zsFrames) {
        final kn = f.level >= 0 ? f.level : (lv.level + 1);
        handle(f, kn);
      }
    }
  }

  void _captureZsState(KlineCombineBundle bundle) {
    void add(ZSFrame f, int kn) {
      final key = '$kn|${f.seq}';
      if (f.isSure) {
        _sureZs.add(key);
      } else {
        _unsureZs[key] = (x1: f.x1, x2: f.x2, kn: kn);
      }
    }

    for (final f in bundle.zsK0Frames) {
      add(f, 0);
    }
    for (final lv in bundle.levels) {
      for (final f in lv.zsFrames) {
        final kn = f.level >= 0 ? f.level : (lv.level + 1);
        add(f, kn);
      }
    }
  }

  void _markWrittenHistory({
    required Map<int, List<Buy1Frame>> buy1HistoryByKn,
    required Map<int, List<Sell1Frame>> sell1HistoryByKn,
    required Map<int, List<Buy2Frame>> buy2HistoryByKn,
    required Map<int, List<Sell2Frame>> sell2HistoryByKn,
    required Map<int, List<BuyNFrame>> buyNHistoryByKn,
    required Map<int, List<SellNFrame>> sellNHistoryByKn,
    required Map<int, List<AdjacentRatioPoint>> adjacentRatioHistoryByKn,
    required Map<int, List<StepRhythmLinePoint>> stepRhythmHistoryByKn,
    required Map<int, List<LineSlopePoint>> lineSlopeHistoryByKn,
    required Map<int, List<FractalJudgmentEvent>> judgmentHistoryByKn,
    required Map<int, List<ZsSignalEvent>> zsJudgmentHistoryByKn,
    required Map<int, List<ZsSignalEvent>> zsConfirmHistoryByKn,
  }) {
    for (final e in buy1HistoryByKn.entries) {
      for (final p in e.value) {
        _writtenHist.add('b1|${e.key}|${p.segIdx}|${p.label}|${p.x}');
      }
    }
    for (final e in sell1HistoryByKn.entries) {
      for (final p in e.value) {
        _writtenHist.add('s1|${e.key}|${p.segIdx}|${p.label}|${p.x}');
      }
    }
    for (final e in buy2HistoryByKn.entries) {
      for (final p in e.value) {
        _writtenHist.add('b2|${e.key}|${p.segIdx}|${p.label}|${p.x}');
      }
    }
    for (final e in sell2HistoryByKn.entries) {
      for (final p in e.value) {
        _writtenHist.add('s2|${e.key}|${p.segIdx}|${p.label}|${p.x}');
      }
    }
    for (final e in buyNHistoryByKn.entries) {
      for (final p in e.value) {
        _writtenHist.add('bn|${e.key}|${p.cls}|${p.segIdx}|${p.label}|${p.x}');
      }
    }
    for (final e in sellNHistoryByKn.entries) {
      for (final p in e.value) {
        _writtenHist.add('sn|${e.key}|${p.cls}|${p.segIdx}|${p.label}|${p.x}');
      }
    }
  }
}

/// 窗口化种子构建器：持有种子所需全部输入，按任意 [windowStart, windowEnd]
/// 调 [BarFeatureLookup.build] 产出该范围的行，供启动窗口与后续按块补建共用。
class _LookupSeed {
  final List<KlineBar> bars;
  final KlineCombineBundle bundle;
  final List<KlineCombineFrame> k0;
  final List<LevelBundle> levels;
  final List<KlineCombineFrame> k1;
  final Map<int, List<Buy1Frame>> buy1HistoryByKn;
  final Map<int, List<Sell1Frame>> sell1HistoryByKn;
  final Map<int, List<Buy2Frame>> buy2HistoryByKn;
  final Map<int, List<Sell2Frame>> sell2HistoryByKn;
  final Map<int, List<BuyNFrame>> buyNHistoryByKn;
  final Map<int, List<SellNFrame>> sellNHistoryByKn;
  final Map<int, List<AdjacentRatioPoint>> adjacentRatioHistoryByKn;
  final Map<int, List<StepRhythmLinePoint>> stepRhythmHistoryByKn;
  final Map<int, List<LineSlopePoint>> lineSlopeHistoryByKn;
  final Map<int, List<FractalJudgmentEvent>> judgmentHistoryByKn;
  final Map<int, List<ZsSignalEvent>> zsJudgmentHistoryByKn;
  final Map<int, List<ZsSignalEvent>> zsConfirmHistoryByKn;
  final Set<SubChartIndicator> subIndicators;
  final bool truncationCheck;
  final MathIndicatorConfig mathIndicatorConfig;
  final MathSeriesFreezeStore? mathFreezeStore;
  final DivergenceFreezeStore? diverFreezeStore;
  final int maxBsClass;
  final DisplayTrackComputer? displayTrack;

  _LookupSeed({
    required this.bars,
    required this.bundle,
    required this.k0,
    required this.levels,
    required this.k1,
    required this.buy1HistoryByKn,
    required this.sell1HistoryByKn,
    required this.buy2HistoryByKn,
    required this.sell2HistoryByKn,
    required this.buyNHistoryByKn,
    required this.sellNHistoryByKn,
    required this.adjacentRatioHistoryByKn,
    required this.stepRhythmHistoryByKn,
    required this.lineSlopeHistoryByKn,
    required this.judgmentHistoryByKn,
    required this.zsJudgmentHistoryByKn,
    required this.zsConfirmHistoryByKn,
    required this.subIndicators,
    required this.truncationCheck,
    required this.mathIndicatorConfig,
    required this.mathFreezeStore,
    required this.diverFreezeStore,
    required this.maxBsClass,
    required this.displayTrack,
  });

  BarFeatureLookup build(int? windowStart, int? windowEnd) {
    return BarFeatureLookup.build(
      bars: bars,
      combineFrames: k0,
      k0Confirms: bundle.k0Confirms,
      barFeatures: bundle.barFeatures,
      k0Lines: bundle.k0Lines,
      k1Analysis: bundle.k1Analysis,
      levels: levels,
      k1CombineFrames: k1,
      buy1HistoryByKn: buy1HistoryByKn,
      sell1HistoryByKn: sell1HistoryByKn,
      buy2HistoryByKn: buy2HistoryByKn,
      sell2HistoryByKn: sell2HistoryByKn,
      buyNHistoryByKn: buyNHistoryByKn,
      sellNHistoryByKn: sellNHistoryByKn,
      adjacentRatioHistoryByKn: adjacentRatioHistoryByKn,
      stepRhythmHistoryByKn: stepRhythmHistoryByKn,
      lineSlopeHistoryByKn: lineSlopeHistoryByKn,
      buy1K0Frames: bundle.buy1K0Frames,
      sell1K0Frames: bundle.sell1K0Frames,
      buy2K0Frames: bundle.buy2K0Frames,
      sell2K0Frames: bundle.sell2K0Frames,
      buyNK0Frames: bundle.buyNK0Frames,
      sellNK0Frames: bundle.sellNK0Frames,
      subIndicators: subIndicators,
      truncationCheck: truncationCheck,
      judgmentHistoryByKn: judgmentHistoryByKn,
      zsJudgmentHistoryByKn: zsJudgmentHistoryByKn,
      zsConfirmHistoryByKn: zsConfirmHistoryByKn,
      asOf: bars.isEmpty ? null : bars.last.idx,
      mathIndicatorConfig: mathIndicatorConfig,
      mathFreezeStore: mathFreezeStore,
      diverFreezeStore: diverFreezeStore,
      zsK0Frames: bundle.zsK0Frames,
      maxBsClass: maxBsClass,
      displayTrackOverride: displayTrack,
      windowStart: windowStart,
      windowEnd: windowEnd,
    );
  }
}
