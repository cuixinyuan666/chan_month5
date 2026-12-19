// K1 窗口 K 蜡烛被续接腿误伤的闸门修复专项套件（2026-12-16）。
//
// 适配本轮代码改动：
// 1. `_withK2Dynamic` 不再无条件对 K1 窗口（unitLevel=0）跑父层续接腿 /
//    第二根动态 K——K1 窗口恢复绘制本层引擎/虚拟单元（默认 002269 日线 25 根）；
// 2. 蜡烛展示轨与合并框轨共用同一对判据：窗内 ≥2 根走
//    `preFirstEngineUnitsUseParentHead`，1 根走 `preFirstDynChainAllowed`
//    且档位须为高高/低低（种子框档不补第二根动态 K）；关闭档不追加动态 K；
// 3. K2/K3 后段与普通步进 / 十字线 asOf / 单图 / 分窗四条分支均按同一闸门放行；
// 4. 2026-12-16 复核整改：真实数据检查直接跑真实 painter 的展示轨计算，
//    断言 K1 窗口实际画出的蜡烛数为 25、跨度连续覆盖 0..69 且与 3 只合并框对齐；
//    默认缓存缺失直接判失败，不再静默跳过。
import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/compute/level_unit_bar_view_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/k1_bar.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:chan_kline/widgets/kline_chart.dart';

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

bool _spansContinuous(List<LevelUnitBarView> views) {
  if (views.isEmpty) return false;
  for (var i = 0; i < views.length; i++) {
    final b = views[i].bar;
    if (b.idx != i) return false;
    if (b.x1 > b.x2) return false;
    if (i > 0 && b.x1 != views[i - 1].bar.x2) return false;
  }
  return true;
}

/// K 蜡烛 view 与合并框对齐：首尾相同、每只框都被至少一根 K 覆盖到框两端、
/// 每根 K 完整落在某只框内。
bool _viewsAlignedWithFrames(
  List<LevelUnitBarView> views,
  List<KlineCombineFrame> frames,
) {
  if (views.isEmpty || frames.isEmpty) return false;
  if (views.first.bar.x1 != frames.first.x1) return false;
  if (views.last.bar.x2 != frames.last.x2) return false;
  for (final v in views) {
    final inSomeFrame = frames.any(
      (f) => v.bar.x1 >= f.x1 && v.bar.x2 <= f.x2,
    );
    if (!inSomeFrame) return false;
  }
  for (final f in frames) {
    final inside = views
        .where((v) => v.bar.x1 >= f.x1 && v.bar.x2 <= f.x2)
        .toList();
    if (inside.isEmpty) return false;
    if (inside.first.bar.x1 != f.x1) return false;
    if (inside.last.bar.x2 != f.x2) return false;
  }
  return true;
}

/// 阶段 2：本轮核心——蜡烛闸门判据、关闭档、种子框档、源码接线与默认数据回归。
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
    preFirstFractalMode: PreFirstFractalMode.highHigh,
  );
  final k1Single = preFirstCandleDynamicGate(
    unitLevel: 0,
    engineUnitCount: 1,
    viewCount: 1,
    earlyDynamicUnit: true,
    preFirstFractalMode: PreFirstFractalMode.highHigh,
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
        preFirstFractalMode: PreFirstFractalMode.highHigh,
      );
      if (g != PreFirstCandleDynamicGate.none) classicNone = false;
      classicSamples.add({
        'lv': lv,
        'engine': pair[0],
        'view': pair[1],
        'gate': g.name,
      });
    }
  }
  check(
    'classic_mode_gate_none',
    classicNone,
    {'samples': classicSamples},
  );

  // 3) K2 及以上开启档：多根走 appendLegs，单根且引擎≤1、档位为高高/低低走
  //    dynamicSecond，动态链撑出的多根（引擎≤1）不追加续接腿。
  final k2Multi = preFirstCandleDynamicGate(
    unitLevel: 1,
    engineUnitCount: 3,
    viewCount: 3,
    earlyDynamicUnit: true,
    preFirstFractalMode: PreFirstFractalMode.highHigh,
  );
  final k2Single = preFirstCandleDynamicGate(
    unitLevel: 1,
    engineUnitCount: 1,
    viewCount: 1,
    earlyDynamicUnit: true,
    preFirstFractalMode: PreFirstFractalMode.highHigh,
  );
  final dynMulti = preFirstCandleDynamicGate(
    unitLevel: 1,
    engineUnitCount: 1,
    viewCount: 2,
    earlyDynamicUnit: true,
    preFirstFractalMode: PreFirstFractalMode.highHigh,
  );
  check(
    'k2_gate_branches',
    k2Multi == PreFirstCandleDynamicGate.appendLegs &&
        k2Single == PreFirstCandleDynamicGate.dynamicSecond &&
        dynMulti == PreFirstCandleDynamicGate.none,
    {
      'k2Multi': k2Multi.name,
      'k2Single': k2Single.name,
      'dynMulti': dynMulti.name,
    },
  );

  // 4) 种子框档：dynamicSecond 必须关闭（与合并框轨同口径，不多出第二根/续接腿）；
  //    窗内 ≥2 根仍走 appendLegs（合并框轨该分支不按档位区分）。
  final seedSingle = preFirstCandleDynamicGate(
    unitLevel: 1,
    engineUnitCount: 1,
    viewCount: 1,
    earlyDynamicUnit: true,
    preFirstFractalMode: PreFirstFractalMode.seedBox,
  );
  final seedMulti = preFirstCandleDynamicGate(
    unitLevel: 1,
    engineUnitCount: 3,
    viewCount: 3,
    earlyDynamicUnit: true,
    preFirstFractalMode: PreFirstFractalMode.seedBox,
  );
  final lowSingle = preFirstCandleDynamicGate(
    unitLevel: 1,
    engineUnitCount: 1,
    viewCount: 1,
    earlyDynamicUnit: true,
    preFirstFractalMode: PreFirstFractalMode.lowLow,
  );
  check(
    'seed_box_candle_mode_parity',
    seedSingle == PreFirstCandleDynamicGate.none &&
        seedMulti == PreFirstCandleDynamicGate.appendLegs &&
        lowSingle == PreFirstCandleDynamicGate.dynamicSecond,
    {
      'seedSingle': seedSingle.name,
      'seedMulti': seedMulti.name,
      'lowSingle': lowSingle.name,
    },
  );

  // 5) 源码接线：_withK2Dynamic 入口确实调用 preFirstCandleDynamicGate，
  //    三条调用点都传入 engineUnitCount、不再传死参数 unifiedApplied；
  //    档位闸门已接入蜡烛动态链分支。
  var wiringOk = false;
  var wiringDetail = '';
  try {
    final src = File('$klineRoot/lib/widgets/kline_chart.dart').readAsStringSync();
    final idx = src.indexOf('List<LevelUnitBarView> _withK2Dynamic(');
    final levelIdx = src.indexOf('List<LevelUnitBarView> _levelUnitViewsForLevel(');
    final parentIdx = src.indexOf('/// 上一窗口（Kn-1）画面上最新一根 K 的收盘', levelIdx);
    final callCount = RegExp(r'_withK2Dynamic\(').allMatches(src).length;
    final engineArgCount =
        RegExp(r'engineUnitCount:\s*engineUnitCount').allMatches(src).length;
    if (idx >= 0 && levelIdx >= 0 && parentIdx > levelIdx) {
      final bodyEnd = src.indexOf('/// 首分型前本层动态链', idx);
      final body = bodyEnd > idx ? src.substring(idx, bodyEnd) : src.substring(idx);
      final levelBody = src.substring(levelIdx, parentIdx);
      wiringOk = body.contains('preFirstCandleDynamicGate(') &&
          body.contains('preFirstFractalMode: preFirstFractalMode') &&
          body.contains('PreFirstCandleDynamicGate.appendLegs') &&
          body.contains('PreFirstCandleDynamicGate.none') &&
          !body.contains('unifiedApplied') &&
          !body.contains('if (views.length >= 2)') &&
          levelBody.contains('dynChainModeAllowed') &&
          levelBody.contains('preFirstDynamicChainModeAllowed(preFirstFractalMode)') &&
          callCount >= 3 &&
          engineArgCount >= 3;
      wiringDetail = 'calls=$callCount engineArgs=$engineArgCount '
          'deadUnified=false modeGuard=true';
    } else {
      wiringDetail = '_withK2Dynamic/_levelUnitViewsForLevel not found';
    }
  } catch (e) {
    wiringDetail = '$e';
  }
  check(
    'candle_gate_wired_in_source',
    wiringOk,
    {'detail': wiringDetail},
  );

  // 6) 默认 002269 日线真实数据回归：
  //    - 引擎侧：K1 层虚拟单元 25 根（24 已确认 + 1 进行中）、K2 层 3 个单元；
  //    - 展示侧（真实 painter 展示轨）：步进/十字 asOf × 分窗/单图 四种组合，
  //      K1 窗口实际画出的 K 蜡烛都必须为 25 根、idx 0..24 连续覆盖 0..69，
  //      且与 3 只 K1 合并框对齐；
  //    - 默认缓存缺失直接判失败（不再跳过）。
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
      dataDetail = {
        'path': path,
        'error': 'missing_default_002269_cache',
      };
    } else {
      try {
        final bars = await KlineCacheStore.readBars(path);
        if (bars == null || bars.length < 2) {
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
            preFirstFractalMode: PreFirstFractalMode.highHigh,
          );
          final g1 = preFirstCandleDynamicGate(
            unitLevel: 1,
            engineUnitCount: units1.length,
            viewCount: units1.length,
            earlyDynamicUnit: true,
            preFirstFractalMode: PreFirstFractalMode.highHigh,
          );
          // 真实 painter 展示轨：四种视图组合都要锁住实际画出的 K1 蜡烛。
          final specs = <({String id, int? segAsOf, bool subWindow})>[
            (id: 'step_subWindow', segAsOf: null, subWindow: true),
            (id: 'step_plain', segAsOf: null, subWindow: false),
            (id: 'asOf_subWindow', segAsOf: 69, subWindow: true),
            (id: 'asOf_plain', segAsOf: 69, subWindow: false),
          ];
          var allDisplayOk = true;
          final displayDetails = <String, Object?>{};
          for (final spec in specs) {
            final display = debugComputeWindowDisplayForVerify(
              unitLevel: 0,
              bars: bars,
              bundle: bundle,
              preFirstFractalMode: PreFirstFractalMode.highHigh,
              segAsOf: spec.segAsOf,
              subWindow: spec.subWindow,
            );
            final views = display.views;
            final frames = display.frames;
            final viewOk = views.length == 25 &&
                frames.length == 3 &&
                _spansContinuous(views) &&
                _viewsAlignedWithFrames(views, frames) &&
                views.first.bar.x1 == bars.first.idx &&
                views.last.bar.x2 == bars.last.idx;
            if (!viewOk) allDisplayOk = false;
            displayDetails[spec.id] = {
              'ok': viewOk,
              'views': views.length,
              'frames': frames.length,
              'firstSpan': views.isEmpty
                  ? null
                  : '${views.first.bar.x1}..${views.first.bar.x2}',
              'lastSpan': views.isEmpty
                  ? null
                  : '${views.last.bar.x1}..${views.last.bar.x2}',
            };
          }
          final isDefault70 = bars.length == 70;
          dataCheckOk = isDefault70 &&
              units0.length == 25 &&
              units1.length == 3 &&
              g0 == PreFirstCandleDynamicGate.none &&
              g1 == PreFirstCandleDynamicGate.appendLegs &&
              allDisplayOk;
          dataDetail = {
            'path': path,
            'bars': bars.length,
            'isDefault70': isDefault70,
            'k1EngineUnits': units0.length,
            'k2EngineUnits': units1.length,
            'k1Gate': g0.name,
            'k2Gate': g1.name,
            'display': displayDetails,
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