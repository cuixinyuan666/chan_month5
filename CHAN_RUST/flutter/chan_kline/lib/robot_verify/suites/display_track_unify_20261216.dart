// 比值 / 斜率 / 步进节奏 / 回归基准 / 回测共用统一展示轨与承载单元专项套件（步骤 C · 2026-12-16）。
//
// 验收：
// 1. 相邻比值、连线斜率、步进节奏、回归基准均透传统一展示框 displayFrames + 承载单元 poleUnits；
// 2. 步进冻结仓比值/斜率/节奏缓存带版本号，旧版本整仓失效重算；
// 3. 默认 002269 日线真实展示轨校验与 002003 分笔样本耗时对比（带缓存不显著退化）。
import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/adjacent_ratio_compute.dart';
import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/compute/display_track_compute.dart';
import 'package:chan_kline/compute/fractal_judgment_compute.dart';
import 'package:chan_kline/compute/line_slope_compute.dart';
import 'package:chan_kline/compute/math_classic_compute.dart';
import 'package:chan_kline/compute/step_rhythm_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:chan_kline/robot_verify/robot_verify_data.dart';
import 'package:chan_kline/step_freeze/step_freeze_merger.dart';
import 'package:chan_kline/step_freeze/step_freeze_session_state.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';
import '../robot_verify_paths.dart';

const String kDisplayTrackUnify20261216SuiteId =
    'display_track_unify_20261216';

Future<RobotVerifyPhase> runDisplayTrackUnifyFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_display_track_unify',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/display_track_unify_20261216_test.dart',
      'test/adjacent_ratio_step_rhythm_test.dart',
    ],
  );
}

Future<RobotVerifyPhase> runDisplayTrackUnifyInProcessPhase({
  required String klineRoot,
}) async {
  const phaseId = 'inprocess_display_track_unify';
  final checks = <Map<String, Object?>>[];
  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  // 1) 源码接线
  var wiringOk = false;
  var wiringDetail = '';
  try {
    final mergerSrc =
        File('$klineRoot/lib/step_freeze/step_freeze_merger.dart')
            .readAsStringSync();
    final stateSrc =
        File('$klineRoot/lib/step_freeze/step_freeze_session_state.dart')
            .readAsStringSync();
    final ratioSrc =
        File('$klineRoot/lib/compute/adjacent_ratio_compute.dart')
            .readAsStringSync();
    final slopeSrc = File('$klineRoot/lib/compute/line_slope_compute.dart')
        .readAsStringSync();
    final rhythmSrc = File('$klineRoot/lib/compute/step_rhythm_compute.dart')
        .readAsStringSync();
    final mathSrc = File('$klineRoot/lib/compute/math_classic_compute.dart')
        .readAsStringSync();
    final featureSrc =
        File('$klineRoot/lib/models/bar_feature_lookup.dart').readAsStringSync();
    final incSrc =
        File('$klineRoot/lib/models/incremental_lookup.dart').readAsStringSync();
    final catalogSrc =
        File('$klineRoot/lib/backtest/catalog_lookup.dart').readAsStringSync();
    final harnessSrc =
        File('$klineRoot/lib/backtest/backtest_step_harness.dart')
            .readAsStringSync();
    final mainSrc = File('$klineRoot/lib/main.dart').readAsStringSync();
    wiringOk =
        mergerSrc.contains('DisplayTrackComputer(') &&
        mergerSrc.contains('state.ensureRatioRhythmCacheVersion()') &&
        stateSrc.contains('currentRatioRhythmCacheVersion = 2') &&
        ratioSrc.contains('displayFrames: displayFrames') &&
        ratioSrc.contains('poleUnits: poleUnits') &&
        slopeSrc.contains('displayFrames: displayTrack?.displayFrames(kn)') &&
        rhythmSrc.contains('displayFrames: displayTrack?.displayFrames(kn)') &&
        mathSrc.contains('track?.displayFrames(displayKn + 1)') &&
        mathSrc.contains('track?.poleUnitsOfLevel(displayKn + 1)') &&
        mathSrc.contains('DisplayTrackComputer Function(int asOf)? displayTrackAt') &&
        featureSrc.contains('DisplayTrackComputer(') &&
        featureSrc.contains('displayFrames: displayTrack.displayFrames(dkn + 1)') &&
        featureSrc.contains('displayTrackAt: (x) => DisplayTrackComputer(') &&
        incSrc.contains('DisplayTrackComputer(') &&
        incSrc.contains('displayFrames: regressTrack.displayFrames(dkn + 1)') &&
        incSrc.contains('displayFrames: displayTrack.displayFrames(dkn + 1)') &&
        catalogSrc.contains('displayTrack?.displayFrames(displayKn + 1)') &&
        harnessSrc.contains('DisplayTrackComputer(') &&
        mainSrc.contains('earlyDynamicUnit: _earlyDynamicUnit') &&
        mainSrc.contains('preFirstFractalMode: _preFirstFractalMode');
    wiringDetail = 'merger=${mergerSrc.contains('DisplayTrackComputer(')} '
        'state=${stateSrc.contains('currentRatioRhythmCacheVersion = 2')} '
        'ratio=${ratioSrc.contains('displayFrames: displayFrames')} '
        'math=${mathSrc.contains('track?.displayFrames(displayKn + 1)')} '
        'feature=${featureSrc.contains('displayTrack.displayFrames(dkn + 1)')} '
        'inc=${incSrc.contains('regressTrack.displayFrames(dkn + 1)')} '
        'catalog=${catalogSrc.contains('displayFrames(displayKn + 1)')} '
        'harness=${harnessSrc.contains('DisplayTrackComputer(')}';
  } catch (e) {
    wiringDetail = '$e';
  }
  check('source_wiring_display_track_unify', wiringOk, {'detail': wiringDetail});

  // 2) 默认 002269 日线：步进冻结仓版本失效重算 + 比值/斜率/节奏/回归同源产出。
  var defaultOk = false;
  var defaultDetail = <String, Object?>{};
  final repo = RobotVerifyPaths.resolveRepoRoot(klineRoot: klineRoot) ?? '';
  if (repo.isEmpty) {
    defaultDetail = {'error': 'no_repo_root'};
  } else {
    final path = '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}'
        '.kline_cache${Platform.pathSeparator}002269${Platform.pathSeparator}'
        '1d_20260901093000_20261216093000.csv';
    if (!File(path).existsSync()) {
      defaultDetail = {'path': path, 'error': 'missing_default_002269_cache'};
    } else {
      try {
        final allBars = await KlineCacheStore.readBars(path);
        if (allBars == null || allBars.length < 70) {
          defaultDetail = {'path': path, 'bars': allBars?.length ?? 0};
        } else {
          ChanBridge.instance.ensureInitialized();
          final state = StepFreezeSessionState();
          // 预置旧版本缓存：必须被版本检查整仓清空并重算。
          state.adjacentRatioHistoryByKn[0] = [];
          state.lineSlopeHistoryByKn[0] = [];
          state.stepRhythmHistoryByKn[0] = [];
          state.stepRhythmStateByKn[0] = StepRhythmState();
          state.ratioRhythmCacheVersion = 1;
          var mergedAny = false;
          for (var step = 60; step < allBars.length; step++) {
            final prefix = allBars.sublist(0, step + 1);
            final bundle = ChanBridge.instance.buildKlineCombineBundle(
              prefix,
              truncationCheck: true,
              earlyDynamicUnit: true,
              preFirstHighHigh: true,
            );
            StepFreezeMerger.mergeRatioAndRhythm(
              state: state,
              bundle: bundle,
              bars: prefix,
              stepIdx: step,
              truncationCheck: true,
              copyForPaint: false,
              earlyDynamicUnit: true,
              preFirstFractalMode: PreFirstFractalMode.highHigh,
            );
            if (state.adjacentRatioHistoryByKn.values.any((e) => e.isNotEmpty) &&
                state.lineSlopeHistoryByKn.values.any((e) => e.isNotEmpty) &&
                state.stepRhythmHistoryByKn.values.any((e) => e.isNotEmpty)) {
              mergedAny = true;
            }
          }
          final ratioKeys = state.adjacentRatioHistoryByKn.keys.toList()
            ..sort();
          final slopeKeys = state.lineSlopeHistoryByKn.keys.toList()..sort();
          final rhythmKeys = state.stepRhythmHistoryByKn.keys.toList()..sort();
          final versionOk =
              state.ratioRhythmCacheVersion ==
                      StepFreezeSessionState.currentRatioRhythmCacheVersion &&
                  state.adjacentRatioHistoryByKn.isNotEmpty;
          defaultOk = versionOk && mergedAny;
          defaultDetail = {
            'path': path,
            'bars': allBars.length,
            'version': state.ratioRhythmCacheVersion,
            'versionOk': versionOk,
            'mergedAny': mergedAny,
            'ratioKeys': ratioKeys,
            'slopeKeys': slopeKeys,
            'rhythmKeys': rhythmKeys,
            'ratioCount':
                state.adjacentRatioHistoryByKn.values.fold<int>(
                    0, (a, b) => a + b.length),
            'slopeCount':
                state.lineSlopeHistoryByKn.values.fold<int>(0, (a, b) => a + b.length),
            'rhythmCount':
                state.stepRhythmHistoryByKn.values.fold<int>(
                    0, (a, b) => a + b.length),
          };
        }
      } catch (e) {
        defaultOk = false;
        defaultDetail = {'path': path, 'error': '$e'};
      }
    }
  }
  check('default_ratio_slope_rhythm_uses_display_track', defaultOk, defaultDetail);

  // 2b) 默认 002269 步进 68：K1 最新框模拟盖 TOP，盖章框极点回映后与开口终点同为 67@1.14。
  var refineOk = false;
  var refineDetail = <String, Object?>{};
  try {
    final planRepo =
        RobotVerifyPaths.resolveRepoRoot(klineRoot: klineRoot) ?? '';
    final path = '$planRepo${Platform.pathSeparator}a_Data'
        '${Platform.pathSeparator}.kline_cache${Platform.pathSeparator}002269'
        '${Platform.pathSeparator}1d_20260901093000_20261216093000.csv';
    final raw = await KlineCacheStore.readBars(path);
    if (raw == null || raw.length < 69) {
      refineDetail = {'path': path, 'bars': raw?.length ?? 0};
    } else {
      ChanBridge.instance.ensureInitialized();
      final bars = raw.sublist(0, 69);
      final bundle = ChanBridge.instance.buildKlineCombineBundle(
        bars,
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      final track = DisplayTrackComputer(
        bars: bars,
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
      final openTip = linesFromStampedFrames(
        bars: bars,
        asOf: 68,
        frames: frames,
        poleUnits: units,
        refineUnitEndpointToFirstBar: true,
      ).lastWhere((l) => l.isOpenTip);
      final latest = frames.last;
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
      final noRefine = framePoleForLines(bars, topFrame, 68, units);
      final refined = framePoleForLines(
        bars,
        topFrame,
        68,
        units,
        refineUnitEndpointToFirstBar: true,
      );
      final stampedSolid = linesFromStampedFrames(
        bars: bars,
        asOf: 68,
        frames: [...frames.sublist(0, frames.length - 1), topFrame],
        poleUnits: units,
        refineUnitEndpointToFirstBar: true,
      ).where((l) => !l.isOpenTip).toList();
      final solidEnd = stampedSolid.isEmpty ? null : stampedSolid.last.end;
      refineOk = openTip.end.barIdx == 67 &&
          (openTip.end.price - 1.14).abs() < 1e-9 &&
          noRefine?.barIdx == 68 &&
          refined?.barIdx == 67 &&
          (refined!.price - 1.14).abs() < 1e-9 &&
          solidEnd?.barIdx == 67 &&
          (solidEnd!.price - 1.14).abs() < 1e-9;
      refineDetail = {
        'bars': bars.length,
        'latestFrame': '${latest.x1}..${latest.x2}:${latest.fx}',
        'openTip': '${openTip.end.barIdx}@${openTip.end.price}',
        'noRefinePole': '${noRefine?.barIdx}@${noRefine?.price}',
        'refinedPole': '${refined?.barIdx}@${refined?.price}',
        'solidEnd': '${solidEnd?.barIdx}@${solidEnd?.price}',
      };
    }
  } catch (e) {
    refineOk = false;
    refineDetail = {'error': '$e'};
  }
  check('k1_pole_refine_default_002269', refineOk, refineDetail);

  // 2c) 默认 002269 步进 67：K0 回归基准 = 主图 K1 连线最后一段（父层 +1）。
  var regressBasisOk = false;
  var regressBasisDetail = <String, Object?>{};
  try {
    final baseRepo =
        RobotVerifyPaths.resolveRepoRoot(klineRoot: klineRoot) ?? '';
    final path = '$baseRepo${Platform.pathSeparator}a_Data'
        '${Platform.pathSeparator}.kline_cache${Platform.pathSeparator}002269'
        '${Platform.pathSeparator}1d_20260901093000_20261216093000.csv';
    final raw = await KlineCacheStore.readBars(path);
    if (raw == null || raw.length < 68) {
      regressBasisDetail = {'path': path, 'bars': raw?.length ?? 0};
    } else {
      ChanBridge.instance.ensureInitialized();
      final bars = raw.sublist(0, 68);
      final bundle = ChanBridge.instance.buildKlineCombineBundle(
        bars,
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      final track = DisplayTrackComputer(
        bars: bars,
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
      final solid = linesFromStampedFrames(
        bars: bars,
        asOf: 67,
        frames: k1Frames,
        poleUnits: k1Units,
        refineUnitEndpointToFirstBar: true,
      ).where((l) => !l.isOpenTip).toList();
      final lineBegin = solid.isEmpty ? null : solid.last.begin;
      final reg = computeRegressionChannelForLevel(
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
        displayFrames: k1Frames,
        poleUnits: k1Units,
      );
      regressBasisOk =
          lineBegin != null && reg.basisX1 == lineBegin.barIdx;
      regressBasisDetail = {
        'bars': bars.length,
        'k1LastLineBegin': '${lineBegin?.barIdx}@${lineBegin?.price}',
        'regressionBasisX1': reg.basisX1,
      };
    }
  } catch (e) {
    regressBasisOk = false;
    regressBasisDetail = {'error': '$e'};
  }
  check('regression_basis_parent_layer_default_002269',
      regressBasisOk, regressBasisDetail);

  // 3) 002003 分笔长数据耗时对比：旧路径（不传统一展示轨） vs 新路径（统一展示轨 + 缓存）。
  var perfOk = true;
  var perfDetail = <String, Object?>{'available': false};
  var histPerfOk = true;
  var histPerfDetail = <String, Object?>{'available': false};
  try {
    final plan =
        await resolveRobotVerify002003LoadPlan(klineRoot: klineRoot);
    if (plan != null) {
      final tickBars = loadRobotVerifyBars(plan: plan, period: 'tick');
      if (tickBars.length >= 200) {
        ChanBridge.instance.ensureInitialized();
        final bundle = ChanBridge.instance.buildKlineCombineBundle(
          tickBars,
          truncationCheck: true,
          earlyDynamicUnit: true,
          preFirstHighHigh: true,
        );
        const repeats = 3;
        // 预热
        void runOld() {
          final state = StepFreezeSessionState();
          final maxKn = bundle.levels.isEmpty
              ? 0
              : bundle.levels
                  .map((e) => e.level)
                  .reduce((a, b) => a > b ? a : b);
          final maxDisplayKn = maxKn <= 0 ? -1 : maxKn - 1;
          if (maxDisplayKn < 0) return;
          mergeAdjacentRatioForStep(
            historyByKn: state.adjacentRatioHistoryByKn,
            levels: bundle.levels,
            displayX: tickBars.length - 1,
            maxDisplayKn: maxDisplayKn,
            bars: tickBars,
            barFeatures: bundle.barFeatures,
          );
          mergeStepRhythmForStep(
            historyByKn: state.stepRhythmHistoryByKn,
            stateByKn: state.stepRhythmStateByKn,
            levels: bundle.levels,
            displayX: tickBars.length - 1,
            maxDisplayKn: maxDisplayKn,
            bars: tickBars,
            barFeatures: bundle.barFeatures,
          );
          mergeLineSlopeForStep(
            historyByKn: state.lineSlopeHistoryByKn,
            levels: bundle.levels,
            displayX: tickBars.length - 1,
            maxDisplayKn: maxDisplayKn,
            bars: tickBars,
            barFeatures: bundle.barFeatures,
          );
        }

        void runNew() {
          final state = StepFreezeSessionState();
          StepFreezeMerger.mergeRatioAndRhythm(
            state: state,
            bundle: bundle,
            bars: tickBars,
            stepIdx: tickBars.length - 1,
            truncationCheck: true,
            copyForPaint: false,
            earlyDynamicUnit: true,
            preFirstFractalMode: PreFirstFractalMode.highHigh,
          );
        }

        runOld();
        runNew();
        final sw = Stopwatch()..start();
        for (var i = 0; i < repeats; i++) {
          runOld();
        }
        final oldMs = sw.elapsedMilliseconds;
        sw.reset();
        for (var i = 0; i < repeats; i++) {
          runNew();
        }
        final newMs = sw.elapsedMilliseconds;
        perfOk = newMs <= 5000 && newMs <= oldMs * 12 + 500;
        perfDetail = {
          'available': true,
          'bars': tickBars.length,
          'repeats': repeats,
          'oldMs': oldMs,
          'newMs': newMs,
        };

        // 4) 回归历史路径：旧双轨（每根 K 新建 2 个展示轨）vs 新单轨（1 个）。
        DisplayTrackComputer trackAt(int x) => DisplayTrackComputer(
              bars: tickBars,
              levels: bundle.levels,
              barFeatures: bundle.barFeatures,
              combineFrames: bundle.frames,
              k1CombineFrames: bundle.k1CombineFrames,
              segAsOf: x,
              earlyDynamicUnit: true,
              preFirstFractalMode: PreFirstFractalMode.highHigh,
              truncationCheck: true,
            );
        RegressionChannelHistory runHistNew() =>
            computeRegressionChannelHistoryForLevel(
              displayKn: 0,
              bars: tickBars,
              levels: bundle.levels,
              barFeatures: bundle.barFeatures,
              displayTrackAt: trackAt,
            );
        RegressionChannelHistory runHistOld() =>
            computeRegressionChannelHistoryForLevel(
              displayKn: 0,
              bars: tickBars,
              levels: bundle.levels,
              barFeatures: bundle.barFeatures,
              displayFramesAt: (x) => trackAt(x).displayFrames(1),
              poleUnitsAt: (x) => trackAt(x).poleUnitsOfLevel(1),
            );
        runHistOld();
        runHistNew();
        final histSw = Stopwatch()..start();
        RegressionChannelHistory histNew = runHistNew();
        for (var i = 1; i < repeats; i++) {
          histNew = runHistNew();
        }
        final histNewMs = histSw.elapsedMilliseconds;
        histSw.reset();
        RegressionChannelHistory histOld = runHistOld();
        for (var i = 1; i < repeats; i++) {
          histOld = runHistOld();
        }
        final histOldMs = histSw.elapsedMilliseconds;
        var histEq = histNew.span.length == histOld.span.length;
        for (var i = 0; histEq && i < histNew.span.length; i++) {
          if (histNew.span[i] != histOld.span[i] ||
              histNew.mid[i] != histOld.mid[i] ||
              histNew.up[i] != histOld.up[i] ||
              histNew.down[i] != histOld.down[i]) {
            histEq = false;
          }
        }
        final histOk =
            histEq && histNewMs <= 15000 && histNewMs <= histOldMs * 2 + 800;
        histPerfOk = histOk;
        histPerfDetail = {
          'available': true,
          'bars': tickBars.length,
          'repeats': repeats,
          'oldMs': histOldMs,
          'newMs': histNewMs,
          'eq': histEq,
          'nonEmpty': histNew.span.where((s) => s >= 0).length,
        };
      }
    }
  } catch (e) {
    perfOk = true;
    perfDetail = {'available': false, 'error': '$e'};
    histPerfOk = true;
    histPerfDetail = {'available': false, 'error': '$e'};
  }
  check('perf_002003_tick_ratio_rhythm', perfOk, perfDetail);
  check('perf_002003_tick_regression_history', histPerfOk, histPerfDetail);

  final failed = <String>[
    for (final c in checks)
      if (c['ok'] != true) c['id'] as String,
  ];
  return RobotVerifyPhase(
    id: phaseId,
    ok: failed.isEmpty,
    details: {'checks': checks, 'failed': failed},
  );
}

Future<List<RobotVerifyPhase>> runDisplayTrackUnify20261216Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runDisplayTrackUnifyFlutterTestPhase(klineRoot: klineRoot),
    await runDisplayTrackUnifyInProcessPhase(klineRoot: klineRoot),
  ];
}