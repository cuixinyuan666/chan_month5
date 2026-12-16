// K1 窗口 K 蜡烛被续接腿误伤的闸门修复专项套件（2026-12-16）。
//
// 适配本轮代码改动：
// 1. `_withK2Dynamic` 不再无条件对 K1 窗口（unitLevel=0）跑父层续接腿 /
//    第二根动态 K——K1 窗口恢复绘制本层引擎/虚拟单元（默认 002269 日线 25 根）；
// 2. 蜡烛展示轨与合并框轨共用同一对判据：窗内 ≥2 根走
//    `preFirstEngineUnitsUseParentHead`，1 根走 `preFirstDynChainAllowed`；
//    关闭档（earlyDynamicUnit=false）与统一取轨已接管时都不再追加动态 K；
// 3. K2/K3 后段与普通步进 / 十字线 asOf 三条分支均按同一闸门放行。
import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/compute/k1_combine_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/k1_bar.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';
import '../robot_verify_paths.dart';

const String kK1CandleGate20261216SuiteId = 'k1_candle_gate_20261216';

Future<RobotVerifyPhase> runK1CandleGateFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_k1_candle_gate',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/k1_candle_gate_20261216_test.dart',
      'test/k2_box_gate_isomorphism_test.dart',
      'test/k2_dyn_legs_append_test.dart',
    ],
  );
}

/// 阶段 2：本轮核心——蜡烛闸门判据、关闭档、源码接线与默认数据回归。
Future<RobotVerifyPhase> runK1CandleGateInProcessPhase({
  required String klineRoot,
}) async {
  const phaseId = 'inprocess_k1_candle_gate';
  final checks = <Map<String, Object?>>[];

  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  // 1) K1 窗口（unitLevel=0）：≥2 根 / 1 根都返回 none，不再追加父层续接腿。
  final k1Multi = preFirstCandleDynamicGate(
    unitLevel: 0,
    engineUnitCount: 25,
    viewCount: 25,
    earlyDynamicUnit: true,
    unifiedApplied: false,
  );
  final k1Single = preFirstCandleDynamicGate(
    unitLevel: 0,
    engineUnitCount: 1,
    viewCount: 1,
    earlyDynamicUnit: true,
    unifiedApplied: false,
  );
  check(
    'k1_window_gate_none',
    k1Multi == PreFirstCandleDynamicGate.none &&
        k1Single == PreFirstCandleDynamicGate.none,
    {
      'multi': k1Multi.name,
      'single': k1Single.name,
    },
  );

  // 2) 关闭档（经典口径）：K2 及以上也不得追加续接腿 / 第二根动态 K。
  var classicNone = true;
  final classicSamples = <Map<String, Object?>>[];
  for (final lv in [1, 2, 3]) {
    for (final pair in [
      [3, 3],
      [1, 1],
    ]) {
      final g = preFirstCandleDynamicGate(
        unitLevel: lv,
        engineUnitCount: pair[0],
        viewCount: pair[1],
        earlyDynamicUnit: false,
        unifiedApplied: false,
      );
      if (g != PreFirstCandleDynamicGate.none) classicNone = false;
      classicSamples.add({'lv': lv, 'engine': pair[0], 'view': pair[1], 'gate': g.name});
    }
  }
  check(
    'classic_mode_gate_none',
    classicNone,
    {'samples': classicSamples},
  );

  // 3) K2 及以上开启档：多根走 appendLegs，单根且引擎≤1 走 dynamicSecond，
  //    动态链撑出的多根（引擎≤1）不追加续接腿。
  final k2Multi = preFirstCandleDynamicGate(
    unitLevel: 1,
    engineUnitCount: 3,
    viewCount: 3,
    earlyDynamicUnit: true,
    unifiedApplied: false,
  );
  final k2Single = preFirstCandleDynamicGate(
    unitLevel: 1,
    engineUnitCount: 1,
    viewCount: 1,
    earlyDynamicUnit: true,
    unifiedApplied: false,
  );
  final dynMulti = preFirstCandleDynamicGate(
    unitLevel: 1,
    engineUnitCount: 1,
    viewCount: 2,
    earlyDynamicUnit: true,
    unifiedApplied: false,
  );
  final unifiedNone = preFirstCandleDynamicGate(
    unitLevel: 1,
    engineUnitCount: 3,
    viewCount: 3,
    earlyDynamicUnit: true,
    unifiedApplied: true,
  );
  check(
    'k2_gate_branches',
    k2Multi == PreFirstCandleDynamicGate.appendLegs &&
        k2Single == PreFirstCandleDynamicGate.dynamicSecond &&
        dynMulti == PreFirstCandleDynamicGate.none &&
        unifiedNone == PreFirstCandleDynamicGate.none,
    {
      'k2Multi': k2Multi.name,
      'k2Single': k2Single.name,
      'dynMulti': dynMulti.name,
      'unifiedNone': unifiedNone.name,
    },
  );

  // 4) 源码接线：_withK2Dynamic 入口确实调用 preFirstCandleDynamicGate，
  //    三条调用点都传入 engineUnitCount / unifiedApplied；不再直接按 views.length 分支。
  var wiringOk = false;
  var wiringDetail = '';
  try {
    final src = File('$klineRoot/lib/widgets/kline_chart.dart').readAsStringSync();
    final idx = src.indexOf('List<LevelUnitBarView> _withK2Dynamic(');
    final callCount = RegExp(r'_withK2Dynamic\(').allMatches(src).length;
    final engineArgCount =
        RegExp(r'engineUnitCount:\s*engineUnitCount').allMatches(src).length;
    if (idx >= 0) {
      final bodyEnd = src.indexOf('/// 首分型前本层动态链', idx);
      final body = bodyEnd > idx ? src.substring(idx, bodyEnd) : src.substring(idx);
      wiringOk = body.contains('preFirstCandleDynamicGate(') &&
          body.contains('PreFirstCandleDynamicGate.appendLegs') &&
          body.contains('PreFirstCandleDynamicGate.none') &&
          !body.contains('if (views.length >= 2)') &&
          callCount >= 3 &&
          engineArgCount >= 3;
      wiringDetail = 'calls=$callCount engineArgs=$engineArgCount';
    } else {
      wiringDetail = '_withK2Dynamic not found';
    }
  } catch (e) {
    wiringDetail = '$e';
  }
  check(
    'candle_gate_wired_in_source',
    wiringOk,
    {'detail': wiringDetail},
  );

  // 5) 默认 002269 日线真实数据回归：K1 层虚拟单元 25 根（24 已确认 + 1 进行中），
  //    K1 窗口闸门必须为 none；K2 窗口同源闸门按引擎单元数走 appendLegs。
  var dataCheckOk = true;
  var dataDetail = <String, Object?>{};
  final repo = RobotVerifyPaths.resolveRepoRoot(klineRoot: klineRoot) ?? '';
  if (repo.isEmpty) {
    dataCheckOk = true;
    dataDetail = {'skipped': 'no_repo_root'};
  } else {
    final candidates = <String>[
      '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}.kline_cache'
          '${Platform.pathSeparator}002269${Platform.pathSeparator}'
          '1d_20260901093000_20261216093000.csv',
      '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}.kline_cache'
          '${Platform.pathSeparator}002269${Platform.pathSeparator}'
          '1d_20240101093000_20241231150000.csv',
    ];
    String? path;
    for (final p in candidates) {
      if (File(p).existsSync()) {
        path = p;
        break;
      }
    }
    if (path == null) {
      dataCheckOk = true;
      dataDetail = {'skipped': 'no_cache_file'};
    } else {
      try {
        final bars = await KlineCacheStore.readBars(path);
        if (bars == null || bars.length < 2) {
          dataCheckOk = false;
          dataDetail = {'path': path, 'bars': bars?.length ?? 0};
        } else {
          ChanBridge.instance.ensureInitialized();
          final bundle = ChanBridge.instance.buildKlineCombineBundle(
            bars,
            truncationCheck: true,
            earlyDynamicUnit: true,
            preFirstHighHigh: true,
          );
          final level0 = bundle.levels.where((b) => b.level == 0);
          final level1 = bundle.levels.where((b) => b.level == 1);
          final units0 = level0.isEmpty
              ? const <K1Bar>[]
              : levelBundleVirtualK1Bars(level0.first);
          final units1 = level1.isEmpty
              ? const <K1Bar>[]
              : levelBundleVirtualK1Bars(level1.first);
          final g0 = preFirstCandleDynamicGate(
            unitLevel: 0,
            engineUnitCount: units0.length,
            viewCount: units0.length,
            earlyDynamicUnit: true,
            unifiedApplied: false,
          );
          final g1 = preFirstCandleDynamicGate(
            unitLevel: 1,
            engineUnitCount: units1.length,
            viewCount: units1.length,
            earlyDynamicUnit: true,
            unifiedApplied: false,
          );
          final k1Frames = level0.isEmpty
              ? const <dynamic>[]
              : computeK1CombineFrames(
                  bars,
                  units0,
                  truncationCheck: true,
                  mode: PreFirstFractalMode.highHigh,
                );
          final isDefault70 = bars.length == 70;
          final expectOk = g0 == PreFirstCandleDynamicGate.none &&
              (isDefault70
                  ? (units0.length == 25 && units1.length == 3)
                  : true) &&
              (units1.length >= 2
                  ? g1 == PreFirstCandleDynamicGate.appendLegs
                  : g1 == PreFirstCandleDynamicGate.dynamicSecond || g1 == PreFirstCandleDynamicGate.none);
          dataCheckOk = expectOk;
          dataDetail = {
            'path': path,
            'bars': bars.length,
            'isDefault70': isDefault70,
            'k1EngineUnits': units0.length,
            'k2EngineUnits': units1.length,
            'k1Frames': k1Frames.length,
            'k1Gate': g0.name,
            'k2Gate': g1.name,
          };
        }
      } catch (e) {
        dataCheckOk = false;
        dataDetail = {'path': path, 'error': '$e'};
      }
    }
  }
  check('default_002269_k1_real_data', dataCheckOk, dataDetail);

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

Future<List<RobotVerifyPhase>> runK1CandleGate20261216Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runK1CandleGateFlutterTestPhase(klineRoot: klineRoot),
    await runK1CandleGateInProcessPhase(klineRoot: klineRoot),
  ];
}