import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/display_track_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:chan_kline/robot_verify/robot_verify_paths.dart';
import 'package:flutter_test/flutter_test.dart';

/// 300418 日线 K0 idx=31（0 起算）：K1 首框 0..26 TOP 的极点在框内 12@85，
/// 不在首框右沿 26；K2 首框合成单元之后的 idx=1 必须以该极点 85 起价，
/// 不能退回 anchor.close=66.61。全层同构（共享展示轨尾段同步），
/// 单图/分窗 × 步进/十字线四组合一致，且下一根 idx=32 冻结时不跳变。
void main() {
  test('300418 日线 idx31：K2 idx1 起价取首框极点 85，四组合全层同构', () async {
    final repo = RobotVerifyPaths.resolveRepoRoot(
      klineRoot: Directory.current.path,
    );
    if (repo == null) return;
    final path = '$repo${Platform.pathSeparator}a_Data'
        '${Platform.pathSeparator}.kline_cache${Platform.pathSeparator}v2'
        '${Platform.pathSeparator}300418'
        '${Platform.pathSeparator}1d__src-protocol__mode-native__ft-0__fb-0__full.csv';
    if (!File(path).existsSync()) return;
    final all = await KlineCacheStore.readBars(path);
    if (all == null || all.length <= 32) return;

    ChanBridge.instance.ensureInitialized();
    for (final barsEnd in [31, 32]) {
      final bars = all.sublist(0, barsEnd + 1);
      final bundle = ChanBridge.instance.buildKlineCombineBundle(
        bars,
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      for (final subWindow in [true, false]) {
        for (final segAsOf in [barsEnd, null]) {
          final track = DisplayTrackComputer(
            bars: bars,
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
          final tag = 'end=$barsEnd sub=$subWindow asOf=$segAsOf';

          // K1 父层：首框 0..26 TOP 极点 12@85，右组 26..30 BOTTOM 极点 28@61.5。
          final k1Frames = track.displayFrames(1);
          expect(
            k1Frames.map((f) => '${f.x1}..${f.x2}:${f.fx}').toList(),
            ['0..26:TOP', '26..30:BOTTOM', '30..$barsEnd:UNKNOWN'],
            reason: '$tag K1 frames',
          );
          expect(k1Frames.first.high, closeTo(85.0, 1e-9),
              reason: '$tag K1 first frame high');

          final units = track.poleUnitsOfLevel(2);
          expect(units.length, 3, reason: '$tag K2 unit count');
          for (final u in units) {
            expect(u.x1 < u.x2, isTrue,
                reason: '$tag zero-span K2 unit ${u.idx}: ${u.x1}..${u.x2}');
          }
          expect('${units[0].x1}..${units[0].x2}', '0..26',
              reason: '$tag K2 idx0 span');
          expect(units[0].high, closeTo(85.0, 1e-9),
              reason: '$tag K2 idx0 high');

          final second = units[1];
          expect(second.idx, 1, reason: '$tag K2 idx1');
          expect('${second.x1}..${second.x2}', '26..28',
              reason: '$tag K2 idx1 span');
          expect(second.dir, -1, reason: '$tag K2 idx1 dir');
          expect(second.open, closeTo(85.0, 1e-9),
              reason: '$tag K2 idx1 open from first-frame pole');
          expect(second.high, closeTo(85.0, 1e-9),
              reason: '$tag K2 idx1 high');
          expect(second.low, closeTo(61.5, 1e-9), reason: '$tag K2 idx1 low');
          // 路线 A 包络口径（2026-12-25）：K1 已确认段收盘=终点极点价，
          // K2 idx1 跟随的上一层最新收盘随之定在 61.5（原 barsEnd=32 时为 63.3）。
          expect(second.close, closeTo(61.5, 1e-9),
              reason: '$tag K2 idx1 close');
          expect(second.confirmX, barsEnd == 31 ? 28 : 32,
              reason: '$tag K2 idx1 confirmX');

          final frames = track.displayFrames(2);
          expect(frames.length, 1, reason: '$tag K2 frame count');
          final f = frames.single;
          expect('${f.x1}..${f.x2}', '0..$barsEnd', reason: '$tag K2 frame span');
          expect(f.fx, 'UNKNOWN', reason: '$tag K2 frame fx');
          expect(f.high, closeTo(85.0, 1e-9), reason: '$tag K2 frame high');
          expect(f.low, closeTo(61.5, 1e-9), reason: '$tag K2 frame low');
          expect(f.count, 3, reason: '$tag K2 frame count');
        }
      }
    }
  });
}