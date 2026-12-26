import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/display_track_compute.dart';
import 'package:chan_kline/compute/level_unit_bar_view_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_bundle.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:chan_kline/robot_verify/robot_verify_paths.dart';
import 'package:flutter_test/flutter_test.dart';

String _frameSig(KlineCombineFrame f) =>
    '${f.x1}..${f.x2}/${f.fx}/${f.high}/${f.low}/'
    '${f.beforeFirstStandardFx}/${f.count}';

String _viewSig(LevelUnitBarView v) {
  final b = v.bar;
  return '${b.idx}:${b.x1}..${b.x2}/${b.dir}/${b.open}/${b.high}/'
      '${b.low}/${b.close}/${b.confirmX}';
}

Future<List<KlineBar>> _loadDefaultBars() async {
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
  return bars;
}

DisplayTrackComputer _track(
  List<KlineBar> bars,
  KlineCombineBundle bundle, {
  required int? segAsOf,
  required bool earlyDynamicUnit,
  required PreFirstFractalMode mode,
}) {
  return DisplayTrackComputer(
    bars: bars,
    levels: bundle.levels,
    barFeatures: bundle.barFeatures,
    combineFrames: bundle.frames,
    k1CombineFrames: bundle.k1CombineFrames,
    segAsOf: segAsOf,
    subWindow: true,
    earlyDynamicUnit: earlyDynamicUnit,
    preFirstFractalMode: mode,
    truncationCheck: true,
  );
}

void main() {
  test('子窗口步进末态与十字线停在末根：全层 K 蜡烛与合并框完全同源', () async {
    final bars = await _loadDefaultBars();
    final combos = <({
      bool earlyDynamicUnit,
      bool preFirstHighHigh,
      PreFirstFractalMode mode,
    })>[
      (
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
        mode: PreFirstFractalMode.highHigh,
      ),
      (
        earlyDynamicUnit: true,
        preFirstHighHigh: false,
        mode: PreFirstFractalMode.lowLow,
      ),
      (
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
        mode: PreFirstFractalMode.seedBox,
      ),
      (
        earlyDynamicUnit: false,
        preFirstHighHigh: true,
        mode: PreFirstFractalMode.highHigh,
      ),
    ];
    for (final combo in combos) {
      for (var step = 0; step < bars.length; step++) {
        final prefix = bars.sublist(0, step + 1);
        final bundle = ChanBridge.instance.buildKlineCombineBundle(
          prefix,
          truncationCheck: true,
          earlyDynamicUnit: combo.earlyDynamicUnit,
          preFirstHighHigh: combo.preFirstHighHigh,
        );
        final on = _track(
          prefix,
          bundle,
          segAsOf: step,
          earlyDynamicUnit: combo.earlyDynamicUnit,
          mode: combo.mode,
        );
        final off = _track(
          prefix,
          bundle,
          segAsOf: null,
          earlyDynamicUnit: combo.earlyDynamicUnit,
          mode: combo.mode,
        );
        for (var unitLevel = 0; unitLevel < 5; unitLevel++) {
          final onFrames =
              on.displayFrames(unitLevel + 1).map(_frameSig).join('|');
          final offFrames =
              off.displayFrames(unitLevel + 1).map(_frameSig).join('|');
          expect(
            offFrames,
            onFrames,
            reason: 'frames mismatch mode=${combo.mode.name} '
                'early=${combo.earlyDynamicUnit} step=$step level=$unitLevel',
          );
          final onViews =
              on.unitViewsForLevel(unitLevel).map(_viewSig).join('|');
          final offViews =
              off.unitViewsForLevel(unitLevel).map(_viewSig).join('|');
          expect(
            offViews,
            onViews,
            reason: 'views mismatch mode=${combo.mode.name} '
                'early=${combo.earlyDynamicUnit} step=$step level=$unitLevel',
          );
        }
      }
    }
  });

  test('默认 002269 日线步进 69：K2 首单元 0..5，不再被引擎旧单元拉成 0..11', () async {
    final bars = await _loadDefaultBars();
    final bundle = ChanBridge.instance.buildKlineCombineBundle(
      bars,
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );
    final off = _track(
      bars,
      bundle,
      segAsOf: null,
      earlyDynamicUnit: true,
      mode: PreFirstFractalMode.highHigh,
    );
    final views = off.unitViewsForLevel(1);
    expect(
      views.map((v) => '${v.bar.x1}..${v.bar.x2}').toList(),
      ['0..5', '5..53', '53..69'],
    );
    expect(views.first.bar.idx, 0);
    expect(views.first.bar.x1, 0);
    expect(views.first.bar.x2, 5);
    final frames = off.displayFrames(2);
    expect(
      frames.map((f) => '${f.x1}..${f.x2}/${f.fx}/${f.beforeFirstStandardFx}')
          .toList(),
      ['0..53/TOP/true', '53..69/UNKNOWN/true'],
    );
  });
}