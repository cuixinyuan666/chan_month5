import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/compute/fractal_judgment_compute.dart';
import 'package:chan_kline/models/level_models.dart';

import '../robot_verify_data.dart';
import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';

const String kKnLines20261203SuiteId = 'kn_lines_20261203';

/// 阶段 1：口径A 的吸附规则单测（133 虚 / 134 转实 的合成复现）。
Future<RobotVerifyPhase> runKnLinesFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_kn_lines',
    workingDirectory: klineRoot,
    testPathArgs: ['test/kn_lines_frame_snap_test.dart'],
  );
}

/// Kn（n>0）构建中连线验收（2026-12-03）。
///
/// 只做一件事：在真实 002003 1m 数据上逐前缀构建，把每步 K1 / K2 的
/// 构建中连线原样倒出来（起止 bar + 价位 + 来源 + 虚实），并判「该步是否一根线都没有」。
/// 依据：用户反复反馈「连线消失」，这属于绘制层可复现的事实，
/// 不能靠截图目测 —— 线为空的步直接列出来。
Future<RobotVerifyPhase> runKnLines20261203InProcess({String? klineRoot}) async {
  const phaseId = 'inprocess_kn_lines_002003';
  try {
    ChanBridge.instance.ensureInitialized();
  } catch (e) {
    return RobotVerifyPhase(
      id: phaseId,
      ok: false,
      details: {'error': 'ffi_init_failed', 'message': '$e'},
    );
  }

  final plan = await resolveRobotVerify002003LoadPlan(klineRoot: klineRoot);
  if (plan == null) {
    return RobotVerifyPhase(
      id: phaseId,
      ok: false,
      skipped: true,
      skipReason: 'no_verify_data',
    );
  }
  final bars = loadRobotVerifyBars(plan: plan, period: '1m');
  if (bars.length < 60) {
    return RobotVerifyPhase(
      id: phaseId,
      ok: false,
      details: {'error': 'insufficient_bars', 'bars': bars.length},
    );
  }

  final bridge = ChanBridge.instance;
  final steps = <Map<String, Object?>>[];
  final emptyK1 = <int>[];
  final emptyK2 = <int>[];
  LevelBundle? bundleAt(List<LevelBundle> levels, int kn) {
    for (final b in levels) {
      if (b.level == kn) return b;
    }
    return null;
  }

  final from = 100;
  final to = bars.length < 150 ? bars.length : 150;
  for (var count = from; count <= to; count++) {
    final asOf = count - 1;
    final prefix = bars.sublist(0, count);
    final bundle = bridge.buildKlineCombineBundle(
      prefix,
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );
    for (final kn in [1, 2]) {
      final b = bundleAt(bundle.levels, kn);
      if (b == null) continue;
      final segments = asOfLevelSegments(
        levels: bundle.levels,
        level: kn,
        asOf: asOf,
      );
      final virtualUnits = asOfLevelVirtualK1Bars(
        levels: bundle.levels,
        barFeatures: bundle.barFeatures,
        level: kn,
        asOf: asOf,
        includeBuilding: true,
        includePreAnchor: true,
      );
      final frozenIdx = <int>{for (final s in segments) s.idx};
      final js = collectFractalJudgmentEvents(
        kn: kn,
        bars: prefix,
        levels: bundle.levels,
        barFeatures: bundle.barFeatures,
        asOf: asOf,
        truncationCheck: true,
      );
      final lines = computeDisplayBuildingLines(
        bars: prefix,
        asOf: asOf,
        virtualUnits: virtualUnits,
        frozenIdx: frozenIdx,
        levelConfirms: b.confirms,
        liveJudgments: js,
        seedBeforeFirstPoleSolid: kn != 1,
      );
      final dump = [
        for (final l in lines)
          {
            'b': l.begin.barIdx,
            'bp': l.begin.price,
            'e': l.end.barIdx,
            'ep': l.end.price,
            'src': '${l.beginSrc}->${l.endSrc}',
            'solid': l.asSolid,
            'tip': l.isOpenTip,
          },
      ];
      if (lines.isEmpty) {
        if (kn == 1) emptyK1.add(asOf);
        if (kn == 2) emptyK2.add(asOf);
      }
      steps.add({
        'asOf': asOf,
        'kn': kn,
        'segments': segments.length,
        'framesNote': 'segs=${segments.length}',
        'n': lines.length,
        'lines': dump,
      });
    }
  }

  final ok = emptyK1.isEmpty;
  return RobotVerifyPhase(
    id: phaseId,
    ok: ok,
    details: {
      'bars': bars.length,
      'fromAsOf': from - 1,
      'toAsOf': to - 1,
      'emptyK1AsOf': emptyK1,
      'emptyK2AsOf': emptyK2,
      'steps': steps,
    },
  );
}
