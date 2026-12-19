// 构建中连线开口端点在「最新合并框」内取极值首现根专项套件（2026-12-16）。
//
// 适配本轮代码改动：
// 1. `linesFromStampedFrames` 末段开口虚线终点不再从最后分型极点扫到 asOf，
//    改为在最后盖章框之后最右一只合并框 `[x1, x2]`（含交界 K、截到 asOf）内
//    取开口方向极值首现根；底分型向上取最高价首现，顶分型向下取最低价首现；
// 2. 交界 K 恰为分型极点时跳过该根；最新框内除起点外无 K 时不画开口线且不回退旧扫价；
//    无更新框时仍保留旧扫价兜底；多只未盖章框固定取 `frames.last`；
// 3. 默认 002269 日线真实 painter 展示轨：步进 67/68/69 三步 K1 开口虚线端点均须
//    落在最新框内的 `67@1.14`（不再落回底分型自身框的 `57@1.22`）；
// 4. 起始点仍为最后盖章框极点（`5@1.54 -> 53@1.05` 实线保持），不改变顶点链。
import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/compute/level_unit_bar_view_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/k1_bar.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:chan_kline/widgets/kline_chart.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';
import '../robot_verify_paths.dart';

const String kOpenTipLatestFrame20261216SuiteId =
    'open_tip_latest_frame_20261216';

Future<RobotVerifyPhase> runOpenTipLatestFrameFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_open_tip_latest_frame',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/open_tip_latest_frame_20261216_test.dart',
      'test/k2_idx1_right_group_boundary_test.dart',
    ],
  );
}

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
  bool preFirst = false,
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
      beforeFirstStandardFx: preFirst,
    );

K1Bar _k1BarFromView(LevelUnitBarView v) => K1Bar(
      idx: v.bar.idx,
      dir: v.bar.dir,
      x1: v.bar.x1,
      x2: v.bar.x2,
      open: v.bar.open,
      high: v.bar.high,
      low: v.bar.low,
      close: v.bar.close,
      confirmX: v.bar.confirmX,
    );

List<Map<String, Object?>> _linesJson(List<DisplayBuildingLine> lines) => [
      for (final l in lines)
        {
          'beginIdx': l.begin.barIdx,
          'beginPrice': l.begin.price,
          'endIdx': l.end.barIdx,
          'endPrice': l.end.price,
          'solid': l.asSolid,
          'openTip': l.isOpenTip,
          'dir': l.dir,
        },
    ];

/// 阶段 2：本轮核心——默认 002269 日线真实展示轨 + 边界规则 + 源码接线。
Future<RobotVerifyPhase> runOpenTipLatestFrameInProcessPhase({
  required String klineRoot,
}) async {
  const phaseId = 'inprocess_open_tip_latest_frame';
  final checks = <Map<String, Object?>>[];

  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  // 1) 源码接线：linesFromStampedFrames 走新 helper；无更新框才走旧扫价兜底；
  //    主图 K0 / Kn 两处都传展示框并接多未盖章框调试日志；两处旧口径调用已注明待统一。
  var wiringOk = false;
  var wiringDetail = '';
  try {
    final computeSrc =
        File('$klineRoot/lib/compute/chart_view_compute.dart').readAsStringSync();
    final chartSrc =
        File('$klineRoot/lib/widgets/kline_chart.dart').readAsStringSync();
    final ratioSrc =
        File('$klineRoot/lib/compute/adjacent_ratio_compute.dart')
            .readAsStringSync();
    final linesIdx = computeSrc.indexOf('List<DisplayBuildingLine> linesFromStampedFrames(');
    final helperIdx = computeSrc.indexOf('LevelLineEndpoint? latestFrameOpenTipEndpoint(');
    final preFirstIdx =
        computeSrc.indexOf('List<DisplayBuildingLine> preFirstDynamicLines(');
    final body = (linesIdx >= 0 && preFirstIdx > linesIdx)
        ? computeSrc.substring(linesIdx, preFirstIdx)
        : '';
    final oldPreFirstRemoved =
        !computeSrc.contains('LevelLineEndpoint? preFirstStampedTipEndpoint(');
    wiringOk = linesIdx >= 0 &&
        helperIdx > linesIdx &&
        body.contains('latestFrameOpenTipEndpoint(') &&
        body.contains('lastStampedFrameIndex + 1 < frames.length') &&
        body.contains('buildingTailEndpoint(') &&
        body.contains('startPoleBarIdx: last.barIdx') &&
        oldPreFirstRemoved &&
        chartSrc.contains('_logOpenTipMultiUnstampedFrames(0, displayFrames)') &&
        chartSrc.contains('_logOpenTipMultiUnstampedFrames(level, pinFrames)') &&
        ratioSrc.contains('displayFrames: displayFrames') &&
        ratioSrc.contains('poleUnits: poleUnits') &&
        computeSrc.contains('displayFrames: displayFrames');
    wiringDetail = 'linesIdx=$linesIdx helperIdx=$helperIdx '
        'preFirstRemoved=$oldPreFirstRemoved '
        'k0Log=${chartSrc.contains('_logOpenTipMultiUnstampedFrames(0, displayFrames)')} '
        'knLog=${chartSrc.contains('_logOpenTipMultiUnstampedFrames(level, pinFrames)')}';
  } catch (e) {
    wiringDetail = '$e';
  }
  check('source_wiring_open_tip_latest_frame', wiringOk, {'detail': wiringDetail});

  // 2) 边界规则（合成数据）：镜像顶分型 / 交界 K 跳过 / 多未盖章框取最右 / 无更新框旧兜底。
  // 2a) 顶分型镜像：最新框 8..10 内最低价首现 idx9@6.0（旧口径会选分型框内 idx5@5.5）。
  {
    const highs = [8.0, 7.0, 8.0, 10.0, 9.0, 7.0, 7.5, 8.0, 7.5, 7.0, 7.2];
    const lows = [7.0, 5.0, 6.0, 7.0, 7.5, 5.5, 6.5, 6.4, 6.2, 6.0, 6.1];
    final bars = [
      for (var i = 0; i < highs.length; i++) _bar(i, highs[i], lows[i]),
    ];
    final frames = [
      _frame(x1: 0, x2: 2, high: 8.0, low: 5.0, fx: 'BOTTOM'),
      _frame(x1: 2, x2: 8, high: 10.0, low: 5.5, fx: 'TOP'),
      _frame(x1: 8, x2: 10, high: 7.5, low: 6.0, fx: 'UNKNOWN'),
    ];
    final lines = linesFromStampedFrames(bars: bars, asOf: 10, frames: frames);
    final tip = lines.length >= 2 ? lines[1] : null;
    final ok = lines.length == 2 &&
        tip != null &&
        tip.isOpenTip &&
        tip.dir == -1 &&
        tip.begin.barIdx == 3 &&
        tip.begin.price == 10.0 &&
        tip.end.barIdx == 9 &&
        tip.end.price == 6.0;
    check('top_mirror_latest_frame', ok, {'lines': _linesJson(lines)});
  }
  // 2b) 交界 K 恰为分型极点：跳过起点同根，取剩余 K 最高 7.0@5。
  {
    const highs = [8.0, 10.0, 8.0, 7.0, 7.5, 7.0, 6.5];
    const lows = [7.0, 8.0, 6.0, 5.5, 5.0, 6.0, 5.8];
    final bars = [
      for (var i = 0; i < highs.length; i++) _bar(i, highs[i], lows[i]),
    ];
    final frames = [
      _frame(x1: 0, x2: 2, high: 10.0, low: 7.0, fx: 'TOP'),
      _frame(x1: 2, x2: 4, high: 8.0, low: 5.0, fx: 'BOTTOM'),
      _frame(x1: 4, x2: 6, high: 7.5, low: 5.8, fx: 'UNKNOWN'),
    ];
    final lines = linesFromStampedFrames(bars: bars, asOf: 6, frames: frames);
    final tip = lines.length >= 2 ? lines[1] : null;
    final ok = lines.length == 2 &&
        tip != null &&
        tip.begin.barIdx == 4 &&
        tip.begin.price == 5.0 &&
        tip.end.barIdx == 5 &&
        tip.end.price == 7.0 &&
        tip.end.barIdx != tip.begin.barIdx;
    check('boundary_pole_skipped', ok, {'lines': _linesJson(lines)});
  }
  // 2c) 多只未盖章框：取最右一只 10..12 的最高价首现 idx11@7.5，不取中间框 8..10 的 9.0。
  {
    const highs = [
      8.0, 10.0, 8.5, 7.0, 6.0, 7.5, 7.0, 6.5, 6.5, 9.0, 7.0, 7.5, 7.2,
    ];
    const lows = [
      7.0, 8.0, 7.5, 5.0, 5.5, 6.0, 6.0, 5.8, 6.0, 6.2, 6.1, 6.0, 6.0,
    ];
    final bars = [
      for (var i = 0; i < highs.length; i++) _bar(i, highs[i], lows[i]),
    ];
    final frames = [
      _frame(x1: 0, x2: 2, high: 10.0, low: 7.0, fx: 'TOP'),
      _frame(x1: 2, x2: 8, high: 8.5, low: 5.0, fx: 'BOTTOM'),
      _frame(x1: 8, x2: 10, high: 9.0, low: 6.0, fx: 'UNKNOWN'),
      _frame(x1: 10, x2: 12, high: 7.5, low: 6.0, fx: 'UNKNOWN'),
    ];
    final lines = linesFromStampedFrames(bars: bars, asOf: 12, frames: frames);
    final tip = lines.length >= 2 ? lines[1] : null;
    final ok = lines.length == 2 &&
        tip != null &&
        tip.end.barIdx == 11 &&
        tip.end.price == 7.5;
    check('multiple_unstamped_rightmost', ok, {'lines': _linesJson(lines)});
  }
  // 2d) 最后盖章框就是最右框：保留旧扫价兜底（3@5 -> 5@7.5）。
  {
    const highs = [8.0, 10.0, 8.5, 7.0, 6.0, 7.5, 7.0, 6.5, 6.5, 7.0, 6.8];
    const lows = [7.0, 8.0, 7.5, 5.0, 5.5, 6.0, 6.0, 5.8, 6.0, 6.2, 6.1];
    final bars = [
      for (var i = 0; i < highs.length; i++) _bar(i, highs[i], lows[i]),
    ];
    final frames = [
      _frame(x1: 0, x2: 2, high: 10.0, low: 7.0, fx: 'TOP'),
      _frame(x1: 2, x2: 8, high: 8.5, low: 5.0, fx: 'BOTTOM'),
    ];
    final lines = linesFromStampedFrames(bars: bars, asOf: 10, frames: frames);
    final tip = lines.length >= 2 ? lines[1] : null;
    final ok = lines.length == 2 &&
        tip != null &&
        tip.isOpenTip &&
        tip.begin.barIdx == 3 &&
        tip.end.barIdx == 5 &&
        tip.end.price == 7.5;
    check('no_newer_frame_legacy_fallback', ok, {'lines': _linesJson(lines)});
  }

  // 3) 默认 002269 日线真实 painter 展示轨回归：步进 66/67/68/69。
  var dataCheckOk = false;
  var dataDetail = <String, Object?>{};
  final repo = RobotVerifyPaths.resolveRepoRoot(klineRoot: klineRoot) ?? '';
  if (repo.isEmpty) {
    dataDetail = {'error': 'no_repo_root'};
  } else {
    final path = '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}'
        '.kline_cache${Platform.pathSeparator}002269${Platform.pathSeparator}'
        '1d_20260901093000_20261216093000.csv';
    if (!File(path).existsSync()) {
      dataDetail = {'path': path, 'error': 'missing_default_002269_cache'};
    } else {
      try {
        final allBars = await KlineCacheStore.readBars(path);
        if (allBars == null || allBars.length < 70) {
          dataDetail = {'path': path, 'bars': allBars?.length ?? 0};
        } else {
          ChanBridge.instance.ensureInitialized();
          final stepDetails = <String, Object?>{};
          var stepsOk = true;

          Future<void> verifyStep(int step, int expectedFrameCount,
              int expectedLastX1, int expectedLastX2,
              String expectedLastFx) async {
            final prefix = allBars.sublist(0, step + 1);
            final bundle = ChanBridge.instance.buildKlineCombineBundle(
              prefix,
              truncationCheck: true,
              earlyDynamicUnit: true,
              preFirstHighHigh: true,
            );
            final display = debugComputeWindowDisplayForVerify(
              unitLevel: 0,
              bars: prefix,
              bundle: bundle,
              preFirstFractalMode: PreFirstFractalMode.highHigh,
              subWindow: true,
            );
            final views = display.views;
            final frames = display.frames;
            final last = frames.isEmpty ? null : frames.last;
            final poleUnits = <K1Bar>[for (final v in views) _k1BarFromView(v)];
            final lines = linesFromStampedFrames(
              bars: prefix,
              asOf: step,
              frames: frames,
              poleUnits: poleUnits,
              refineUnitEndpointToFirstBar: true,
            );
            final solid = lines.where((l) => !l.isOpenTip).toList();
            final opens = lines.where((l) => l.isOpenTip).toList();
            final framesOk = frames.length == expectedFrameCount &&
                last != null &&
                last.x1 == expectedLastX1 &&
                last.x2 == expectedLastX2 &&
                last.fx == expectedLastFx;
            var stepOk = framesOk &&
                (step == 66 ? lines.length == 1 : lines.length == 2);
            if (step == 66) {
              // 步进 66：只有首框盖章，最新框 11..66 内向下取最低 1.05@53；
              // 仍是 5@1.54 -> 53@1.05 开口虚线（不是 57@1.22）。
              stepOk = stepOk &&
                  solid.isEmpty &&
                  opens.length == 1 &&
                  opens.first.begin.barIdx == 5 &&
                  opens.first.begin.price == 1.54 &&
                  opens.first.end.barIdx == 53 &&
                  opens.first.end.price == 1.05;
            } else {
              // 步进 67/68/69：底分型框 11..66 盖章，最新框 66..67 / 66..68 / 66..69；
              // 实线 5@1.54 -> 53@1.05；开口虚线 53@1.05 -> 67@1.14（68 与 67 同高取首现 67）。
              stepOk = stepOk &&
                  solid.length == 1 &&
                  solid.first.begin.barIdx == 5 &&
                  solid.first.begin.price == 1.54 &&
                  solid.first.end.barIdx == 53 &&
                  solid.first.end.price == 1.05 &&
                  opens.length == 1 &&
                  opens.first.begin.barIdx == 53 &&
                  opens.first.begin.price == 1.05 &&
                  opens.first.end.barIdx == 67 &&
                  opens.first.end.price == 1.14 &&
                  opens.first.end.barIdx != 57;
            }
            if (!stepOk) stepsOk = false;
            stepDetails['step$step'] = {
              'ok': stepOk,
              'views': views.length,
              'frames': [
                for (final f in frames) '${f.x1}..${f.x2}:${f.fx}',
              ],
              'lines': _linesJson(lines),
            };
          }

          await verifyStep(66, 2, 11, 66, 'UNKNOWN');
          await verifyStep(67, 3, 66, 67, 'UNKNOWN');
          await verifyStep(68, 3, 66, 68, 'UNKNOWN');
          await verifyStep(69, 3, 66, 69, 'UNKNOWN');

          dataCheckOk = allBars.length == 70 && stepsOk;
          dataDetail = {
            'path': path,
            'bars': allBars.length,
            'steps': stepDetails,
          };
        }
      } catch (e) {
        dataCheckOk = false;
        dataDetail = {'path': path, 'error': '$e'};
      }
    }
  }
  check('default_002269_open_tip_real_data', dataCheckOk, dataDetail);

  final failed = <String>[
    for (final c in checks)
      if (c['ok'] != true) c['id'] as String,
  ];
  return RobotVerifyPhase(
    id: phaseId,
    ok: failed.isEmpty,
    details: {
      'checks': checks,
      'failed': failed,
    },
  );
}

Future<List<RobotVerifyPhase>> runOpenTipLatestFrame20261216Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runOpenTipLatestFrameFlutterTestPhase(klineRoot: klineRoot),
    await runOpenTipLatestFrameInProcessPhase(klineRoot: klineRoot),
  ];
}