import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/display_track_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:chan_kline/robot_verify/robot_verify_paths.dart';
import 'package:flutter_test/flutter_test.dart';

String _csvPath(String repo, String code) =>
    '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}.kline_cache'
    '${Platform.pathSeparator}v2${Platform.pathSeparator}$code'
    '${Platform.pathSeparator}1d__src-protocol__mode-native__ft-0__fb-0__full.csv';

DisplayTrackComputer _track(
  List<dynamic> bars,
  dynamic bundle, {
  required bool subWindow,
  required int? segAsOf,
}) {
  return DisplayTrackComputer(
    bars: bars.cast(),
    levels: bundle.levels,
    barFeatures: bundle.barFeatures,
    combineFrames: bundle.frames,
    k1CombineFrames: bundle.k1CombineFrames,
    segAsOf: segAsOf,
    subWindow: subWindow,
    earlyDynamicUnit: true,
    preFirstFractalMode: PreFirstFractalMode.highHigh,
    truncationCheck: true,
  );
}

void _expectContiguousNoZero(List<dynamic> units, String tag) {
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    expect(u.x1 < u.x2, isTrue,
        reason: '$tag zero/negative span i${u.idx}: ${u.x1}..${u.x2}');
    if (i > 0) {
      final prev = units[i - 1];
      expect(u.x1, prev.x2,
          reason: '$tag gap/overlap i${prev.idx}:${prev.x1}..${prev.x2} -> '
              'i${u.idx}:${u.x1}..${u.x2}');
    }
  }
}

String _spans(List<dynamic> units) =>
    units.map((u) => '${u.x1}..${u.x2}').join('|');

void main() {
  test(
    '000563 日线 idx2153/2422/2691/2960/3229：K5 首框重算后不保留旧嵌套单元，四组合全层同构',
    () async {
      final repo = RobotVerifyPaths.resolveRepoRoot(
        klineRoot: Directory.current.path,
      );
      if (repo == null) return;
      final path = _csvPath(repo, '000563');
      if (!File(path).existsSync()) return;
      final all = await KlineCacheStore.readBars(path);
      if (all == null || all.length <= 3229) return;
      ChanBridge.instance.ensureInitialized();

      final expectedK5 = <int, String>{
        2153: '0..1518|1518..2153',
        2422: '0..1518|1518..2422',
        2691: '0..1518|1518..2691',
        2960: '0..1518|1518..2960',
        3229: '0..1518|1518..3229',
      };
      final expectedLowClose = <int, List<double>>{
        2153: [5.61, 7.85],
        2422: [5.15, 5.88],
        2691: [3.27, 4.43],
        2960: [3.26, 5.8],
        3229: [3.26, 15.16],
      };

      for (final end in expectedK5.keys) {
        final bars = all.sublist(0, end + 1);
        final bundle = ChanBridge.instance.buildKlineCombineBundle(
          bars,
          truncationCheck: true,
          earlyDynamicUnit: true,
          preFirstHighHigh: true,
        );
        String? baselineAll;
        for (final subWindow in [true, false]) {
          for (final segAsOf in [end, null]) {
            final tag = 'end=$end sub=$subWindow asOf=$segAsOf';
            final track = _track(
              bars,
              bundle,
              subWindow: subWindow,
              segAsOf: segAsOf,
            );

            final k4Frames = track.displayFrames(4);
            expect(
              k4Frames
                  .map((f) => '${f.x1}..${f.x2}:${f.fx}:pre=${f.beforeFirstStandardFx}')
                  .join('|'),
              '0..1518:TOP:pre=true|1518..$end:UNKNOWN:pre=true',
              reason: '$tag K4 frames',
            );
            final k5Frames = track.displayFrames(5);
            expect(
              k5Frames
                  .map((f) => '${f.x1}..${f.x2}:${f.fx}:pre=${f.beforeFirstStandardFx}')
                  .join('|'),
              '0..$end:UNKNOWN:pre=true',
              reason: '$tag K5 frames（旧实现会出现 0..1150 BOTTOM 裂框）',
            );

            final k5 = track.poleUnitsOfLevel(5);
            expect(_spans(k5), expectedK5[end], reason: '$tag K5 units');
            _expectContiguousNoZero(k5, '$tag K5');
            expect(k5[0].open, closeTo(10.8, 1e-9), reason: '$tag K5 idx0 open');
            expect(k5[0].high, closeTo(19.55, 1e-9), reason: '$tag K5 idx0 high');
            expect(k5[0].low, closeTo(2.63, 1e-9), reason: '$tag K5 idx0 low');
            // 路线 A 包络口径（2026-12-25）：K5 idx0 close 跟随 K4 已确认段终点极点价（14.43 → 15.29）。
            expect(k5[0].close, closeTo(15.29, 1e-9), reason: '$tag K5 idx0 close');
            expect(k5[0].confirmX, end, reason: '$tag K5 idx0 confirmX');
            expect(k5[1].dir, -1, reason: '$tag K5 idx1 dir');
            expect(k5[1].open, closeTo(19.55, 1e-9), reason: '$tag K5 idx1 open');
            expect(k5[1].high, closeTo(19.55, 1e-9), reason: '$tag K5 idx1 high');
            expect(k5[1].low, closeTo(expectedLowClose[end]![0], 1e-9),
                reason: '$tag K5 idx1 low');
            expect(k5[1].close, closeTo(expectedLowClose[end]![1], 1e-9),
                reason: '$tag K5 idx1 close');
            expect(k5[1].confirmX, end + 1, reason: '$tag K5 idx1 confirmX');

            // 全域连续性：K1..K6 都不允许空隙、重叠或零跨度。
            final allLayers = <String>[];
            for (var kn = 1; kn <= 6; kn++) {
              final units = track.poleUnitsOfLevel(kn);
              _expectContiguousNoZero(units, '$tag K$kn');
              allLayers.add('K$kn:${_spans(units)}');
            }
            baselineAll ??= allLayers.join(';');
            expect(allLayers.join(';'), baselineAll,
                reason: '$tag 四组合逐层单元跨度必须一致');
          }
        }
      }
    },
  );
}