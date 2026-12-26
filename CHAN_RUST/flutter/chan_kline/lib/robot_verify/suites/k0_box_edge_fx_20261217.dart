/// 首分型前分型对比统一基于合并框边界（去掉真包络）专项套件（2026-12-17）。
///
/// 适配本轮改动：
/// - Rust `engine.rs` 删除 `real_high`/`real_low`/`pre_first_merged`/`pre_first_fx_real`/`fx_high_low`，
///   `try_pair_fx_before_first` 直接比较高/低框沿（高高 max/max、低低 min/min）；
/// - `pipeline.rs` 不再按 `early_dynamic_unit` 切换真包络；
/// - 默认 002269 日线：K0 idx=3 `0..2` 盖 `TOP@3[0..2]`（高高框沿 1.52/1.47 vs 右组 1.50/1.46），
///   idx3 独立成框；idx=5 为 `TOP@3[0..2]` + `BOTTOM@5[3..4]`，不再出现 `0..4 BOTTOM`。
import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/display_track_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';
import '../robot_verify_paths.dart';

const String kK0BoxEdgeFx20261217SuiteId = 'k0_box_edge_fx_20261217';

Future<RobotVerifyPhase> runK0BoxEdgeFxFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_k0_box_edge_fx',
    workingDirectory: klineRoot,
    testPathArgs: ['test/k0_box_edge_fx_20261217_test.dart'],
  );
}

Future<RobotVerifyPhase> runK0BoxEdgeFxInProcessPhase({
  required String klineRoot,
}) async {
  const phaseId = 'inprocess_k0_box_edge_fx';
  final checks = <Map<String, Object?>>[];
  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  // 1) 源码接线：真包络字段/开关已彻底移除。
  var removedOk = false;
  var removedDetail = <String, Object?>{};
  final repo = RobotVerifyPaths.resolveRepoRoot(klineRoot: klineRoot) ?? '';
  if (repo.isEmpty) {
    removedDetail = {'error': 'no_repo_root'};
  } else {
    try {
      final engine = File(
        '$repo${Platform.pathSeparator}CHAN_RUST${Platform.pathSeparator}'
        'rust${Platform.pathSeparator}chan_data${Platform.pathSeparator}src'
        '${Platform.pathSeparator}engine.rs',
      ).readAsStringSync();
      final pipeline = File(
        '$repo${Platform.pathSeparator}CHAN_RUST${Platform.pathSeparator}'
        'rust${Platform.pathSeparator}chan_data${Platform.pathSeparator}src'
        '${Platform.pathSeparator}pipeline.rs',
      ).readAsStringSync();
      const tokens = [
        'real_high',
        'real_low',
        'pre_first_merged',
        'pre_first_fx_real',
        'fx_high_low',
      ];
      final found = [
        for (final t in tokens)
          if (engine.contains(t) || pipeline.contains(t)) t,
      ];
      removedOk = found.isEmpty;
      removedDetail = {'found': found};
    } catch (e) {
      removedDetail = {'error': '$e'};
    }
  }
  check('real_envelope_removed_from_source', removedOk, removedDetail);

  // 2) 默认 002269 日线真实数据：框沿判定 TOP@3 / BOTTOM@5。
  var dataOk = false;
  var dataDetail = <String, Object?>{};
  if (repo.isNotEmpty) {
    final path = '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}'
        '.kline_cache${Platform.pathSeparator}002269${Platform.pathSeparator}'
        '1d_20260901093000_20261216093000.csv';
    if (!File(path).existsSync()) {
      dataDetail = {'path': path, 'error': 'missing_default_002269_cache'};
    } else {
      try {
        ChanBridge.instance.ensureInitialized();
        final loaded = await KlineCacheStore.readBars(path);
        final bars = loaded ?? const <KlineBar>[];
        if (bars.length < 6) {
          dataDetail = {'path': path, 'bars': bars.length};
        } else {
          List<Map<String, Object?>> framesAt(int asOf, bool subWindow) {
            final prefix = bars.sublist(0, asOf + 1);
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
              subWindow: subWindow,
              earlyDynamicUnit: true,
              preFirstFractalMode: PreFirstFractalMode.highHigh,
              truncationCheck: true,
            );
            return [
              for (final f in track.displayFrames(0))
                {
                  'x1': f.x1,
                  'x2': f.x2,
                  'high': f.high,
                  'low': f.low,
                  'fx': f.fx,
                },
            ];
          }

          final prefix3 = bars.sublist(0, 4);
          final b3 = ChanBridge.instance.buildKlineCombineBundle(
            prefix3,
            truncationCheck: true,
            earlyDynamicUnit: true,
            preFirstHighHigh: true,
          );
          final raw3 = b3.frames;
          final conf3 = b3.k0Confirms;
          final topAt3 = raw3.length == 2 &&
              raw3[0].x1 == 0 &&
              raw3[0].x2 == 2 &&
              raw3[0].fx == 'TOP' &&
              (raw3[0].high - 1.52).abs() < 1e-9 &&
              (raw3[0].low - 1.47).abs() < 1e-9 &&
              raw3[1].x1 == 3 &&
              raw3[1].x2 == 3 &&
              raw3[1].fx == 'UNKNOWN' &&
              conf3.length == 1 &&
              conf3.single.fx == 'TOP' &&
              conf3.single.x == 3 &&
              conf3.single.fractalX1 == 0 &&
              conf3.single.fractalX2 == 2;
          check('idx3_box_edge_top_0_2', topAt3, {
            'raw': raw3.map((f) => '${f.x1}..${f.x2}:${f.fx}').toList(),
            'confirms': conf3.map((c) => '${c.fx}@${c.x}').toList(),
          });

          var sepOk = true;
          final sepDetail = <String, Object?>{};
          for (final sw in [true, false]) {
            final fs = framesAt(3, sw);
            final ok = fs.length == 2 &&
                fs[0]['x1'] == 0 &&
                fs[0]['x2'] == 2 &&
                fs[0]['fx'] == 'TOP' &&
                fs[1]['x1'] == 3 &&
                fs[1]['x2'] == 3 &&
                fs[1]['fx'] == 'UNKNOWN';
            if (!ok) sepOk = false;
            sepDetail['subWindow=$sw'] =
                fs.map((f) => '${f['x1']}..${f['x2']}:${f['fx']}').toList();
          }
          check('idx3_separate_frame_both_views', sepOk, sepDetail);

          final prefix5 = bars.sublist(0, 6);
          final b5 = ChanBridge.instance.buildKlineCombineBundle(
            prefix5,
            truncationCheck: true,
            earlyDynamicUnit: true,
            preFirstHighHigh: true,
          );
          final raw5 = b5.frames.map((f) => '${f.x1}..${f.x2}:${f.fx}').toList();
          final conf5 = b5.k0Confirms
              .map((c) => '${c.fx}@${c.x}[${c.fractalX1}..${c.fractalX2}]')
              .toList();
          final disp5 = [
            for (final f in framesAt(5, true))
              '${f['x1']}..${f['x2']}:${f['fx']}',
          ];
          final s5Ok = raw5.length == 3 &&
              raw5[0] == '0..2:TOP' &&
              raw5[1] == '3..4:BOTTOM' &&
              raw5[2] == '5..5:UNKNOWN' &&
              conf5.length == 2 &&
              conf5[0] == 'TOP@3[0..2]' &&
              conf5[1] == 'BOTTOM@5[3..4]' &&
              disp5.length == 3 &&
              disp5[0] == '0..2:TOP' &&
              disp5[1] == '3..4:BOTTOM' &&
              disp5[2] == '5..5:UNKNOWN';
          check('idx5_two_stamped_frames_no_0to4', s5Ok, {
            'raw': raw5,
            'confirms': conf5,
            'subWindowDisplay': disp5,
          });

          dataOk = topAt3 && sepOk && s5Ok;
          dataDetail = {
            'path': path,
            'bars': bars.length,
          };
        }
      } catch (e) {
        dataDetail = {'path': path, 'error': '$e'};
      }
    }
  }
  check('default_002269_box_edge_fx_real_data', dataOk, dataDetail);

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

Future<List<RobotVerifyPhase>> runK0BoxEdgeFx20261217Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runK0BoxEdgeFxFlutterTestPhase(klineRoot: klineRoot),
    await runK0BoxEdgeFxInProcessPhase(klineRoot: klineRoot),
  ];
}
