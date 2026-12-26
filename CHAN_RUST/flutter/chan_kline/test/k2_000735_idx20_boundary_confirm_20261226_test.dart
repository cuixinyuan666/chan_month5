import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/display_track_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:chan_kline/robot_verify/robot_verify_paths.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2026-12-26 选项 A 回归：000735 日线 K0 idx=20，K1 展示框 [17..19] 已盖 BOTTOM 章
/// （极点 17@10.41 落在 K2 idx=0 右沿 anchor.x2=17），展示轨四组合须立即将
/// K2 idx=1 派生为已确认 [17..19] (13.75→10.41) 并生出动态 K2 idx=2 [19..20] (10.41→11.89)。
void main() {
  test('000735 日线 K0 idx=20/21/22：K2 idx=1 在 idx=20 即转确认且 idx=2 出生（四组合一致）', () async {
    final repo = RobotVerifyPaths.resolveRepoRoot(
      klineRoot: Directory.current.path,
    );
    if (repo == null) return;
    final path =
        '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}.kline_cache'
        '${Platform.pathSeparator}v2${Platform.pathSeparator}000735'
        '${Platform.pathSeparator}1d__src-protocol__mode-native__ft-0__fb-0__full.csv';
    if (!File(path).existsSync()) return;
    ChanBridge.instance.ensureInitialized();
    final all = await KlineCacheStore.readBars(path);
    if (all == null || all.length <= 28) return;

    for (final end in [20, 21, 22]) {
      final bars = all.sublist(0, end + 1);
      final bundle = ChanBridge.instance.buildKlineCombineBundle(
        bars,
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      for (final subWindow in [true, false]) {
        for (final segAsOf in [end, null]) {
          final tag = 'end=$end sub=$subWindow asOf=$segAsOf';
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
          final k1Frames = track.displayFrames(1);
          expect(k1Frames.length, greaterThanOrEqualTo(2), reason: tag);
          expect(k1Frames[1].fx, 'BOTTOM', reason: '$tag K1 frame1 BOTTOM');

          final k2Views = track.unitViewsForLevel(1);
          expect(k2Views.length, 3, reason: '$tag K2 应有 idx=0/1/2');
          expect(k2Views[0].bar.confirmX, lessThanOrEqualTo(end), reason: '$tag idx0 confirmed');
          expect(k2Views[1].bar.confirmX, lessThanOrEqualTo(end), reason: '$tag idx1 confirmed');
          expect(k2Views[2].bar.confirmX, greaterThan(end), reason: '$tag idx2 dynamic');

          final u0 = k2Views[0].bar;
          final u1 = k2Views[1].bar;
          final u2 = k2Views[2].bar;
          // 2026-12-26 tpole 调节口径：K1 首框 [0..17] 极点在 9（tpole > hx1），
          // idx=0 缩回 [0..9]、idx=1 为 [9..17] (13.75→10.41)、idx=2 为 [17..end]。
          expect([u0.x1, u0.x2], [0, 9], reason: tag);
          expect([u1.x1, u1.x2], [9, 17], reason: tag);
          expect(u1.open, closeTo(13.75, 1e-9), reason: tag);
          expect(u1.high, closeTo(13.75, 1e-9), reason: tag);
          expect(u1.low, closeTo(10.41, 1e-9), reason: tag);
          expect(u1.close, closeTo(10.41, 1e-9), reason: tag);

          expect([u2.x1, u2.x2], [17, end], reason: tag);
          expect(u2.open, closeTo(10.41, 1e-9), reason: tag);
          expect(u2.low, closeTo(10.41, 1e-9), reason: tag);
          expect(u2.high, closeTo(end == 20 ? 11.89 : 12.46, 1e-9), reason: tag);
          expect(u2.close, closeTo(end == 20 ? 11.89 : 12.46, 1e-9), reason: tag);
        }
      }
    }
  });
}
