import '../compute/display_track_compute.dart';
import '../compute/kn_clock_timeline.dart';
import '../compute/math_series_freeze_store.dart';
import '../models/bar_crosshair_feature.dart';
import '../models/bar_feature_lookup.dart';
import '../models/kline_bar.dart';
import '../models/level_models.dart';
import '../models/math_indicator_config.dart';
import 'backtest_result.dart';
import 'backtest_run_context.dart';
import 'chan_event_store.dart';
import 'chart_line_store.dart';
import 'chip_peak_store.dart';
import 'divergence_relation_store.dart';
import 'condition_eval.dart';
import 'cost_models.dart';
import 'mini_loop.dart';
import 'signal_event.dart';
import 'strategy_compile.dart';
import 'strategy_config.dart';
import 'zhongshu_object_store.dart';

/// 引擎版本：以后缠论/撮合规则改了，旧报告能对上是哪一版跑的。
const String kBacktestEngineVersion = 'backtest-workbench-v9-fill-price';

/// 一次回测运行：策略 + 当时数据范围 + 引擎版本 + 结果。
/// UI 不直接塞一堆散参数进引擎。
class BacktestRun {
  final String runId;
  final String engineVersion;
  final DateTime startedAt;
  final StrategyConfig strategyConfig;
  final BacktestDataScope sourceRange;
  final BacktestRunContext? context;
  final BacktestResult? result;
  final String? error;

  const BacktestRun({
    required this.runId,
    required this.engineVersion,
    required this.startedAt,
    required this.strategyConfig,
    required this.sourceRange,
    this.context,
    this.result,
    this.error,
  });

  bool get ok => error == null && result != null;
}

/// 编译 AST → 求值信号 → 现有撮合/净值核心。Flutter 不再重算条件或收益。
BacktestRun executeStrategyBacktest({
  required StrategyConfig config,
  required BacktestDataScope scope,
  required List<KlineBar> bars,
  List<LevelBundle> levels = const [],
  required MathSeriesFreezeStore mathFreeze,
  ChanEventStore chanEvents = ChanEventStore.empty,
  ZhongshuObjectStore? zsObjects,
  DivergenceRelationStore? diverRelations,
  ChartLineStore? lineSeries,
  BarFeatureLookup? features,
  ChipPeakFreezeStore? chipPeaks,
  double bucketStep = 0.1,
  int bollN = 20,
  int donchianN = 20,
  int maxKn = 8,
  double regressK = 2.0,
  List<BarCrosshairFeature> barFeatures = const [],
  MathIndicatorConfig mathConfig = const MathIndicatorConfig(),
  DateTime? now,
  String? runId,
  /// 寻优等批量场景：外层已编译则跳过重编 AST（求值/撮合口径不变）。
  StrategyCompileOk? precompiled,
  /// 仅保留计划成交根 `executeX` 严格大于该值的信号（样本外独立重跑）。
  int? minExecuteXExclusive,
  /// K1+ 采样钟的 asOf 当时段划分时间线（动态段口径）。
  /// 传了就用「当时那一段走到哪」采样；为 null 退回最终态 levels（仅诊断用）。
  KnClockTimeline? knClock,
  /// 寻优等批量场景传 false：跳过「按规则归因」（寻优零消费，代价见 buildBacktestResult）。
  bool computeRulePerf = true,
  /// 统一展示轨工厂（与主图同源）：回归通道等变量按 asOf 取父层展示框与承载单元。
  DisplayTrackAt? displayTrackAt,
}) {
  final started = now ?? DateTime.now();
  final id = runId ?? 'run_${started.millisecondsSinceEpoch}';
  final runCtx = buildRunContext(
    runId: id,
    engineVersion: kBacktestEngineVersion,
    config: config.copyWith(dataScope: scope),
    scope: scope,
  );
  final StrategyCompileResult compiled = precompiled != null
      ? precompiled
      : compileStrategyConfig(config, maxKn: maxKn);
  if (compiled is StrategyCompileIllegal) {
    return BacktestRun(
      runId: id,
      engineVersion: kBacktestEngineVersion,
      startedAt: started,
      strategyConfig: config,
      sourceRange: scope,
      context: runCtx,
      error: compiled.reason,
    );
  }
  final ok = compiled as StrategyCompileOk;
  if (bars.isEmpty) {
    return BacktestRun(
      runId: id,
      engineVersion: kBacktestEngineVersion,
      startedAt: started,
      strategyConfig: config,
      sourceRange: scope,
      context: runCtx,
      error: '还没有可回测的 K 线，请先加载并走到至少一根',
    );
  }
  final cut = scope.asOfX < 0
      ? (bars.isEmpty ? 0 : bars.last.idx)
      : scope.asOfX;
  final ctx = CondEvalCtx(
    asOf: cut,
    bars: bars,
    levels: levels,
    mathFreeze: mathFreeze,
    chanEvents: chanEvents,
    zsObjects: zsObjects,
    diverRelations: diverRelations,
    lineSeries: lineSeries,
    features: features,
    chipPeaks: chipPeaks,
    bucketStep: bucketStep,
    bollN: bollN,
    donchianN: donchianN,
    maxKn: maxKn,
    regressK: regressK,
    barFeatures: barFeatures,
    mathConfig: mathConfig,
    knClock: knClock,
    displayTrackAt: displayTrackAt,
  );
  var signals = <SignalEvent>[
    ...evalCompiledCond(
      cond: ok.buy,
      side: TradeSide.buy,
      ruleId: 'ast_buy',
      ctx: ctx,
    ),
    ...evalCompiledCond(
      cond: ok.sell,
      side: TradeSide.sell,
      ruleId: 'ast_sell',
      ctx: ctx,
    ),
  ];
  if (minExecuteXExclusive != null) {
    final floor = minExecuteXExclusive;
    signals = signals.where((sig) {
      if (!sig.isTradable) return false;
      final plan = planFill(
        sig: sig,
        bars: bars,
        fillPriceMode: config.fillPriceMode,
      );
      return plan != null && plan.executeX > floor;
    }).toList();
  }
  final result = runMiniLoopFromSignals(
    signals: signals,
    bars: bars,
    quantity: config.quantity,
    initialCash: config.initialCapital,
    fillPriceMode: config.fillPriceMode,
    commission: config.commissionRate <= 0
        ? const ZeroCommission()
        : RateCommission(config.commissionRate),
    slippage: config.slippageAmount <= 0
        ? const ZeroSlippage()
        : AbsoluteSlippage(config.slippageAmount),
    computeRulePerf: computeRulePerf,
  );
  return BacktestRun(
    runId: id,
    engineVersion: kBacktestEngineVersion,
    startedAt: started,
    strategyConfig: config.copyWith(dataScope: scope),
    sourceRange: scope,
    context: runCtx,
    result: result,
  );
}
