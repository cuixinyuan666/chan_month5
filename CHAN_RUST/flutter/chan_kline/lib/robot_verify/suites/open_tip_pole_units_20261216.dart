// 构建中连线开口端点按承载单元取价 + 同根极点去重边界专项套件（2026-12-16 步骤 B）。
//
// 适配本轮改动：
// 1. 相邻盖章框极点落在同一根交界 K 时，不产生重复顶点但仍推进最后盖章框索引/分型/起点端点；
// 2. 更新框必须是未盖章框：最右框已盖章时不再把它当开口承接框；
// 3. 末段开口终点优先取最新框内承载单元端点（升单元高 x2/低 x1，降单元相反；
//    完整落入优先，其次左端在框内；有单元但仅起点同根返回 null 不退回 K0）；
// 4. 默认 002269 日线 K1 仍为 53@1.05 -> 67@1.14；K2+ 开口终点落在单元端点上且不来回跳。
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

const String kOpenTipPoleUnits20261216SuiteId =
    'open_tip_pole_units_20261216';

Future<RobotVerifyPhase> runOpenTipPoleUnitsFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_open_tip_pole_units',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/open_tip_pole_units_20261216_test.dart',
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

Future<RobotVerifyPhase> runOpenTipPoleUnitsInProcessPhase({
  required String klineRoot,
}) async {
  const phaseId = 'inprocess_open_tip_pole_units';
  final checks = <Map<String, Object?>>[];

  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  // 1) 源码接线
  var wiringOk = false;
  var wiringDetail = '';
  try {
    final computeSrc =
        File('$klineRoot/lib/compute/chart_view_compute.dart').readAsStringSync();
    final linesIdx =
        computeSrc.indexOf('List<DisplayBuildingLine> linesFromStampedFrames(');
    final preFirstIdx =
        computeSrc.indexOf('List<DisplayBuildingLine> preFirstDynamicLines(');
    final body = (linesIdx >= 0 && preFirstIdx > linesIdx)
        ? computeSrc.substring(linesIdx, preFirstIdx)
        : '';
    wiringOk = body.contains('poles[poles.length - 1] = ep;') &&
        body.contains('fxs[fxs.length - 1] = f.fx;') &&
        body.contains('lastStampedFrameIndex = fi;') &&
        body.contains("latest.fx == 'TOP' || latest.fx == 'BOTTOM'") &&
        body.contains('poleUnits: poleUnits') &&
        computeSrc.contains('LevelLineEndpoint? _openTipEndpointFromUnit(') &&
        computeSrc.contains('bool _openTipEndpointBetter(') &&
        computeSrc.contains('refineUnitEndpointToFirstBar');
    wiringDetail = 'linesIdx=$linesIdx bodyLen=${body.length}';
  } catch (e) {
    wiringDetail = '$e';
  }
  check('source_wiring_pole_units', wiringOk, {'detail': wiringDetail});

  // 2) 同根极点：TOP/BOTTOM 共用交界 K4，后面还有未盖章框 5..7。
  //    必须推进到 BOTTOM（方向向上），起点 4@5.0，开口终点在最新框 [5,7]
  //    （含交界 K5、截到 asOf）取最高价首现根 → 5@8.0（K5 最高 8.0）。
  {
    const highs = [9.0, 8.0, 9.0, 8.5, 10.0, 8.0, 7.0, 7.5];
    const lows = [8.0, 7.0, 8.0, 7.5, 5.0, 6.0, 6.5, 6.8];
    final bars = [
      for (var i = 0; i < highs.length; i++) _bar(i, highs[i], lows[i]),
    ];
    final frames = [
      _frame(x1: 0, x2: 2, high: 9.0, low: 7.0, fx: 'BOTTOM'),
      _frame(x1: 2, x2: 4, high: 10.0, low: 7.5, fx: 'TOP'),
      _frame(x1: 4, x2: 5, high: 10.0, low: 5.0, fx: 'BOTTOM'),
      _frame(x1: 5, x2: 7, high: 7.5, low: 6.0, fx: 'UNKNOWN'),
    ];
    final lines = linesFromStampedFrames(bars: bars, asOf: 7, frames: frames);
    final solid = lines.where((l) => !l.isOpenTip).toList();
    final opens = lines.where((l) => l.isOpenTip).toList();
    final ok = lines.length == 2 &&
        solid.length == 1 &&
        solid.first.begin.barIdx == 1 &&
        solid.first.begin.price == 7.0 &&
        solid.first.end.barIdx == 4 &&
        solid.first.end.price == 5.0 &&
        opens.length == 1 &&
        opens.first.dir == 1 &&
        opens.first.begin.barIdx == 4 &&
        opens.first.begin.price == 5.0 &&
        opens.first.end.barIdx == 5 &&
        opens.first.end.price == 8.0;
    check('same_bar_pole_advances_identity_and_dir', ok, {
      'lines': _linesJson(lines),
    });
  }

  // 3) 最右框已盖章：不当作更新框；latestFrameOpenTipEndpoint 直接返回 null。
  {
    const highs = [9.0, 8.0, 9.0, 8.5, 10.0, 8.0];
    const lows = [8.0, 7.0, 8.0, 7.5, 5.0, 6.0];
    final bars = [
      for (var i = 0; i < highs.length; i++) _bar(i, highs[i], lows[i]),
    ];
    final frames = [
      _frame(x1: 0, x2: 2, high: 9.0, low: 7.0, fx: 'BOTTOM'),
      _frame(x1: 2, x2: 5, high: 10.0, low: 5.0, fx: 'TOP'),
    ];
    final tip = latestFrameOpenTipEndpoint(
      bars: bars,
      frames: frames,
      lastStampedFrameIndex: 1,
      openDir: 1,
      asOf: 5,
      startPoleBarIdx: 4,
      poleUnits: const [],
    );
    final ok = tip == null;
    check('latest_stamped_not_update_frame', ok, {'tip': tip?.barIdx});
  }

  // 4) 默认 002269 日线真实展示轨：K1 仍 67@1.14；K2+ 终点落在单元端点且不来回跳。
  var dataOk = false;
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
          // 4a) 步进 67/68/69 K1 开口端点必须均为 53@1.05 -> 67@1.14
          //     （68 与 67 同高取先现根，不能漂到 68）。
          var k1Ok = true;
          final k1Details = <Map<String, Object?>>[];
          for (final step in [67, 68, 69]) {
            final prefix = allBars.sublist(0, step + 1);
            final bundle = ChanBridge.instance.buildKlineCombineBundle(
              prefix,
              truncationCheck: true,
              earlyDynamicUnit: true,
              preFirstHighHigh: true,
            );
            final d = debugComputeWindowDisplayForVerify(
              unitLevel: 0,
              bars: prefix,
              bundle: bundle,
              preFirstFractalMode: PreFirstFractalMode.highHigh,
              subWindow: true,
            );
            final units = [for (final v in d.views) _k1BarFromView(v)];
            final lines = linesFromStampedFrames(
              bars: prefix,
              asOf: step,
              frames: d.frames,
              poleUnits: units,
              refineUnitEndpointToFirstBar: true,
            );
            final solid = lines.where((l) => !l.isOpenTip).toList();
            final open = lines.where((l) => l.isOpenTip).toList();
            final ok = solid.length == 1 &&
                solid.first.begin.barIdx == 5 &&
                solid.first.begin.price == 1.54 &&
                solid.first.end.barIdx == 53 &&
                solid.first.end.price == 1.05 &&
                open.length == 1 &&
                open.first.begin.barIdx == 53 &&
                open.first.begin.price == 1.05 &&
                open.first.end.barIdx == 67 &&
                open.first.end.price == 1.14;
            if (!ok) k1Ok = false;
            k1Details.add({
              'step': step,
              'frames': [for (final f in d.frames) '${f.x1}..${f.x2}:${f.fx}'],
              'lines': _linesJson(lines),
            });
          }
          check('default_k1_keeps_67_at_1_14', k1Ok, {'steps': k1Details});

          // 4b) K2+（unitLevel 1..3）逐步检查：开口终点若走单元口径必落在单元端点；
          //     相邻步框架未变且新根未创新极值时，终点不得来回跳。
          var stepsOk = true;
          final bad = <String>[];
          final prevEnd = <int,
              ({int idx, double price, int frameX1, int frameX2, int beginIdx})>{};
          for (var step = 30; step < allBars.length; step++) {
            final prefix = allBars.sublist(0, step + 1);
            final bundle = ChanBridge.instance.buildKlineCombineBundle(
              prefix,
              truncationCheck: true,
              earlyDynamicUnit: true,
              preFirstHighHigh: true,
            );
            for (var unitLevel = 1; unitLevel <= 3; unitLevel++) {
              final d = debugComputeWindowDisplayForVerify(
                unitLevel: unitLevel,
                bars: prefix,
                bundle: bundle,
                preFirstFractalMode: PreFirstFractalMode.highHigh,
                subWindow: true,
              );
              if (d.frames.isEmpty) continue;
              final units = [for (final v in d.views) _k1BarFromView(v)];
              final lines = linesFromStampedFrames(
                bars: prefix,
                asOf: step,
                frames: d.frames,
                poleUnits: units,
              );
              final opens = lines.where((l) => l.isOpenTip).toList();
              if (opens.isNotEmpty) {
                final tip = opens.last;
                final lastFrame = d.frames.last;
                final x1 = lastFrame.x1 < 0 ? 0 : lastFrame.x1;
                final x2 = lastFrame.x2 >= prefix.length
                    ? prefix.length - 1
                    : lastFrame.x2;
                final lo = x1 > x2 ? x2 : x1;
                final hi = x1 > x2 ? x1 : x2;
                final cand = units.where((u) {
                  final complete = u.x1 >= lo && u.x2 <= hi;
                  final leftInside = u.x1 >= lo && u.x1 <= hi;
                  return complete || leftInside;
                }).toList();
                final complete =
                    cand.where((u) => u.x1 >= lo && u.x2 <= hi).toList();
                final useUnits = complete.isNotEmpty ? complete : cand;
                if (useUnits.isNotEmpty) {
                  final endpointBars = <int>{};
                  for (final u in useUnits) {
                    if (u.x1 == u.x2) {
                      endpointBars.add(u.x1);
                    } else {
                      endpointBars.addAll([u.x1, u.x2]);
                    }
                  }
                  if (!endpointBars.contains(tip.end.barIdx)) {
                    stepsOk = false;
                    bad.add('step$step L$unitLevel end=${tip.end.barIdx} '
                        'not in units $endpointBars');
                  }
                }
                final prev = prevEnd[unitLevel];
                if (prev != null &&
                    lastFrame.x1 == prev.frameX1 &&
                    lastFrame.x2 == prev.frameX2 + 1 &&
                    tip.begin.barIdx == prev.beginIdx) {
                  // 框架只向右延伸一根：若新根未比旧终点更极端，终点应保持。
                  final nb = prefix.last;
                  final wantHigh = opens.last.dir > 0;
                  final moreExtreme =
                      wantHigh ? nb.high > prev.price : nb.low < prev.price;
                  if (!moreExtreme && tip.end.barIdx != prev.idx) {
                    stepsOk = false;
                    bad.add('step$step L$unitLevel jump ${prev.idx}->'
                        '${tip.end.barIdx}');
                  }
                }
                prevEnd[unitLevel] = (
                  idx: tip.end.barIdx,
                  price: tip.end.price,
                  frameX1: lastFrame.x1,
                  frameX2: lastFrame.x2,
                  beginIdx: tip.begin.barIdx,
                );
              }
            }
          }
          dataOk = k1Ok && stepsOk;
          dataDetail = {
            'path': path,
            'bars': allBars.length,
            'k1Ok': k1Ok,
            'stepsOk': stepsOk,
            'bad': bad,
          };
        }
      } catch (e) {
        dataOk = false;
        dataDetail = {'path': path, 'error': '$e'};
      }
    }
  }
  check('default_k2_plus_units_and_no_jump', dataOk, dataDetail);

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

Future<List<RobotVerifyPhase>> runOpenTipPoleUnits20261216Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runOpenTipPoleUnitsFlutterTestPhase(klineRoot: klineRoot),
    await runOpenTipPoleUnitsInProcessPhase(klineRoot: klineRoot),
  ];
}