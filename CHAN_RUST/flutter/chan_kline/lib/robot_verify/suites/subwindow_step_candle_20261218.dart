// 子窗口步进末态 K 蜡烛与十字线末根同源修复专项套件（2026-12-18）。
//
// 适配本轮代码改动：DisplayTrackComputer 子窗口（层级分窗 / K 线画板）在
// `segAsOf == null` 的步进末态，不再把基础虚拟单元退回引擎快照
// `levelBundleVirtualK1Bars(unitBars + activeUnit)`，而是统一走
// `_baseVirtualUnits` → `asOfLevelVirtualK1Bars(asOf: bars.last.idx, includeBuilding: true)`；
// 首分型前动态链等改写都在该基础列表上继续，全层 K1/K2/…/Kn 同构。
// 默认 002269 日线步进 69：K2 首单元应为 0..5（5..53 / 53..69），不再误用引擎 0..11。
import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/display_track_compute.dart';
import 'package:chan_kline/compute/level_unit_bar_view_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';
import '../robot_verify_paths.dart';

const String kSubwindowStepCandle20261218SuiteId =
    'subwindow_step_candle_20261218';

Future<RobotVerifyPhase> runSubwindowStepCandleFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_subwindow_step_candle',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/subwindow_step_candle_asof_parity_test.dart',
      'test/display_track_extract_20261216_test.dart',
      'test/k1_candle_gate_20261216_test.dart',
    ],
  );
}

String _frameSig(KlineCombineFrame f) =>
    '${f.x1}..${f.x2}/${f.fx}/${f.high}/${f.low}/'
    '${f.beforeFirstStandardFx}/${f.count}';

String _viewSig(LevelUnitBarView v) {
  final b = v.bar;
  return '${b.idx}:${b.x1}..${b.x2}/${b.dir}/${b.open}/${b.high}/'
      '${b.low}/${b.close}/${b.confirmX}';
}

Future<RobotVerifyPhase> runSubwindowStepCandleInProcessPhase({
  required String klineRoot,
}) async {
  const phaseId = 'inprocess_subwindow_step_candle';
  final checks = <Map<String, Object?>>[];
  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  // 1) 源码接线：两个展示轨入口都从 _baseVirtualUnits 起步，子窗口步进也按末根 as-of
  //    重建虚拟单元；旧的「virtualUnits 非空就跳过 asOfLevelVirtualK1Bars」分支已删除。
  var wiringOk = false;
  var wiringDetail = '';
  try {
    final src = File('$klineRoot/lib/compute/display_track_compute.dart')
        .readAsStringSync();
    final helperCalls =
        RegExp(r'_baseVirtualUnits\(').allMatches(src).length;
    final directAssigns = RegExp(
      r'var virtualUnits = _baseVirtualUnits\(unitLevel, bundle\);',
    ).allMatches(src).length;
    final hasHelper =
        src.contains('List<K1Bar> _baseVirtualUnits(int unitLevel, LevelBundle bundle)');
    final hasSubWindowBranch =
        src.contains('if (subWindow && bars.isNotEmpty)') &&
            src.contains('asOf: bars.last.idx');
    final oldBypassRemoved =
        !src.contains('final candleUnits = virtualUnits.isNotEmpty');
    wiringOk = hasHelper &&
        helperCalls >= 3 &&
        directAssigns >= 2 &&
        hasSubWindowBranch &&
        oldBypassRemoved;
    wiringDetail = 'helper=$hasHelper calls=$helperCalls '
        'directAssigns=$directAssigns subWindowBranch=$hasSubWindowBranch '
        'oldBypassRemoved=$oldBypassRemoved';
  } catch (e) {
    wiringDetail = '$e';
  }
  check('source_wiring_base_virtual_units', wiringOk, {'detail': wiringDetail});

  // 2) 默认 002269 日线真实数据：十字线末根 vs 关闭十字线步进末态，全层 frames/views
  //    完全同源；K2 首单元必须为 0..5（旧错值 0..11），K2 合并框保持 0..53 TOP + 53..69 UNKNOWN。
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
        final bars = await KlineCacheStore.readBars(path);
        if (bars == null || bars.length != 70) {
          dataDetail = {'path': path, 'bars': bars?.length ?? 0};
        } else {
          ChanBridge.instance.ensureInitialized();
          final bundle = ChanBridge.instance.buildKlineCombineBundle(
            List<KlineBar>.from(bars),
            truncationCheck: true,
            earlyDynamicUnit: true,
            preFirstHighHigh: true,
          );
          DisplayTrackComputer mk(int? asOf) => DisplayTrackComputer(
                bars: bars,
                levels: bundle.levels,
                barFeatures: bundle.barFeatures,
                combineFrames: bundle.frames,
                k1CombineFrames: bundle.k1CombineFrames,
                segAsOf: asOf,
                subWindow: true,
                earlyDynamicUnit: true,
                preFirstFractalMode: PreFirstFractalMode.highHigh,
                truncationCheck: true,
              );
          final on = mk(69);
          final off = mk(null);
          var framesParity = true;
          var viewsParity = true;
          final perLevel = <String, Object?>{};
          for (var lvl = 0; lvl < 5; lvl++) {
            final fOn = on.displayFrames(lvl + 1).map(_frameSig).join('|');
            final fOff = off.displayFrames(lvl + 1).map(_frameSig).join('|');
            final vOn = on.unitViewsForLevel(lvl).map(_viewSig).join('|');
            final vOff = off.unitViewsForLevel(lvl).map(_viewSig).join('|');
            if (fOn != fOff) framesParity = false;
            if (vOn != vOff) viewsParity = false;
            perLevel['lvl$lvl'] = {
              'framesEqual': fOn == fOff,
              'viewsEqual': vOn == vOff,
              'views': off.unitViewsForLevel(lvl).length,
              'frames': off.displayFrames(lvl + 1).length,
            };
          }
          final k2Views = off.unitViewsForLevel(1);
          final k2Spans =
              k2Views.map((v) => '${v.bar.x1}..${v.bar.x2}').toList();
          final k2Frames = off.displayFrames(2);
          final k2FrameSig = k2Frames
              .map((f) => '${f.x1}..${f.x2}/${f.fx}/'
                  '${f.beforeFirstStandardFx}/${f.count}')
              .toList();
          final k2Ok = k2Spans.length == 3 &&
              k2Spans[0] == '0..5' &&
              k2Spans[1] == '5..53' &&
              k2Spans[2] == '53..69' &&
              k2Views.first.bar.idx == 0 &&
              k2FrameSig.length == 2 &&
              k2FrameSig[0] == '0..53/TOP/true/2' &&
              k2FrameSig[1] == '53..69/UNKNOWN/true/1';
          dataOk = framesParity && viewsParity && k2Ok;
          dataDetail = {
            'path': path,
            'bars': bars.length,
            'framesParity': framesParity,
            'viewsParity': viewsParity,
            'k2Spans': k2Spans,
            'k2Frames': k2FrameSig,
            'k2Ok': k2Ok,
            'perLevel': perLevel,
          };
        }
      } catch (e) {
        dataOk = false;
        dataDetail = {'path': path, 'error': '$e'};
      }
    }
  }
  check('default_002269_k2_step_candle_asof_parity', dataOk, dataDetail);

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

Future<List<RobotVerifyPhase>> runSubwindowStepCandle20261218Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runSubwindowStepCandleFlutterTestPhase(klineRoot: klineRoot),
    await runSubwindowStepCandleInProcessPhase(klineRoot: klineRoot),
  ];
}