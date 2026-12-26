import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/display_track_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:chan_kline/robot_verify/robot_verify_paths.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2026-12-26 300418 日线回归：
/// 1) K0 idx=13：K1 idx=1 为 [12..13] (85.00→67.56)，不再误判为与 K1 idx=0 四价相同；
/// 2) K0 idx=13：K2 十字快照已有 idx=0 [0..13] (24.36/85.00/24.36/85.00) 且 confirmX=14 > 13（动态）；
/// 3) K0 idx=27：K2 idx=0 确认并缩回 tpole=12（H/L 仍扫 [0..26]），idx=1 从 12 起笔 [12..27] (85.00→60.80)。
void main() {
  test('300418 日线 K0 idx=13/27 四组合全层同构', () async {
    final repo = RobotVerifyPaths.resolveRepoRoot(
      klineRoot: Directory.current.path,
    );
    if (repo == null) return;
    final path =
        '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}.kline_cache'
        '${Platform.pathSeparator}v2${Platform.pathSeparator}300418'
        '${Platform.pathSeparator}1d__src-protocol__mode-native__ft-0__fb-0__full.csv';
    if (!File(path).existsSync()) return;
    ChanBridge.instance.ensureInitialized();
    final all = await KlineCacheStore.readBars(path);
    if (all == null || all.length <= 28) return;

    // idx=13
    {
      final bars = all.sublist(0, 14);
      final bundle = ChanBridge.instance.buildKlineCombineBundle(
        bars,
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      final snapK2 = bundle.barFeatures[13].levels[1];
      expect(snapK2.unitIdx, 0);
      expect([snapK2.unitX1, snapK2.unitX2], [0, 13]);
      expect(snapK2.unitLow, closeTo(24.36, 1e-9));
      expect(snapK2.unitHigh, closeTo(85.00, 1e-9));

      for (final subWindow in [true, false]) {
        for (final segAsOf in [13, null]) {
          final tag = 'end=13 sub=$subWindow asOf=$segAsOf';
          final track = DisplayTrackComputer(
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
          final k1 = track.unitViewsForLevel(0);
          expect(k1.length, 2, reason: tag);
          expect([k1[0].bar.x1, k1[0].bar.x2], [0, 12], reason: tag);
          expect([k1[1].bar.x1, k1[1].bar.x2], [12, 13], reason: tag);
          expect(k1[1].bar.open, closeTo(85.00, 1e-9), reason: tag);
          expect(k1[1].bar.low, closeTo(67.56, 1e-9), reason: tag);
          expect(k1[1].bar.close, closeTo(67.56, 1e-9), reason: tag);

          final k2 = track.unitViewsForLevel(1);
          expect(k2.length, 1, reason: tag);
          expect([k2[0].bar.x1, k2[0].bar.x2], [0, 13], reason: tag);
          expect(k2[0].bar.confirmX, greaterThan(13), reason: '$tag dynamic');
        }
      }
    }

    // idx=27
    {
      final bars = all.sublist(0, 28);
      final bundle = ChanBridge.instance.buildKlineCombineBundle(
        bars,
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      for (final subWindow in [true, false]) {
        for (final segAsOf in [27, null]) {
          final tag = 'end=27 sub=$subWindow asOf=$segAsOf';
          final track = DisplayTrackComputer(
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
          final k2 = track.unitViewsForLevel(1);
          expect(k2.length, 2, reason: tag);
          expect([k2[0].bar.x1, k2[0].bar.x2], [0, 12], reason: tag);
          expect(k2[0].bar.confirmX, lessThanOrEqualTo(27), reason: tag);
          expect(k2[0].bar.low, closeTo(24.36, 1e-9), reason: tag);
          expect(k2[0].bar.high, closeTo(85.00, 1e-9), reason: tag);

          expect([k2[1].bar.x1, k2[1].bar.x2], [12, 27], reason: tag);
          expect(k2[1].bar.confirmX, greaterThan(27), reason: tag);
          expect(k2[1].bar.open, closeTo(85.00, 1e-9), reason: tag);
          expect(k2[1].bar.high, closeTo(85.00, 1e-9), reason: tag);
          expect(k2[1].bar.low, closeTo(60.80, 1e-9), reason: tag);
          expect(k2[1].bar.close, closeTo(60.80, 1e-9), reason: tag);
        }
      }
    }
  });
}
