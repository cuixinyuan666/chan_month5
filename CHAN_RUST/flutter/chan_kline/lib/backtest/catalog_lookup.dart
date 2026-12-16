import '../compute/chenhao_chip_compute.dart';
import '../compute/display_track_compute.dart';
import '../compute/fractal_judgment_compute.dart';
import '../compute/fx_extend_line_compute.dart';
import '../compute/fx_pole_snug_compute.dart';
import '../compute/kn_clock_timeline.dart';
import '../compute/kn_ohlc_sample_compute.dart';
import '../compute/kn_volume_series_compute.dart';
import '../compute/math_classic_compute.dart';
import '../compute/math_series_freeze_store.dart';
import '../models/bar_crosshair_feature.dart';
import '../compute/trend_line_compute.dart';
import '../models/bar_feature_lookup.dart';
import '../models/fractal_judgment_event.dart';
import '../models/zs_signal_event.dart';
import '../models/k0_confirm_signal.dart';
import '../models/kline_bar.dart';
import '../models/peak_rank_config.dart';
import '../models/level_models.dart';
import 'buy_n_var.dart';
import 'chart_line_store.dart';
import 'chip_peak_store.dart';
import 'divergence_relation.dart';
import 'divergence_relation_store.dart';
import 'signal_data_catalog.dart';
import 'structure_object.dart';
import 'trade_clock.dart';
import 'trade_value.dart';
import 'zhongshu_object_store.dart';

/// 按当步 K0 索引读「当时能看见」的值（plot/asOf）。
/// CROSS / 比较请走 [readEvalClockSeries]，不要拿铺平阶梯当穿越。
TradeScalar lookupTradeNumeric({
  required String variableId,
  required int asOf,
  required List<KlineBar> bars,
  List<LevelBundle> levels = const [],
  MathSeriesFreezeStore? mathFreeze,
  ZhongshuObjectStore? zsObjects,
  DivergenceRelationStore? diverRelations,
  ChartLineStore? lineSeries,
  BarFeatureLookup? features,
  ChipPeakFreezeStore? chipPeaks,
  double bucketStep = 0.1,
  PeakRankConfig peakRank = PeakRankConfig.defaults,
  List<K0ConfirmSignal> k0Confirms = const [],
  Map<int, List<FractalJudgmentEvent>> fractalJudgmentByKn = const {},
  Map<int, List<ZsSignalEvent>> zsJudgmentByKn = const {},
  Map<int, List<ZsSignalEvent>> zsConfirmByKn = const {},
  int bollN = 20,
  int donchianN = 20,
  double regressK = 2.0,
  List<BarCrosshairFeature> barFeatures = const [],
  KnClockTimeline? knClock,
  DisplayTrackComputer? displayTrack,
}) {
  if (bars.isEmpty || asOf < 0) return const TradeScalar.unavailable();

  final def = lookupTradeVariable(variableId, maxKn: 32);
  if (def == null || !def.expressionReady) {
    return const TradeScalar.unavailable();
  }

  final parsed = _parseId(variableId);
  if (parsed == null) return const TradeScalar.unavailable();

  final signEvents = _signEventsOf(
    parsed: parsed,
    k0Confirms: k0Confirms,
    levels: levels,
    fractalJudgmentByKn: fractalJudgmentByKn,
    zsJudgmentByKn: zsJudgmentByKn,
    zsConfirmByKn: zsConfirmByKn,
  );
  if (signEvents != null) {
    final atBar = signEvents.where((e) => e.x == asOf).toList();
    if (atBar.isEmpty) return const TradeScalar.unavailable();
    return TradeScalar.num(atBar.last.sign);
  }

  if (parsed.panel == 'RAW') {
    return _lookupRaw(
      kn: parsed.kn,
      field: parsed.rest,
      asOf: asOf,
      bars: bars,
      levels: levels,
      knClock: knClock,
    );
  }
  final zs = _lookupZsCurrent(
    parsed: parsed,
    asOf: asOf,
    zsObjects: zsObjects,
  );
  if (zs != null) return zs;
  final diver = _lookupDiverProjection(
    parsed: parsed,
    asOf: asOf,
    diverRelations: diverRelations,
  );
  if (diver != null) return diver;
  final extra = _lookupExtendedNumeric(
    parsed: parsed,
    asOf: asOf,
    bars: bars,
    levels: levels,
    knClock: knClock,
    lineSeries: lineSeries,
    features: features,
    chipPeaks: chipPeaks,
    bucketStep: bucketStep,
    peakRank: chipPeaks != null && !chipPeaks.isEmpty
        ? chipPeaks.rankConfig
        : peakRank,
    k0Confirms: k0Confirms,
  );
  if (extra != null) return extra;
  final regress = _lookupRegressionPlot(
    parsed: parsed,
    asOf: asOf,
    bars: bars,
    levels: levels,
    features: features,
    fractalJudgmentByKn: fractalJudgmentByKn,
    regressK: regressK,
    barFeatures: barFeatures,
    knClock: knClock,
    displayTrack: displayTrack,
  );
  if (regress != null) return regress;
  return _lookupFrozenPlot(
    parsed: parsed,
    asOf: asOf,
    mathFreeze: mathFreeze,
  );
}

({String panel, int kn, List<String> rest})? _parseId(String id) {
  final parts = canonicalizeTradeVarId(id).split('.');
  if (parts.length < 3) return null;
  final knTok = parts[1];
  if (!knTok.startsWith('K')) return null;
  final kn = int.tryParse(knTok.substring(1));
  if (kn == null || kn < 0) return null;
  return (panel: parts[0], kn: kn, rest: parts.sublist(2));
}

/// 收集「判断/确认·方向」SIGN 变量的事件脉冲（x=当根，sign=±1）。
/// 返回 null 表示该 id 不是 SIGN 变量；空列表表示是 SIGN 但本层无事件。
List<({int x, double sign})>? _signEventsOf({
  required ({String panel, int kn, List<String> rest}) parsed,
  required List<K0ConfirmSignal> k0Confirms,
  required List<LevelBundle> levels,
  required Map<int, List<FractalJudgmentEvent>> fractalJudgmentByKn,
  required Map<int, List<ZsSignalEvent>> zsJudgmentByKn,
  required Map<int, List<ZsSignalEvent>> zsConfirmByKn,
}) {
  if (parsed.panel != 'SUB' ||
      parsed.rest.length != 2 ||
      parsed.rest[1] != 'SIGN') {
    return null;
  }
  switch (parsed.rest[0]) {
    case 'FRACTAL_JUDGMENT':
      // 顶分型=+1 / 底分型=-1（取 fx，判断历史无 ±1 数值字段）
      return [
        for (final e in fractalJudgmentByKn[parsed.kn] ?? const <FractalJudgmentEvent>[])
          (x: e.x, sign: e.fx == 'TOP' ? 1.0 : -1.0),
      ];
    case 'FRACTAL_CONFIRM':
      // 统一按 fx 归一：顶=+1 / 底=-1（K0ConfirmSignal.value 与 LevelConfirm.value 符号约定相反，不直接用）
      if (parsed.kn == 0) {
        return [
          for (final e in k0Confirms) (x: e.x, sign: e.fx == 'TOP' ? 1.0 : -1.0),
        ];
      }
      return [
        for (final lv in levels)
          if (lv.level == parsed.kn)
            for (final c in lv.confirms)
              (x: c.x, sign: c.fx == 'TOP' ? 1.0 : -1.0),
      ];
    case 'ZS_JUDGMENT':
    case 'ZS_CONFIRM':
      // 中枢方向：上个中枢空间趋势 抬高=+1 / 下移=-1（dir>=0 视为抬高，与绘色口径一致）
      final src = parsed.rest[0] == 'ZS_JUDGMENT' ? zsJudgmentByKn : zsConfirmByKn;
      return [
        for (final e in src[parsed.kn] ?? const <ZsSignalEvent>[])
          (x: e.x, sign: e.dir >= 0 ? 1.0 : -1.0),
      ];
    default:
      return const [];
  }
}

/// SIGN 脉冲序列：仅事件当根有 ±1，其余 K0 不可用（不填 0、不沿用上一根）。
List<EvalClockPoint> _signPulseSeries(
  List<({int x, double sign})> events,
  int asOf,
) {
  final signAt = <int, double>{};
  for (final e in events) {
    if (e.x < 0 || e.x > asOf) continue;
    signAt[e.x] = e.sign;
  }
  final xs = signAt.keys.toList()..sort();
  return [
    for (var i = 0; i < xs.length; i++)
      EvalClockPoint(evalIndex: i, availableAt: xs[i], value: signAt[xs[i]]!),
  ];
}

TradeScalar _lookupRaw({
  required int kn,
  required List<String> field,
  required int asOf,
  required List<KlineBar> bars,
  required List<LevelBundle> levels,
  KnClockTimeline? knClock,
}) {
  if (field.length != 1) return const TradeScalar.unavailable();
  final f = field[0];
  if (kn == 0) {
    KlineBar? bar;
    for (final b in bars) {
      if (b.idx == asOf) {
        bar = b;
        break;
      }
    }
    if (bar == null) return const TradeScalar.unavailable();
    switch (f) {
      case 'OPEN':
        return TradeScalar.num(bar.open);
      case 'HIGH':
        return TradeScalar.num(bar.high);
      case 'LOW':
        return TradeScalar.num(bar.low);
      case 'CLOSE':
        return TradeScalar.num(bar.close);
      case 'VOLUME':
        return TradeScalar.num(bar.volume);
      case 'TICK_COUNT':
        return TradeScalar.num(_tickCountOf(bar));
      default:
        return const TradeScalar.unavailable();
    }
  }
  if (f == 'VOLUME') return const TradeScalar.unavailable();
  final samples = _knSamples(
    kn: kn,
    bars: bars,
    levels: levels,
    asOf: asOf,
    knClock: knClock,
  );
  final pts = <({int x, double v})>[];
  for (final s in samples) {
    final v = switch (f) {
      'OPEN' => s.open,
      'HIGH' => s.high,
      'LOW' => s.low,
      'CLOSE' => s.close,
      _ => null,
    };
    if (v == null) continue;
    pts.add((x: s.endX, v: v));
  }
  final series = expandPointsToK0(pts, bars.length, asOf: asOf);
  if (asOf >= series.length) return const TradeScalar.unavailable();
  final v = series[asOf];
  if (v == null) return const TradeScalar.unavailable();
  return TradeScalar.num(v);
}

bool _isRegressionPlotId(({String panel, int kn, List<String> rest}) parsed) {
  return parsed.panel == 'MAIN' &&
      parsed.rest.length == 2 &&
      parsed.rest[0] == 'REGRESS';
}

List<FractalJudgmentEvent> _regressionLiveJudgments({
  required int parentKn,
  required List<KlineBar> bars,
  required List<LevelBundle> levels,
  required int asOf,
  Map<int, List<FractalJudgmentEvent>> fractalJudgmentByKn = const {},
  List<BarCrosshairFeature> barFeatures = const [],
}) {
  final hist = fractalJudgmentByKn[parentKn];
  if (hist != null && hist.isNotEmpty) {
    return hist.where((e) => e.x <= asOf).toList();
  }
  return collectFractalJudgmentEvents(
    kn: parentKn,
    bars: bars,
    levels: levels,
    barFeatures: barFeatures,
    asOf: asOf,
  );
}

double? _regressionBandValueAt({
  required int displayKn,
  required String band,
  required int asOf,
  required List<KlineBar> bars,
  required List<LevelBundle> levels,
  List<BarCrosshairFeature> barFeatures = const [],
  Map<int, List<FractalJudgmentEvent>> fractalJudgmentByKn = const {},
  double regressK = 2.0,
  KnClockTimeline? knClock,
  DisplayTrackComputer? displayTrack,
}) {
  // [knClock] 有 → 拟合样本也走 asOf 当时的动态段（逐根在场），
  // 与其它 K1+ 变量同一套采样钟（S1/S2 · 2026-10-09 用户定「甲」）。
  // 没有 → 退回最终态段尾制（绘图 / 十字 / 诊断路径，属正常）。
  final useSamples = knClock != null && !knClock.isEmpty && displayKn > 0
      ? collectKnOhlcSamplesAt(
          displayKn: displayKn,
          timeline: knClock,
          asOf: asOf,
        )
      : null;
  final rc = computeRegressionChannelForLevel(
    displayKn: displayKn,
    bars: bars,
    levels: levels,
    barFeatures: barFeatures,
    liveJudgments: _regressionLiveJudgments(
      parentKn: displayKn + 1,
      bars: bars,
      levels: levels,
      asOf: asOf,
      fractalJudgmentByKn: fractalJudgmentByKn,
      barFeatures: barFeatures,
    ),
    k: regressK,
    asOf: asOf,
    samples: useSamples,
    displayFrames: displayTrack?.displayFrames(displayKn + 1) ?? const [],
    poleUnits: displayTrack?.poleUnitsOfLevel(displayKn + 1) ?? const [],
  );
  final series = switch (band) {
    'MID' => rc.mid,
    'UP' => rc.up,
    'DOWN' => rc.down,
    _ => null,
  };
  if (series == null || asOf < 0 || asOf >= series.length) return null;
  return series[asOf];
}

/// 回归通道：与主图/十字同源，按 eval 当步 asOf 现算（不进冻结仓）。
TradeScalar? _lookupRegressionPlot({
  required ({String panel, int kn, List<String> rest}) parsed,
  required int asOf,
  required List<KlineBar> bars,
  required List<LevelBundle> levels,
  BarFeatureLookup? features,
  Map<int, List<FractalJudgmentEvent>> fractalJudgmentByKn = const {},
double regressK = 2.0,
  List<BarCrosshairFeature> barFeatures = const [],
  KnClockTimeline? knClock,
  DisplayTrackComputer? displayTrack,
}) {
  if (!_isRegressionPlotId(parsed)) return null;
  final band = parsed.rest[1];
  final v = _regressionBandValueAt(
    displayKn: parsed.kn,
    band: band,
    asOf: asOf,
    bars: bars,
    levels: levels,
    barFeatures: barFeatures,
    fractalJudgmentByKn: fractalJudgmentByKn,
    regressK: regressK,
    knClock: knClock,
    displayTrack: displayTrack,
  );
  if (v == null) return const TradeScalar.unavailable();
  return TradeScalar.num(v);
}

/// 回归通道的 K0 铺平格：每根 K 一个值（供绘图 / 十字 / ML 与求值同源）。
List<double?> _regressionPlotGrid({
  required int kn,
  required String band,
  required int asOf,
  required List<KlineBar> bars,
  required List<LevelBundle> levels,
  BarFeatureLookup? features,
  Map<int, List<FractalJudgmentEvent>> fractalJudgmentByKn = const {},
  double regressK = 2.0,
  List<BarCrosshairFeature> barFeatures = const [],
  KnClockTimeline? knClock,
  DisplayTrackComputer Function(int asOf)? displayTrackAt,
}) {
  final n = bars.isEmpty ? 0 : bars.last.idx + 1;
  final out = List<double?>.filled(n, null);
  if (n == 0) return out;
  for (var x = 0; x < n && x <= asOf; x++) {
    out[x] = _regressionBandValueAt(
      displayKn: kn,
      band: band,
      asOf: x,
      bars: bars,
      levels: levels,
      barFeatures: barFeatures,
      fractalJudgmentByKn: fractalJudgmentByKn,
      regressK: regressK,
      knClock: knClock,
      displayTrack: displayTrackAt?.call(x),
    );
  }
  return out;
}

/// 回归通道的求值样本。
///
/// **[2026-10-09 · S1/S2，用户定「甲」]** 此前直接按 K0 逐根产出，与目录声明的
/// `evalClock = knSample`（K1+ 虚拟K样本钟）**自相矛盾** —— 同一个条件里，
/// 写 K1 均线在左还是在右会得到不同的对齐结果。现改为：
/// ①值仍按 K0 逐根现算（与图上/十字同源，一格一个值）；
/// ②K1+ 的**采样点**交给 [_plotEvalSeries] 按 knSample 走（与其余 K1+ 变量同一套钟）。
List<EvalClockPoint> _regressionEvalSeries({
  required int kn,
  required String band,
  required int asOf,
  required List<KlineBar> bars,
  required List<LevelBundle> levels,
  BarFeatureLookup? features,
  Map<int, List<FractalJudgmentEvent>> fractalJudgmentByKn = const {},
double regressK = 2.0,
  List<BarCrosshairFeature> barFeatures = const [],
  KnClockTimeline? knClock,
  DisplayTrackComputer Function(int asOf)? displayTrackAt,
}) {
  final plot = _regressionPlotGrid(
    kn: kn,
    band: band,
    asOf: asOf,
    bars: bars,
    levels: levels,
    features: features,
    fractalJudgmentByKn: fractalJudgmentByKn,
    regressK: regressK,
    barFeatures: barFeatures,
    knClock: knClock,
    displayTrackAt: displayTrackAt,
  );
  return _plotEvalSeries(
    kn: kn,
    evalClock: evalClockForDisplayKn(kn),
    plot: plot,
    asOf: asOf,
    bars: bars,
    levels: levels,
    knClock: knClock,
  );
}

/// 图上/十字用的铺平格子：只读冻结仓，禁止现算第二套 MACD/RSI/KDJ/布林。
TradeScalar _lookupFrozenPlot({
  required ({String panel, int kn, List<String> rest}) parsed,
  required int asOf,
  required MathSeriesFreezeStore? mathFreeze,
}) {
  if (mathFreeze == null) return const TradeScalar.unavailable();
  final series = frozenPlotSeries(parsed: parsed, store: mathFreeze);
  if (series == null || asOf < 0 || asOf >= series.length) {
    return const TradeScalar.unavailable();
  }
  final v = series[asOf];
  if (v == null) return const TradeScalar.unavailable();
  return TradeScalar.num(v);
}

/// 从冻结仓取出与图上同一份 K0 格子序列。没有仓/对不上字段 → null。
List<double?>? frozenPlotSeries({
  required ({String panel, int kn, List<String> rest}) parsed,
  required MathSeriesFreezeStore store,
}) {
  if (parsed.panel == 'MAIN' &&
      parsed.rest.length == 2 &&
      parsed.rest[0] == 'MA') {
    final period = int.tryParse(parsed.rest[1]);
    if (period == null || period < 1) return null;
    return store.mean(parsed.kn)?[period];
  }
  if (parsed.panel == 'MAIN' &&
      parsed.rest.length >= 2 &&
      parsed.rest[0] == 'BOLL') {
    return _bollField(store.boll(parsed.kn), parsed.rest[1]);
  }
  if (parsed.panel == 'MAIN' &&
      parsed.rest.length >= 2 &&
      parsed.rest[0] == 'DONCHIAN') {
    return _donchianField(store.donchian(parsed.kn), parsed.rest[1]);
  }
  if (parsed.panel != 'SUB' || parsed.rest.isEmpty) return null;
  switch (parsed.rest[0]) {
    case 'MACD':
      if (parsed.rest.length < 2) return null;
      final m = store.macd(parsed.kn);
      if (m == null) return null;
      return switch (parsed.rest[1]) {
        'DIF' => m.dif,
        'DEA' => m.dea,
        'HIST' => m.macd,
        _ => null,
      };
    case 'RSI':
      if (parsed.rest.length < 2 || parsed.rest[1] != 'VALUE') return null;
      return store.rsi(parsed.kn);
    case 'KDJ':
      if (parsed.rest.length < 2) return null;
      final k = store.kdj(parsed.kn);
      if (k == null) return null;
      return switch (parsed.rest[1]) {
        'K' => k.k,
        'D' => k.d,
        'J' => k.j,
        _ => null,
      };
    default:
      return null;
  }
}

({String panel, int kn, List<String> rest})? parseTradeVariableId(String id) =>
    _parseId(id);

/// evalClock 上的一个样本：条件/穿越只走这里，不走铺平后的 K0 阶梯。
class EvalClockPoint {
  /// 该钟上的样本序号（0 起）
  final int evalIndex;
  /// 当时系统能知道这点的 K0 索引（成交也用这根轴）
  final int availableAt;
  final double value;

  const EvalClockPoint({
    required this.evalIndex,
    required this.availableAt,
    required this.value,
  });
}

/// 读变量在 evalClock 上的样本序列（asOf 截断）。
/// CROSS 必须用这份；[lookupTradeNumeric] 是当根 K0 能看见的 plot/asOf 读数。
List<EvalClockPoint> readEvalClockSeries({
  required String variableId,
  required int asOf,
  required List<KlineBar> bars,
  List<LevelBundle> levels = const [],
  MathSeriesFreezeStore? mathFreeze,
  ZhongshuObjectStore? zsObjects,
  DivergenceRelationStore? diverRelations,
  ChartLineStore? lineSeries,
  BarFeatureLookup? features,
  ChipPeakFreezeStore? chipPeaks,
  double bucketStep = 0.1,
  PeakRankConfig peakRank = PeakRankConfig.defaults,
  List<K0ConfirmSignal> k0Confirms = const [],
  Map<int, List<FractalJudgmentEvent>> fractalJudgmentByKn = const {},
  Map<int, List<ZsSignalEvent>> zsJudgmentByKn = const {},
  Map<int, List<ZsSignalEvent>> zsConfirmByKn = const {},
  int bollN = 20,
  int donchianN = 20,
  double regressK = 2.0,
  List<BarCrosshairFeature> barFeatures = const [],
  KnClockTimeline? knClock,
  DisplayTrackComputer Function(int asOf)? displayTrackAt,
}) {
  if (bars.isEmpty || asOf < 0) return const [];
  final def = lookupTradeVariable(variableId, maxKn: 32);
  if (def == null || !def.expressionReady) return const [];
  final parsed = _parseId(variableId);
  if (parsed == null) return const [];

  final signEvents = _signEventsOf(
    parsed: parsed,
    k0Confirms: k0Confirms,
    levels: levels,
    fractalJudgmentByKn: fractalJudgmentByKn,
    zsJudgmentByKn: zsJudgmentByKn,
    zsConfirmByKn: zsConfirmByKn,
  );
  if (signEvents != null) return _signPulseSeries(signEvents, asOf);

  if (parsed.panel == 'RAW') {
    if (parsed.rest.length != 1) return const [];
    return _rawEvalSeries(
      kn: parsed.kn,
      field: parsed.rest[0],
      asOf: asOf,
      bars: bars,
      levels: levels,
      knClock: knClock,
    );
  }
  final zsProj = _zsProjectionOf(parsed);
  if (zsProj != null) {
    return _zsCurrentEvalSeries(
      kn: parsed.kn,
      projection: zsProj.proj,
      active: zsProj.active,
      asOf: asOf,
      bars: bars,
      levels: levels,
      zsObjects: zsObjects,
      knClock: knClock,
    );
  }
  final diverField = _diverProjectionField(parsed);
  if (diverField != null) {
    return _diverEvalSeries(
      kn: parsed.kn,
      field: diverField,
      asOf: asOf,
      bars: bars,
      levels: levels,
      diverRelations: diverRelations,
      knClock: knClock,
    );
  }
  final extraPlot = _extendedPlotSeries(
    parsed: parsed,
    asOf: asOf,
    bars: bars,
    levels: levels,
    knClock: knClock,
    lineSeries: lineSeries,
    features: features,
    chipPeaks: chipPeaks,
    bucketStep: bucketStep,
    peakRank: chipPeaks != null && !chipPeaks.isEmpty
        ? chipPeaks.rankConfig
        : peakRank,
    k0Confirms: k0Confirms,
  );
  if (extraPlot != null) {
    return _plotEvalSeries(
      kn: parsed.kn,
      evalClock: def.evalClock ?? TradeEvalClock.k0Bar,
      plot: extraPlot,
      asOf: asOf,
      bars: bars,
      levels: levels,
      knClock: knClock,
    );
  }
  if (_isRegressionPlotId(parsed)) {
    return _regressionEvalSeries(
      kn: parsed.kn,
      band: parsed.rest[1],
      asOf: asOf,
      bars: bars,
      levels: levels,
      features: features,
      fractalJudgmentByKn: fractalJudgmentByKn,
      regressK: regressK,
      barFeatures: barFeatures,
      knClock: knClock,
      displayTrackAt: displayTrackAt,
    );
  }
  if (mathFreeze == null) return const [];
  final plot = frozenPlotSeries(parsed: parsed, store: mathFreeze);
  if (plot == null) return const [];
  return _plotEvalSeries(
    kn: parsed.kn,
    evalClock: def.evalClock ?? evalClockForDisplayKn(parsed.kn),
    plot: plot,
    asOf: asOf,
    bars: bars,
    levels: levels,
    knClock: knClock,
  );
}

/// 副图 MACD/RSI/KDJ：变量 vs 常数比较时走 K0 铺平格（与十字线/副图持值同口径）。
/// knSample 稀疏样本只用于穿越/事件，不等于图上每根 K0 看见的数。
List<EvalClockPoint> readSubIndicatorPlotGridSeries({
  required String variableId,
  required int asOf,
  required List<KlineBar> bars,
  List<LevelBundle> levels = const [],
  MathSeriesFreezeStore? mathFreeze,
}) {
  if (bars.isEmpty || asOf < 0 || mathFreeze == null) return const [];
  final parsed = _parseId(variableId);
  if (parsed == null || parsed.panel != 'SUB') return const [];
  if (parsed.rest.isEmpty) return const [];
  final kind = parsed.rest[0];
  if (kind != 'MACD' && kind != 'RSI' && kind != 'KDJ') return const [];
  final plot = frozenPlotSeries(parsed: parsed, store: mathFreeze);
  if (plot == null) return const [];
  return _plotEvalSeries(
    kn: parsed.kn,
    evalClock: TradeEvalClock.k0Bar,
    plot: plot,
    asOf: asOf,
    bars: bars,
    levels: levels,
  );
}

/// K1+ 采样钟取样：有 [knClock] 用 asOf 当时的段划分（动态段口径，回测/寻优用）；
/// 否则退回最终态 levels（绘图/诊断用）。
///
/// **[2026-10-09 · S6] 退化不再无声**：两类退场各计一次
/// （见 [KnClockDiagnostics]）。回归测试断言它们为 0 —— 此前这条兜底
/// 让「主图没记采样钟」这种错一路静默通过，是 lessons_learned.md 第 11 条的成因。
List<KnOhlcSample> _knSamples({
  required int kn,
  required List<KlineBar> bars,
  required List<LevelBundle> levels,
  required int? asOf,
  KnClockTimeline? knClock,
}) {
  if (knClock != null && !knClock.isEmpty) {
    return collectKnOhlcSamplesAt(displayKn: kn, timeline: knClock, asOf: asOf);
  }
  if (knClock == null) {
    KnClockDiagnostics.missingTimelineFallbacks++;
  } else {
    KnClockDiagnostics.emptyTimelineFallbacks++;
  }
  return collectKnOhlcSamples(
    displayKn: kn,
    bars: bars,
    levels: levels,
    asOf: asOf,
  );
}

List<EvalClockPoint> _rawEvalSeries({
  required int kn,
  required String field,
  required int asOf,
  required List<KlineBar> bars,
  required List<LevelBundle> levels,
  KnClockTimeline? knClock,
}) {
  if (kn == 0) {
    final out = <EvalClockPoint>[];
    var i = 0;
    for (final b in bars) {
      if (b.idx > asOf) continue;
      final v = switch (field) {
        'OPEN' => b.open,
        'HIGH' => b.high,
        'LOW' => b.low,
        'CLOSE' => b.close,
        'VOLUME' => b.volume,
        'TICK_COUNT' => _tickCountOf(b),
        _ => null,
      };
      if (v == null) continue;
      out.add(EvalClockPoint(evalIndex: i, availableAt: b.idx, value: v));
      i++;
    }
    return out;
  }
  if (field == 'VOLUME') return const [];
  final samples = _knSamples(
    kn: kn,
    bars: bars,
    levels: levels,
    asOf: asOf,
    knClock: knClock,
  );
  final out = <EvalClockPoint>[];
  for (var i = 0; i < samples.length; i++) {
    final s = samples[i];
    final v = switch (field) {
      'OPEN' => s.open,
      'HIGH' => s.high,
      'LOW' => s.low,
      'CLOSE' => s.close,
      _ => null,
    };
    if (v == null) continue;
    out.add(EvalClockPoint(evalIndex: i, availableAt: s.endX, value: v));
  }
  return out;
}

/// 冻结仓是 K0 格子；条件只在 evalClock 样本上取。
/// 连线斜率/比例/节奏虽是 Kn 变量，计算钟仍是 K0 一根一根，不能按层号误走虚拟K。
List<EvalClockPoint> _plotEvalSeries({
  required int kn,
  required TradeEvalClock evalClock,
  required List<double?> plot,
  required int asOf,
  required List<KlineBar> bars,
  required List<LevelBundle> levels,
  KnClockTimeline? knClock,
}) {
  if (evalClock == TradeEvalClock.k0Bar) {
    final out = <EvalClockPoint>[];
    var i = 0;
    for (final b in bars) {
      if (b.idx > asOf) continue;
      if (b.idx >= plot.length) continue;
      final v = plot[b.idx];
      if (v == null) continue;
      out.add(EvalClockPoint(evalIndex: i, availableAt: b.idx, value: v));
      i++;
    }
    return out;
  }

  final samples = _knSamples(
    kn: kn,
    bars: bars,
    levels: levels,
    asOf: asOf,
    knClock: knClock,
  );
  final out = <EvalClockPoint>[];
  for (var i = 0; i < samples.length; i++) {
    final x = samples[i].endX;
    if (x < 0 || x >= plot.length) continue;
    final v = plot[x];
    if (v == null) continue;
    out.add(EvalClockPoint(evalIndex: i, availableAt: x, value: v));
  }
  return out;
}

List<double?>? _bollField(BollK0Series? b, String band) {
  if (b == null) return null;
  switch (band) {
    case 'MID':
      return b.mid;
    case 'UP':
      return b.up;
    case 'DOWN':
      return b.down;
    default:
      return null;
  }
}

List<double?>? _donchianField(DonchianK0Series? d, String band) {
  if (d == null) return null;
  switch (band) {
    case 'UP':
      return d.up;
    case 'MID':
      return d.mid;
    case 'DOWN':
      return d.down;
    default:
      return null;
  }
}

({ZsProjection proj, bool active})? _zsProjectionOf(
  ({String panel, int kn, List<String> rest}) parsed,
) {
  if (parsed.panel != 'STRUCTURE') return null;
  if (parsed.rest.length != 3) return null;
  if (parsed.rest[0] != 'ZS') return null;
  final kind = parsed.rest[1];
  if (kind != 'CURRENT' && kind != 'ACTIVE') return null;
  final proj = switch (parsed.rest[2]) {
    'HIGH' => ZsProjection.high,
    'LOW' => ZsProjection.low,
    'CENTER' => ZsProjection.center,
    _ => null,
  };
  if (proj == null) return null;
  return (proj: proj, active: kind == 'ACTIVE');
}

/// 没有对应中枢 → 不可用（不是 0）。ACTIVE 不沿用框外旧值。
TradeScalar? _lookupZsCurrent({
  required ({String panel, int kn, List<String> rest}) parsed,
  required int asOf,
  required ZhongshuObjectStore? zsObjects,
}) {
  final spec = _zsProjectionOf(parsed);
  if (spec == null) return null;
  if (zsObjects == null || zsObjects.isEmpty) {
    return const TradeScalar.unavailable();
  }
  final v = spec.active
      ? zsObjects.projectActive(
          displayKn: parsed.kn,
          asOf: asOf,
          projection: spec.proj,
        )
      : zsObjects.projectCurrent(
          displayKn: parsed.kn,
          asOf: asOf,
          projection: spec.proj,
        );
  if (v == null) return const TradeScalar.unavailable();
  return TradeScalar.num(v);
}

/// 中枢投影跟该层收盘同一套计算钟：K0 一根一根，K1+ 虚拟K右端。
List<EvalClockPoint> _zsCurrentEvalSeries({
  required int kn,
  required ZsProjection projection,
  required bool active,
  required int asOf,
  required List<KlineBar> bars,
  required List<LevelBundle> levels,
  required ZhongshuObjectStore? zsObjects,
  KnClockTimeline? knClock,
}) {
  if (zsObjects == null || zsObjects.isEmpty) return const [];
  final grid = _rawEvalSeries(
    kn: kn,
    field: 'CLOSE',
    asOf: asOf,
    bars: bars,
    levels: levels,
    knClock: knClock,
  );
  final out = <EvalClockPoint>[];
  var i = 0;
  for (final g in grid) {
    final v = active
        ? zsObjects.projectActive(
            displayKn: kn,
            asOf: g.availableAt,
            projection: projection,
          )
        : zsObjects.projectCurrent(
            displayKn: kn,
            asOf: g.availableAt,
            projection: projection,
          );
    if (v == null) continue;
    out.add(EvalClockPoint(
      evalIndex: i,
      availableAt: g.availableAt,
      value: v,
    ));
    i++;
  }
  return out;
}

/// RATIO / DIRECTION。EXISTS 是事件，不走这里。
String? _diverProjectionField(
  ({String panel, int kn, List<String> rest}) parsed,
) {
  if (parsed.panel != 'STRUCTURE') return null;
  if (parsed.rest.length != 2) return null;
  if (parsed.rest[0] != 'DIVERGENCE') return null;
  final f = parsed.rest[1];
  if (f == 'RATIO' || f == 'DIRECTION') return f;
  return null;
}

/// 没有当时可见的确认背驰关系 → 不可用（不是 0）。
TradeScalar? _lookupDiverProjection({
  required ({String panel, int kn, List<String> rest}) parsed,
  required int asOf,
  required DivergenceRelationStore? diverRelations,
}) {
  final field = _diverProjectionField(parsed);
  if (field == null) return null;
  if (diverRelations == null || diverRelations.isEmpty) {
    return const TradeScalar.unavailable();
  }
  final rel = diverRelations.resolveCurrent(
    displayKn: parsed.kn,
    asOf: asOf,
  );
  if (rel == null) return const TradeScalar.unavailable();
  if (field == 'RATIO') {
    final r = rel.ratio;
    if (r == null) return const TradeScalar.unavailable();
    return TradeScalar.num(r);
  }
  return TradeScalar.num(divergenceDirectionCode(rel.direction));
}

/// 背驰投影跟该层收盘同一套计算钟：K0 一根一根，K1+ 虚拟K右端。
///
/// **[knClock] 必传（2026-10-09 修）**：此前漏传，导致 K1+ 背驰力度比/方向的采样点
/// 取自**最终态**段划分（冻段口径），信号被推到段尾，且不报错——与同函数里
/// RAW 分支、中枢分支都传了 knClock 的写法自相矛盾。
List<EvalClockPoint> _diverEvalSeries({
  required int kn,
  required String field,
  required int asOf,
  required List<KlineBar> bars,
  required List<LevelBundle> levels,
  required DivergenceRelationStore? diverRelations,
  KnClockTimeline? knClock,
}) {
  if (diverRelations == null || diverRelations.isEmpty) return const [];
  final grid = _rawEvalSeries(
    kn: kn,
    field: 'CLOSE',
    asOf: asOf,
    bars: bars,
    levels: levels,
    knClock: knClock,
  );
  final out = <EvalClockPoint>[];
  var i = 0;
  for (final g in grid) {
    final rel = diverRelations.resolveCurrent(
      displayKn: kn,
      asOf: g.availableAt,
    );
    if (rel == null) continue;
    double? v;
    if (field == 'RATIO') {
      v = rel.ratio;
    } else if (field == 'DIRECTION') {
      v = divergenceDirectionCode(rel.direction);
    }
    if (v == null) continue;
    out.add(EvalClockPoint(
      evalIndex: i,
      availableAt: g.availableAt,
      value: v,
    ));
    i++;
  }
  return out;
}

double _tickCountOf(KlineBar b) {
  return computeK0TickCountSeries([b]).first;
}

double? _featureNum(BarFeatureLookup? features, int asOf, String key) {
  final row = features?[asOf];
  if (row == null) return null;
  final sub = row['sub'];
  if (sub is! Map) return null;
  final v = sub[key];
  if (v is num) return v.toDouble();
  return null;
}

TradeScalar _optNum(double? v) =>
    v == null ? const TradeScalar.unavailable() : TradeScalar.num(v);

/// 斜率/比例/节奏/量笔/三极平行/顶底对弦/对弦平移：读会话历史或十字已冻格子。
TradeScalar? _lookupExtendedNumeric({
  required ({String panel, int kn, List<String> rest}) parsed,
  required int asOf,
  required List<KlineBar> bars,
  required List<LevelBundle> levels,
  KnClockTimeline? knClock,
  required ChartLineStore? lineSeries,
  required BarFeatureLookup? features,
  required ChipPeakFreezeStore? chipPeaks,
  required double bucketStep,
  required PeakRankConfig peakRank,
  required List<K0ConfirmSignal> k0Confirms,
}) {
  final plot = _extendedPlotSeries(
    parsed: parsed,
    asOf: asOf,
    bars: bars,
    levels: levels,
    knClock: knClock,
    lineSeries: lineSeries,
    features: features,
    chipPeaks: chipPeaks,
    bucketStep: bucketStep,
    peakRank: peakRank,
    k0Confirms: k0Confirms,
  );
  if (plot == null) return null;
  if (asOf < 0 || asOf >= plot.length) return const TradeScalar.unavailable();
  return _optNum(plot[asOf]);
}

List<double?>? _extendedPlotSeries({
  required ({String panel, int kn, List<String> rest}) parsed,
  required int asOf,
  required List<KlineBar> bars,
  required List<LevelBundle> levels,
  KnClockTimeline? knClock,
  required ChartLineStore? lineSeries,
  required BarFeatureLookup? features,
  required ChipPeakFreezeStore? chipPeaks,
  required double bucketStep,
  required PeakRankConfig peakRank,
  required List<K0ConfirmSignal> k0Confirms,
}) {
  if (bars.isEmpty) return null;
  final chenhao = chenhaoPlotSeries(
    panel: parsed.panel,
    kn: parsed.kn,
    rest: parsed.rest,
    bars: bars,
    asOf: asOf,
  );
  if (chenhao != null) return chenhao;
  final n = bars.last.idx + 1;
  if (n <= 0) return null;

  final peakPlot = _chipPeakPlotSeries(
    parsed: parsed,
    asOf: asOf,
    bars: bars,
    n: n,
    chipPeaks: chipPeaks,
    bucketStep: bucketStep,
    peakRank: peakRank,
  );
  if (peakPlot != null) return peakPlot;

  if (parsed.panel == 'SUB' &&
      parsed.rest.length == 1 &&
      parsed.rest[0] == 'LINE_SLOPE') {
    final out = List<double?>.filled(n, null);
    final lines = lineSeries ?? ChartLineStore.empty;
    for (final p in lines.lineSlopeByKn[parsed.kn] ?? const []) {
      if (p.x >= 0 && p.x < n && p.x <= asOf) out[p.x] = p.slope;
    }
    return out;
  }
  if (parsed.panel == 'SUB' &&
      parsed.rest.length == 1 &&
      parsed.rest[0] == 'ADJACENT_RATIO') {
    final out = List<double?>.filled(n, null);
    final lines = lineSeries ?? ChartLineStore.empty;
    for (final p in lines.adjacentRatioByKn[parsed.kn] ?? const []) {
      if (p.x >= 0 && p.x < n && p.x <= asOf) out[p.x] = p.ratio;
    }
    return out;
  }
  if (parsed.panel == 'MAIN' &&
      parsed.rest.length == 1 &&
      parsed.rest[0] == 'STEP_RHYTHM') {
    final out = List<double?>.filled(n, null);
    final lines = lineSeries ?? ChartLineStore.empty;
    for (final p in lines.stepRhythmByKn[parsed.kn] ?? const []) {
      if (p.x >= 0 && p.x < n && p.x <= asOf && out[p.x] == null) {
        out[p.x] = p.value;
      }
    }
    return out;
  }
  if (parsed.panel == 'SUB' &&
      parsed.rest.length == 1 &&
      (parsed.rest[0] == 'VOLUME' || parsed.rest[0] == 'TICK_COUNT') &&
      parsed.kn >= 1) {
    // S3（2026-10-09）：K1+ 的量/笔，区间划分必须取 **asOf 当时** 的段，
    // 否则就是「用后来定型的段划分去回溯当时」的假当下性 —— 后来一段合并
    // 或延伸，会把当时的 K1 累计值整段改写。
    // 数据源直接取 KnClockTimeline.at(level, asOf)（V1 起就是按层分轨的
    // 权威快照），不在这里另造一套截断逻辑，避免同口径两份实现漂移。
    Map<int, KnUnitsAsOf>? unitsAsOf;
    if (knClock != null && !knClock.isEmpty && parsed.kn >= 1) {
      unitsAsOf = {parsed.kn - 1: knClock.at(parsed.kn - 1, asOf)};
    }
    final all = parsed.rest[0] == 'VOLUME'
        ? computeAllKnVolumeSeries(
            bars: bars, levels: levels, unitsAsOf: unitsAsOf, asOf: asOf)
        : computeAllKnTickCountSeries(
            bars: bars, levels: levels, unitsAsOf: unitsAsOf, asOf: asOf);
    final series = all[parsed.kn];
    if (series == null) return List<double?>.filled(n, null);
    return [
      for (var i = 0; i < n; i++)
        i < series.length && i <= asOf ? series[i] : null,
    ];
  }
  if (parsed.panel == 'MAIN' && parsed.rest.isNotEmpty) {
    final head = parsed.rest[0];
    if (head == 'FX_TRIPLE' ||
        head == 'FX_QUAD' ||
        head == 'TREND_LINE' ||
        // 2026-10-09 补（V4）：这三个在目录里已登记，却没进白名单，
        // 条件求值恒返回空 → 引用它们的策略永远不出信号且不报错。
        head == 'FX_CHORD_TRANSLATED' ||
        head == 'WNMR_SEGMENT' ||
        head == 'FX_BOTTOM_SNUG' ||
        head == 'FX_TOP_SNUG') {
      return _geometryPriceSeries(
        parsed: parsed,
        asOf: asOf,
        bars: bars,
        levels: levels,
        features: features,
        k0Confirms: k0Confirms,
        n: n,
      );
    }
  }
  return null;
}

List<double?>? _chipPeakPlotSeries({
  required ({String panel, int kn, List<String> rest}) parsed,
  required int asOf,
  required List<KlineBar> bars,
  required int n,
  required ChipPeakFreezeStore? chipPeaks,
  required double bucketStep,
  required PeakRankConfig peakRank,
}) {
  if (parsed.panel != 'SUB' || parsed.kn != 0) return null;
  if (parsed.rest.length < 2 || parsed.rest[1] != 'PEAK') return null;
  final varId = 'SUB.K${parsed.kn}.${parsed.rest.join('.')}';
  final peak = parseChipPeakTradeVarId(varId);
  if (peak == null) return null;
  final kind = peak.kind;
  final suffix = peak.suffix;
  final field = peak.field;
  final rank = chipPeaks != null && !chipPeaks.isEmpty
      ? chipPeaks.rankConfig
      : peakRank;
  final scheme = rank.schemeId;
  final out = List<double?>.filled(n, null);
  final useStore = chipPeaks != null && !chipPeaks.isEmpty;
  for (var x = 0; x < n && x <= asOf; x++) {
    out[x] = useStore
        ? peakScalarFromStore(
            store: chipPeaks,
            kind: kind,
            suffix: suffix,
            field: field,
            asOf: x,
            bars: bars,
            scheme: scheme,
          )
        : liveProfilePeakScalar(
            kind: kind,
            suffix: suffix,
            field: field,
            asOf: x,
            bars: bars,
            bucketStep: bucketStep,
            rank: rank,
          );
  }
  return out;
}

List<double?> _geometryPriceSeries({
  required ({String panel, int kn, List<String> rest}) parsed,
  required int asOf,
  required List<KlineBar> bars,
  required List<LevelBundle> levels,
  required BarFeatureLookup? features,
  required List<K0ConfirmSignal> k0Confirms,
  required int n,
}) {
  final kn = parsed.kn;
  final out = List<double?>.filled(n, null);
  String? featureKey;
  if (parsed.rest[0] == 'FX_TRIPLE') {
    featureKey = 'fx_triple_price_$kn';
  } else if (parsed.rest[0] == 'FX_QUAD' && parsed.rest.length >= 2) {
    featureKey = parsed.rest[1] == 'TOP'
        ? 'fx_quad_top_price_$kn'
        : parsed.rest[1] == 'BOTTOM'
            ? 'fx_quad_bottom_price_$kn'
            : null;
  } else if (parsed.rest[0] == 'TREND_LINE' && parsed.rest.length >= 2) {
    featureKey = parsed.rest[1] == 'SUPPORT'
        ? 'trend_support_price_$kn'
        : parsed.rest[1] == 'RESIST'
            ? 'trend_resist_price_$kn'
            : null;
  } else if (parsed.rest[0] == 'FX_CHORD_TRANSLATED') {
    featureKey = 'fx_chord_translated_price_$kn';
  } else if (parsed.rest[0] == 'WNMR_SEGMENT' && parsed.rest.length >= 2) {
    featureKey = parsed.rest[1] == 'BUY'
        ? 'wnmr_segment_buy_$kn'
        : parsed.rest[1] == 'SELL'
            ? 'wnmr_segment_sell_$kn'
            : null;
  } else if (parsed.rest[0] == 'FX_BOTTOM_SNUG') {
    featureKey = 'fx_bottom_snug_price_$kn';
  } else if (parsed.rest[0] == 'FX_TOP_SNUG') {
    featureKey = 'fx_top_snug_price_$kn';
  }
  var filled = 0;
  if (featureKey != null && features != null) {
    for (var x = 0; x < n && x <= asOf; x++) {
      final v = _featureNum(features, x, featureKey);
      if (v != null) {
        out[x] = v;
        filled++;
      }
    }
  }
  if (filled > 0) return out;
  for (var x = 0; x < n && x <= asOf; x++) {
    if (parsed.rest[0] == 'FX_TRIPLE') {
      final poles = collectLevelFxPoles(
        displayKn: kn,
        bars: bars,
        k0Confirms: k0Confirms,
        levels: levels,
        asOf: x,
      );
      out[x] = triplePriceReadout(
        calcAllTripleGroups(poles),
        atX: x,
        focusX: x,
      );
    } else if (parsed.rest[0] == 'FX_QUAD' && parsed.rest.length >= 2) {
      final poles = collectLevelFxPoles(
        displayKn: kn,
        bars: bars,
        k0Confirms: k0Confirms,
        levels: levels,
        asOf: x,
      );
      final q = quadPriceReadout(
        calcAllQuadGroups(poles),
        atX: x,
        focusX: x,
      );
      out[x] = parsed.rest[1] == 'TOP' ? q.top : q.bottom;
    } else if (parsed.rest[0] == 'TREND_LINE' && parsed.rest.length >= 2) {
      final tl = trendLinePriceReadout(
        calcTrendLineGroupsForLevel(
          displayKn: kn,
          levels: levels,
          asOf: x,
        ),
        atX: x,
        focusX: x,
      );
      out[x] = parsed.rest[1] == 'SUPPORT' ? tl.support : tl.resistance;
    } else if (parsed.rest[0] == 'FX_CHORD_TRANSLATED') {
      final poles = collectLevelFxPoles(
        displayKn: kn,
        bars: bars,
        k0Confirms: k0Confirms,
        levels: levels,
        asOf: x,
      );
      out[x] = chordTranslatedPriceReadout(
        calcAllChordTranslatedGroups(poles),
        atX: x,
        focusX: x,
      );
    } else if (parsed.rest[0] == 'FX_BOTTOM_SNUG') {
      out[x] = bottomSnugPriceReadout(
        calcBottomSnugGroupsForLevel(
          displayKn: kn,
          bars: bars,
          k0Confirms: k0Confirms,
          levels: levels,
          asOf: x,
        ),
        atX: x,
        focusX: x,
      );
    } else if (parsed.rest[0] == 'FX_TOP_SNUG') {
      out[x] = topSnugPriceReadout(
        calcTopSnugGroupsForLevel(
          displayKn: kn,
          bars: bars,
          k0Confirms: k0Confirms,
          levels: levels,
          asOf: x,
        ),
        atX: x,
        focusX: x,
      );
    }
  }
  return out;
}
