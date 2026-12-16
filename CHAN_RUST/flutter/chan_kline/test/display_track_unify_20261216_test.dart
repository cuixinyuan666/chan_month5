import 'dart:io';

import 'package:chan_kline/backtest/backtest_run.dart';
import 'package:chan_kline/backtest/catalog_lookup.dart';
import 'package:chan_kline/backtest/condition_ast.dart';
import 'package:chan_kline/backtest/signal_event.dart';
import 'package:chan_kline/backtest/cross_eval.dart';
import 'package:chan_kline/backtest/strategy_config.dart';
import 'package:chan_kline/backtest/trade_operand.dart';
import 'package:chan_kline/backtest/trade_var_diagnose.dart';
import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/adjacent_ratio_compute.dart';
import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/compute/display_track_compute.dart';
import 'package:chan_kline/compute/fractal_judgment_compute.dart';
import 'package:chan_kline/compute/line_slope_compute.dart';
import 'package:chan_kline/compute/math_classic_compute.dart';
import 'package:chan_kline/compute/math_series_freeze_store.dart';
import 'package:chan_kline/compute/step_rhythm_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/bar_crosshair_feature.dart';
import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/incremental_lookup.dart';
import 'package:chan_kline/models/k1_bar.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:chan_kline/models/level_models.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:chan_kline/robot_verify/robot_verify_paths.dart';
import 'package:chan_kline/step_freeze/step_freeze_session_state.dart';
import 'package:flutter_test/flutter_test.dart';

KlineBar _bar(int idx, double high, double low) => KlineBar(
      idx: idx,
      timeMs: idx,
      timeText: 't$idx',
      open: low,
      high: high,
      low: low,
      close: high,
      volume: 1,
      amount: 1,
    );

KlineCombineFrame _frame({
  required int x1,
  required int x2,
  required double high,
  required double low,
  required String fx,
}) =>
    KlineCombineFrame(
      x1: x1,
      x2: x2,
      t1: 't$x1',
      t2: 't$x2',
      high: high,
      low: low,
      fx: fx,
      count: x2 - x1 + 1,
    );

K1Bar _unit({
  required int idx,
  required int x1,
  required int x2,
  required int dir,
  required double high,
  required double low,
}) =>
    K1Bar(
      idx: idx,
      dir: dir,
      x1: x1,
      x2: x2,
      open: dir > 0 ? low : high,
      high: high,
      low: low,
      close: dir > 0 ? high : low,
      confirmX: x2,
    );

void main() {
  group('display_track_unify', () {
    test('buildRatioChildren 透传 displayFrames + poleUnits（端点取承载单元）', () {
      final bars = [
        for (var i = 0; i <= 6; i++) _bar(i, 10.0 - i, 5.0 + i * 0.1),
      ];
      // K0 原始 K 的框内极值故意与承载单元端点不同，证明取的是单元口径。
      final frames = [
        _frame(x1: 0, x2: 2, high: 8.0, low: 5.0, fx: 'BOTTOM'),
        _frame(x1: 2, x2: 4, high: 10.0, low: 6.0, fx: 'TOP'),
      ];
      final units = [
        _unit(idx: 0, x1: 0, x2: 2, dir: 1, high: 8.0, low: 5.0),
        _unit(idx: 1, x1: 2, x2: 4, dir: -1, high: 10.0, low: 6.0),
      ];
      final levels = [LevelBundle(level: 0, segments: const [])];
      final children = buildRatioChildren(
        levels: levels,
        displayKn: 0,
        bars: bars,
        barFeatures: const <BarCrosshairFeature>[],
        displayX: 6,
        displayFrames: frames,
        poleUnits: units,
      );
      expect(children, isNotEmpty);
      final head = children.first;
      // 底分型框 low=5 由升单元 idx=0 的 x1=0 承载；顶分型框 high=10 由降单元 idx=1 的 x1=2 承载。
      expect(head.beginX, 0);
      expect(head.beginVal, 5.0);
      expect(head.endConfirmX, 2);
      expect(head.endVal, 10.0);
      // 斜率/节奏同入口：传入同一套框和单元时，斜率与子线首段一致。
      final slope = calcLineSlopeForStep(
        levels: levels,
        displayKn: 0,
        displayX: 6,
        bars: bars,
        displayFrames: frames,
        poleUnits: units,
      );
      expect(slope, isNotNull);
      final last = children.last;
      expect(slope!.dir, last.dir > 0 ? 'up' : 'down');
      expect(
        slope.slope,
        closeTo((last.endVal - last.beginVal) / (last.endConfirmX - last.beginX),
            1e-9),
      );
    });

    test('lastLevelLineSpanAtAsOf 与回归通道通过 DisplayTrackComputer 取父层框', () {
      final bars = [
        for (var i = 0; i <= 6; i++) _bar(i, 10.0 + i * 0.5, 5.0 + i * 0.5),
      ];
      final k0Frames = [
        _frame(x1: 0, x2: 6, high: 13.0, low: 5.0, fx: 'UNKNOWN'),
      ];
      final k1Frames = [
        _frame(x1: 0, x2: 2, high: 8.0, low: 5.0, fx: 'BOTTOM'),
        _frame(x1: 2, x2: 4, high: 10.0, low: 6.0, fx: 'TOP'),
        _frame(x1: 4, x2: 6, high: 9.0, low: 6.5, fx: 'UNKNOWN'),
      ];
      final units = [
        _unit(idx: 0, x1: 0, x2: 2, dir: 1, high: 8.0, low: 5.0),
        _unit(idx: 1, x1: 2, x2: 4, dir: -1, high: 10.0, low: 6.0),
        _unit(idx: 2, x1: 4, x2: 6, dir: 1, high: 9.0, low: 6.5),
      ];
      final levels = [LevelBundle(level: 1, segments: const [])];
      final track = DisplayTrackComputer(
        bars: bars,
        levels: levels,
        barFeatures: const <BarCrosshairFeature>[],
        combineFrames: k0Frames,
        k1CombineFrames: k1Frames,
        segAsOf: 6,
        earlyDynamicUnit: false,
      );
      final parentFrames = track.displayFrames(1);
      expect(parentFrames.length, 3);
      expect(track.displayFrames(0).single.fx, 'UNKNOWN');
      final span = lastLevelLineSpanAtAsOf(
        bars: bars,
        levels: levels,
        barFeatures: const <BarCrosshairFeature>[],
        level: 1,
        asOf: 6,
        displayFrames: parentFrames,
        poleUnits: units,
      );
      expect(span, isNotNull);
      expect(span!.x1, 0);
      expect(span.x2, 2);
      // 回归通道接父层 K1 框与承载单元（displayKn=0 → level=1）：能产出有限通道值。
      final reg = computeRegressionChannelForLevel(
        displayKn: 0,
        bars: bars,
        levels: levels,
        barFeatures: const <BarCrosshairFeature>[],
        k: 2.0,
        asOf: 6,
        displayFrames: parentFrames,
        poleUnits: units,
      );
      expect(reg.basisX1, 0);
      expect(reg.mid.where((v) => v != null), isNotEmpty);
      // 如果误传本层 K0 框，基准直接消失——确保本用例能抓住层号错位。
      final wrongLayer = computeRegressionChannelForLevel(
        displayKn: 0,
        bars: bars,
        levels: levels,
        barFeatures: const <BarCrosshairFeature>[],
        k: 2.0,
        asOf: 6,
        displayFrames: track.displayFrames(0),
        poleUnits: units,
      );
      expect(wrongLayer.basisX1, isNull);
    });

    test('冻结缓存版本不一致时整仓失效重算', () {
      final state = StepFreezeSessionState();
      state.adjacentRatioHistoryByKn[0] = [];
      state.lineSlopeHistoryByKn[0] = [];
      state.stepRhythmHistoryByKn[0] = [];
      state.stepRhythmStateByKn[0] = StepRhythmState();
      state.ratioRhythmCacheVersion = 0;
      state.ensureRatioRhythmCacheVersion();
      expect(state.adjacentRatioHistoryByKn, isEmpty);
      expect(state.lineSlopeHistoryByKn, isEmpty);
      expect(state.stepRhythmHistoryByKn, isEmpty);
      expect(state.stepRhythmStateByKn, isEmpty);
      expect(
        state.ratioRhythmCacheVersion,
        StepFreezeSessionState.currentRatioRhythmCacheVersion,
      );
      state.adjacentRatioHistoryByKn[0] = [];
      state.ensureRatioRhythmCacheVersion();
      expect(state.adjacentRatioHistoryByKn, isNotEmpty);
    });

    test('DisplayTrackComputer 同一步多层结果稳定（缓存同源）', () {
      final bars = [
        for (var i = 0; i <= 6; i++) _bar(i, 10.0 - i * 0.5, 5.0 + i * 0.5),
      ];
      final track = DisplayTrackComputer(
        bars: bars,
        levels: const [],
        barFeatures: const [],
        combineFrames: [
          _frame(x1: 0, x2: 6, high: 10.0, low: 5.0, fx: 'UNKNOWN'),
        ],
        k1CombineFrames: const [],
        segAsOf: 6,
      );
      final a = track.displayFrames(0);
      final b = track.displayFrames(0);
      expect(identical(a, b), isTrue);
      expect(a, isNotEmpty);
    });

    test('默认数据：K0 回归基准 = 主图 K1 连线最后一段（父层 +1）', () async {
      ChanBridge.instance.ensureInitialized();
      final repo = RobotVerifyPaths.resolveRepoRoot(
        klineRoot: Directory.current.path,
      );
      expect(repo, isNotNull);
      final path = '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}'
          '.kline_cache${Platform.pathSeparator}002269${Platform.pathSeparator}'
          '1d_20260901093000_20261216093000.csv';
      final bars = await KlineCacheStore.readBars(path);
      expect(bars, isNotNull);
      expect(bars!.length, 70);
      final prefix = bars.sublist(0, 68);
      final bundle = ChanBridge.instance.buildKlineCombineBundle(
        prefix,
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      final track = DisplayTrackComputer(
        bars: prefix,
        levels: bundle.levels,
        barFeatures: bundle.barFeatures,
        combineFrames: bundle.frames,
        k1CombineFrames: bundle.k1CombineFrames,
        segAsOf: 67,
        earlyDynamicUnit: true,
        preFirstFractalMode: PreFirstFractalMode.highHigh,
        truncationCheck: true,
      );
      final k1Frames = track.displayFrames(1);
      final k1Units = track.poleUnitsOfLevel(1);
      final k1Lines = linesFromStampedFrames(
        bars: prefix,
        asOf: 67,
        frames: k1Frames,
        poleUnits: k1Units,
        refineUnitEndpointToFirstBar: true,
      );
      final solid = k1Lines.where((l) => !l.isOpenTip).toList();
      expect(solid, isNotEmpty);
      final lastLine = solid.last;
      expect(lastLine.begin.barIdx, 5);
      expect(lastLine.begin.price, 1.54);
      expect(lastLine.end.barIdx, 53);
      expect(lastLine.end.price, 1.05);

      final reg = computeRegressionChannelForLevel(
        displayKn: 0,
        bars: prefix,
        levels: bundle.levels,
        barFeatures: bundle.barFeatures,
        liveJudgments: collectFractalJudgmentEvents(
          kn: 1,
          bars: prefix,
          levels: bundle.levels,
          barFeatures: bundle.barFeatures,
          asOf: 67,
          truncationCheck: true,
        ),
        k: 2.0,
        asOf: 67,
        displayFrames: k1Frames,
        poleUnits: k1Units,
      );
      expect(reg.basisX1, lastLine.begin.barIdx);
      expect(reg.mid[lastLine.begin.barIdx], isNotNull);
      // 误传本层 K0 框：基准不是这条 K1 连线，证明测试能抓住层号错位。
      final wrong = computeRegressionChannelForLevel(
        displayKn: 0,
        bars: prefix,
        levels: bundle.levels,
        barFeatures: bundle.barFeatures,
        k: 2.0,
        asOf: 67,
        displayFrames: track.displayFrames(0),
        poleUnits: track.poleUnitsOfLevel(0),
      );
      expect(wrong.basisX1, isNot(lastLine.begin.barIdx));
    });

    test('回归历史：单轨回调与旧双轨回调结果完全一致', () async {
      ChanBridge.instance.ensureInitialized();
      final repo = RobotVerifyPaths.resolveRepoRoot(
        klineRoot: Directory.current.path,
      );
      expect(repo, isNotNull);
      final path = '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}'
          '.kline_cache${Platform.pathSeparator}002269${Platform.pathSeparator}'
          '1d_20260901093000_20261216093000.csv';
      final bars = await KlineCacheStore.readBars(path);
      expect(bars, isNotNull);
      final bundle = ChanBridge.instance.buildKlineCombineBundle(
        bars!,
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      DisplayTrackComputer trackAt(int x) => DisplayTrackComputer(
            bars: bars,
            levels: bundle.levels,
            barFeatures: bundle.barFeatures,
            combineFrames: bundle.frames,
            k1CombineFrames: bundle.k1CombineFrames,
            segAsOf: x,
            earlyDynamicUnit: true,
            preFirstFractalMode: PreFirstFractalMode.highHigh,
            truncationCheck: true,
          );
      List<FractalJudgmentEvent> judgmentsAt(int x) => collectFractalJudgmentEvents(
            kn: 1,
            bars: bars,
            levels: bundle.levels,
            barFeatures: bundle.barFeatures,
            asOf: x,
            truncationCheck: true,
          );
      final mergedHist = computeRegressionChannelHistoryForLevel(
        displayKn: 0,
        bars: bars,
        levels: bundle.levels,
        barFeatures: bundle.barFeatures,
        judgmentsAt: judgmentsAt,
        displayTrackAt: trackAt,
      );
      final legacyHist = computeRegressionChannelHistoryForLevel(
        displayKn: 0,
        bars: bars,
        levels: bundle.levels,
        barFeatures: bundle.barFeatures,
        judgmentsAt: judgmentsAt,
        parentDisplayFramesAt: (x) => trackAt(x).displayFrames(1),
        parentPoleUnitsAt: (x) => trackAt(x).poleUnitsOfLevel(1),
      );
      expect(mergedHist.mid, legacyHist.mid);
      expect(mergedHist.up, legacyHist.up);
      expect(mergedHist.down, legacyHist.down);
      expect(mergedHist.span, legacyHist.span);
      expect(mergedHist.span.where((s) => s >= 0), isNotEmpty);
    });

    test('默认数据：K1 最新框盖章前后极点同为 67@1.14（盖章框极点回映）', () async {
      ChanBridge.instance.ensureInitialized();
      final repo = RobotVerifyPaths.resolveRepoRoot(
        klineRoot: Directory.current.path,
      );
      expect(repo, isNotNull);
      final path = '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}'
          '.kline_cache${Platform.pathSeparator}002269${Platform.pathSeparator}'
          '1d_20260901093000_20261216093000.csv';
      final bars = await KlineCacheStore.readBars(path);
      expect(bars, isNotNull);
      final prefix = bars!.sublist(0, 69);
      final bundle = ChanBridge.instance.buildKlineCombineBundle(
        prefix,
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      final track = DisplayTrackComputer(
        bars: prefix,
        levels: bundle.levels,
        barFeatures: bundle.barFeatures,
        combineFrames: bundle.frames,
        k1CombineFrames: bundle.k1CombineFrames,
        segAsOf: 68,
        earlyDynamicUnit: true,
        preFirstFractalMode: PreFirstFractalMode.highHigh,
        truncationCheck: true,
      );
      final frames = track.displayFrames(1);
      final units = track.poleUnitsOfLevel(1);
      final openLines = linesFromStampedFrames(
        bars: prefix,
        asOf: 68,
        frames: frames,
        poleUnits: units,
        refineUnitEndpointToFirstBar: true,
      );
      final openTip = openLines.lastWhere((l) => l.isOpenTip);
      expect(openTip.end.barIdx, 67);
      expect(openTip.end.price, 1.14);

      // 默认样本到步进 68 为止最新框仍未盖章（66..68 UNKNOWN）；
      // 把这只框模拟盖成 TOP，验证转实线那一刻顶点仍是 67，不跳到 68。
      final latest = frames.last;
      expect(latest.fx, 'UNKNOWN');
      expect(latest.x1, 66);
      expect(latest.x2, 68);
      final topFrame = KlineCombineFrame(
        x1: latest.x1,
        x2: latest.x2,
        t1: latest.t1,
        t2: latest.t2,
        high: latest.high,
        low: latest.low,
        fx: 'TOP',
        count: latest.count,
        endAtLeftHalf: latest.endAtLeftHalf,
        startAtRightHalf: latest.startAtRightHalf,
        beforeFirstStandardFx: latest.beforeFirstStandardFx,
        firstBoxWasSingle: latest.firstBoxWasSingle,
      );
      final noRefine = framePoleForLines(prefix, topFrame, 68, units);
      expect(noRefine!.barIdx, 68, reason: '不回映时单元端点落在 x2=68');
      final refined = framePoleForLines(
        prefix,
        topFrame,
        68,
        units,
        refineUnitEndpointToFirstBar: true,
      );
      expect(refined!.barIdx, 67, reason: '同价首现 K0 是 67');
      expect(refined.price, 1.14);
      final stampedFrames = [
        ...frames.sublist(0, frames.length - 1),
        topFrame,
      ];
      final stampedLines = linesFromStampedFrames(
        bars: prefix,
        asOf: 68,
        frames: stampedFrames,
        poleUnits: units,
        refineUnitEndpointToFirstBar: true,
      );
      final solid = stampedLines.where((l) => !l.isOpenTip).toList();
      expect(solid, isNotEmpty);
      expect(solid.last.end.barIdx, 67);
      expect(solid.last.end.price, 1.14);
      final poleIdx = stampedFramePoleIdx(
        bars: prefix,
        frames: stampedFrames,
        asOf: 68,
        poleUnits: units,
        refineUnitEndpointToFirstBar: true,
      );
      expect(poleIdx.contains(67), isTrue);
    });

    test('默认数据：回测/十字/增量/诊断同源，回归基准为 (5, 53)', () async {
      ChanBridge.instance.ensureInitialized();
      final repo = RobotVerifyPaths.resolveRepoRoot(
        klineRoot: Directory.current.path,
      );
      expect(repo, isNotNull);
      final path = '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}'
          '.kline_cache${Platform.pathSeparator}002269${Platform.pathSeparator}'
          '1d_20260901093000_20261216093000.csv';
      final all = await KlineCacheStore.readBars(path);
      expect(all, isNotNull);
      final bars = all!.sublist(0, 68);
      final bundle = ChanBridge.instance.buildKlineCombineBundle(
        bars,
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      DisplayTrackComputer trackAt(int x) => DisplayTrackComputer(
            bars: bars,
            levels: bundle.levels,
            barFeatures: bundle.barFeatures,
            combineFrames: bundle.frames,
            k1CombineFrames: bundle.k1CombineFrames,
            segAsOf: x,
            earlyDynamicUnit: true,
            preFirstFractalMode: PreFirstFractalMode.highHigh,
            truncationCheck: true,
          );
      final subs = buildSubIndicatorCatalog(
        chartMaxKn(levels: bundle.levels, k0Lines: bundle.k0Lines),
        truncationCheck: true,
      ).toSet();
      final track67 = trackAt(67);

      // 1) 十字查询：父层回归基准段必须是 K1 连线最后一段 (5, 53)。
      final span = lastLevelLineSpanAtAsOf(
        bars: bars,
        levels: bundle.levels,
        barFeatures: bundle.barFeatures,
        level: 1,
        asOf: 67,
        displayFrames: track67.displayFrames(1),
        poleUnits: track67.poleUnitsOfLevel(1),
      );
      expect(span, isNotNull);
      expect(span!.x1, 5);
      expect(span.x2, 53);
      final k1Lines = linesFromStampedFrames(
        bars: bars,
        asOf: 67,
        frames: track67.displayFrames(1),
        poleUnits: track67.poleUnitsOfLevel(1),
        refineUnitEndpointToFirstBar: true,
      );
      final solid = k1Lines.where((l) => !l.isOpenTip).toList();
      expect(solid, isNotEmpty);
      expect(solid.last.begin.barIdx, 5);
      expect(solid.last.end.barIdx, 53);

      final cross = lookupTradeNumeric(
        variableId: 'MAIN.K0.REGRESS.MID',
        asOf: 67,
        bars: bars,
        levels: bundle.levels,
        barFeatures: bundle.barFeatures,
        displayTrack: track67,
      );
      expect(cross.isAvailable, isTrue);
      final v67 = cross.value!;
      final features = BarFeatureLookup.build(
        bars: bars,
        combineFrames: bundle.frames,
        k0Confirms: bundle.k0Confirms,
        barFeatures: bundle.barFeatures,
        k0Lines: bundle.k0Lines,
        k1Analysis: bundle.k1Analysis,
        levels: bundle.levels,
        k1CombineFrames: bundle.k1CombineFrames,
        subIndicators: subs,
        asOf: 67,
        zsK0Frames: bundle.zsK0Frames,
      );
      expect(features.at(67)?['sub']?['regress_span_0'], 5);
      expect(
        features.at(67)?['sub']?['regress_mid_0'] as double?,
        closeTo(v67, 1e-9),
      );

      // 2) 变量诊断（readEvalClockSeries / lookupTradeNumeric 调用方）同值。
      final diag = diagnoseTradeVariable(
        variableId: 'MAIN.K0.REGRESS.MID',
        asOf: 67,
        bars: bars,
        levels: bundle.levels,
        displayTrackAt: trackAt,
      );
      expect(diag.plotValue.value, closeTo(v67, 1e-9));
      expect(diag.evalPoint, isNotNull);
      expect(diag.evalPoint!.value, closeTo(v67, 1e-9));

      // 3) 增量查询：逐根 applyStep 到 67，与十字槽位同值。
      final inc = IncrementalBarFeatureLookup();
      inc.configurePreFirstFractal(
        mode: PreFirstFractalMode.highHigh,
        subWindow: false,
        earlyDynamicUnit: true,
      );
      const seedN = 64;
      final seedBars = bars.sublist(0, seedN);
      final seedBundle = ChanBridge.instance.buildKlineCombineBundle(
        seedBars,
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      inc.seedFromFull(
        bars: seedBars,
        bundle: seedBundle,
        subIndicators: subs,
        truncationCheck: true,
      );
      for (var n = seedN + 1; n <= bars.length; n++) {
        final vis = bars.sublist(0, n);
        final b = n == bars.length
            ? bundle
            : ChanBridge.instance.buildKlineCombineBundle(
                vis,
                truncationCheck: true,
                earlyDynamicUnit: true,
                preFirstHighHigh: true,
              );
        inc.applyStep(
          bars: vis,
          bundle: b,
          subIndicators: subs,
          truncationCheck: true,
        );
      }
      expect(inc.byIdx[67]?['sub']?['regress_span_0'], 5);
      expect(
        inc.byIdx[67]?['sub']?['regress_mid_0'] as double?,
        closeTo(v67, 1e-9),
      );

      // 4) 回测：真实入口 executeStrategyBacktest 在 67 报出的 regress_mid_0 与十字一致。
      final prev = lookupTradeNumeric(
        variableId: 'MAIN.K0.REGRESS.MID',
        asOf: 66,
        bars: bars,
        levels: bundle.levels,
        barFeatures: bundle.barFeatures,
        displayTrack: trackAt(66),
      );
      expect(prev.isAvailable, isTrue);
      final v66 = prev.value!;
      expect((v66 - v67).abs() > 1e-12, isTrue);
      final threshold = (v66 + v67) / 2;
      final buyOp = v67 > v66 ? TradeBinaryOp.gt : TradeBinaryOp.lt;
      final run = executeStrategyBacktest(
        config: StrategyConfig(
          buyAst: TradeCmpAst(
            left: TradeVarRef('MAIN.K0.REGRESS.MID'),
            right: TradeConstRef(threshold),
            op: buyOp,
          ),
          sellAst: const TradeCmpAst(
            left: TradeVarRef('RAW.K0.CLOSE'),
            right: TradeConstRef(1e12),
            op: TradeBinaryOp.gt,
          ),
        ),
        scope: BacktestDataScope(
          code: '002269',
          period: '1d',
          barCount: bars.length,
          asOfX: 67,
          beginText: '',
          endText: '',
        ),
        bars: bars,
        levels: bundle.levels,
        mathFreeze: MathSeriesFreezeStore(),
        barFeatures: bundle.barFeatures,
        displayTrackAt: trackAt,
        computeRulePerf: false,
      );
      expect(run.error, isNull);
      final sigs = run.result!.signals
          .where((s) => s.side == TradeSide.buy && s.availableAt == 67)
          .toList();
      expect(sigs, isNotEmpty);
      expect(sigs.first.leftValue, closeTo(v67, 1e-9));

      // 5) 穿越求值（evalCross 两处 readEvalClockSeries 调用）同样透传展示轨。
      var crossRes = evalCross(
        leftId: 'MAIN.K0.REGRESS.MID',
        rightId: 'RAW.K0.CLOSE',
        op: TradeBinaryOp.crossAbove,
        asOf: 67,
        bars: bars,
        levels: bundle.levels,
        barFeatures: bundle.barFeatures,
        displayTrackAt: trackAt,
      );
      if (crossRes is! CrossEvalOk || crossRes.events.isEmpty) {
        crossRes = evalCross(
          leftId: 'MAIN.K0.REGRESS.MID',
          rightId: 'RAW.K0.CLOSE',
          op: TradeBinaryOp.crossBelow,
          asOf: 67,
          bars: bars,
          levels: bundle.levels,
          barFeatures: bundle.barFeatures,
          displayTrackAt: trackAt,
        );
      }
      expect(crossRes, isA<CrossEvalOk>());
      final crossEvents = (crossRes as CrossEvalOk).events;
      expect(crossEvents, isNotEmpty);
      final chk = crossEvents.last;
      final lk = lookupTradeNumeric(
        variableId: 'MAIN.K0.REGRESS.MID',
        asOf: chk.availableAt,
        bars: bars,
        levels: bundle.levels,
        barFeatures: bundle.barFeatures,
        displayTrack: trackAt(chk.availableAt),
      );
      expect(chk.leftValue, closeTo(lk.value!, 1e-9));

      // 6) 反向对照：故意把本层 K0 自己的框当父层框传入，基准不再 (5, 53)。
      final wrong = computeRegressionChannelForLevel(
        displayKn: 0,
        bars: bars,
        levels: bundle.levels,
        barFeatures: bundle.barFeatures,
        liveJudgments: collectFractalJudgmentEvents(
          kn: 1,
          bars: bars,
          levels: bundle.levels,
          barFeatures: bundle.barFeatures,
          asOf: 67,
          truncationCheck: true,
        ),
        k: 2.0,
        asOf: 67,
        displayFrames: track67.displayFrames(0),
        poleUnits: track67.poleUnitsOfLevel(0),
      );
      expect(wrong.basisX1, isNot(5));
    });
  });
}
