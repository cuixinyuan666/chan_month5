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

void _expectNoOverlap(List<dynamic> units, String tag) {
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    expect(
      u.x1 < u.x2,
      isTrue,
      reason: '$tag zero/negative span ${u.idx}: ${u.x1}..${u.x2}',
    );
    if (i > 0) {
      final prev = units[i - 1];
      expect(
        u.x1 >= prev.x2,
        isTrue,
        reason:
            '$tag overlap ${prev.idx}:${prev.x1}..${prev.x2} -> '
            '${u.idx}:${u.x1}..${u.x2}',
      );
    }
  }
}

void _expectFourCombos(
  List<dynamic> bars,
  dynamic bundle,
  int end,
  void Function(DisplayTrackComputer track, String tag) verify,
) {
  for (final subWindow in [true, false]) {
    for (final segAsOf in [end, null]) {
      final tag = 'sub=$subWindow asOf=$segAsOf';
      final track = _track(
        bars,
        bundle,
        subWindow: subWindow,
        segAsOf: segAsOf,
      );
      verify(track, tag);
    }
  }
}

void main() {
  test(
    '601098 日线 idx3233–3240：K5 首框先重算再派生尾段，四组合全层同构',
    () async {
      final repo = RobotVerifyPaths.resolveRepoRoot(
        klineRoot: Directory.current.path,
      );
      if (repo == null) return;
      final path = _csvPath(repo, '601098');
      if (!File(path).existsSync()) return;
      final all = await KlineCacheStore.readBars(path);
      if (all == null) return;
      ChanBridge.instance.ensureInitialized();

      for (final end in [3233, 3234, 3237, 3238, 3239, 3240]) {
        if (all.length <= end) continue;
        final bars = all.sublist(0, end + 1);
        final bundle = ChanBridge.instance.buildKlineCombineBundle(
          bars,
          truncationCheck: true,
          earlyDynamicUnit: true,
          preFirstHighHigh: true,
        );
        _expectFourCombos(bars, bundle, end, (track, tag) {
          final frames = track.displayFrames(5);
          // 路线 A 包络口径（2026-12-25）：K4 结构输入随包络变化后，K5 首框 0..2251 TOP + 尾框
          // 2251..end UNKNOWN，派生单元由 3 根变 5 根。
          expect(frames.length, 2, reason: 'end=$end $tag K5 frame count');
          expect(
            frames
                .map((f) =>
                    '${f.x1}..${f.x2}:${f.fx}:${f.high}:${f.low}:${f.count}:${f.beforeFirstStandardFx}')
                .toList(),
            [
              '0..2251:TOP:33.15:10.06:3:true',
              '2251..$end:UNKNOWN:13.57:8.08:2:true',
            ],
            reason: 'end=$end $tag K5 frames',
          );

          final units = track.poleUnitsOfLevel(5);
          expect(
            units.map((u) => '${u.x1}..${u.x2}').toList(),
            ['0..1618', '1618..1932', '1932..2251', '2251..2617', '2617..$end'],
            reason: 'end=$end $tag K5 units',
          );
          _expectNoOverlap(units, 'end=$end $tag K5');
          expect(units[0].dir, 1, reason: 'end=$end $tag K5 idx0 dir');
          // 首根 idx=0 无影线包络口径（2026-12-25）：高/低=区间真实极值，开/收=两端极值。
          expect(units[0].open, closeTo(7.75, 1e-9), reason: 'end=$end $tag K5 idx0 open');
          expect(units[0].high, closeTo(33.15, 1e-9), reason: 'end=$end $tag K5 idx0 high');
          expect(units[0].low, closeTo(7.75, 1e-9), reason: 'end=$end $tag K5 idx0 low');
          expect(units[0].close, closeTo(33.15, 1e-9), reason: 'end=$end $tag K5 idx0 close');
          expect(units[1].dir, -1, reason: 'end=$end $tag K5 idx1 dir');
          expect(units[1].open, closeTo(33.15, 1e-9), reason: 'end=$end $tag K5 idx1 open');
          expect(units[1].high, closeTo(33.15, 1e-9), reason: 'end=$end $tag K5 idx1 high');
          expect(units[1].low, closeTo(10.06, 1e-9), reason: 'end=$end $tag K5 idx1 low');
          expect(units[1].close, closeTo(10.06, 1e-9), reason: 'end=$end $tag K5 idx1 close');
          expect(units[2].dir, 1, reason: 'end=$end $tag K5 idx2 dir');
          expect(units[2].open, closeTo(10.06, 1e-9), reason: 'end=$end $tag K5 idx2 open');
          expect(units[2].high, closeTo(13.57, 1e-9), reason: 'end=$end $tag K5 idx2 high');
          expect(units[2].low, closeTo(10.06, 1e-9), reason: 'end=$end $tag K5 idx2 low');
          expect(units[2].close, closeTo(13.57, 1e-9), reason: 'end=$end $tag K5 idx2 close');
          expect(units[3].dir, -1, reason: 'end=$end $tag K5 idx3 dir');
          expect(units[3].open, closeTo(13.57, 1e-9), reason: 'end=$end $tag K5 idx3 open');
          expect(units[3].high, closeTo(13.57, 1e-9), reason: 'end=$end $tag K5 idx3 high');
          expect(units[3].low, closeTo(8.08, 1e-9), reason: 'end=$end $tag K5 idx3 low');
          expect(units[3].close, closeTo(8.08, 1e-9), reason: 'end=$end $tag K5 idx3 close');
          expect(units[4].dir, 1, reason: 'end=$end $tag K5 idx4 dir');
          expect(units[4].open, closeTo(8.08, 1e-9), reason: 'end=$end $tag K5 idx4 open');
          expect(units[4].high, closeTo(16.27, 1e-9), reason: 'end=$end $tag K5 idx4 high');
          expect(units[4].low, closeTo(8.08, 1e-9), reason: 'end=$end $tag K5 idx4 low');
        });
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    '300418 日线全量 end2827：K3/K4 首框扩张后的旧冻结重叠清理',
    () async {
      final repo = RobotVerifyPaths.resolveRepoRoot(
        klineRoot: Directory.current.path,
      );
      if (repo == null) return;
      final path = _csvPath(repo, '300418');
      if (!File(path).existsSync()) return;
      final all = await KlineCacheStore.readBars(path);
      if (all == null || all.length < 2828) return;
      final end = all.length - 1;
      ChanBridge.instance.ensureInitialized();
      final bundle = ChanBridge.instance.buildKlineCombineBundle(
        all,
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      _expectFourCombos(all, bundle, end, (track, tag) {
        final k3Units = track.poleUnitsOfLevel(3);
        _expectNoOverlap(k3Units, '$tag K3');
        expect(
          '${k3Units[0].x1}..${k3Units[0].x2}',
          '0..86',
          reason: '$tag K3 idx0',
        );
        expect(
          '${k3Units[1].x1}..${k3Units[1].x2}',
          '86..128',
          reason: '$tag K3 idx1',
        );
        final k3Frames = track.displayFrames(3);
        expect(
          '${k3Frames.first.x1}..${k3Frames.first.x2}',
          '0..128',
          reason: '$tag K3 first frame span',
        );
        expect(k3Frames.first.fx, 'TOP', reason: '$tag K3 first frame fx');
        expect(k3Frames.first.count, 2, reason: '$tag K3 first frame count');

        final k4Units = track.poleUnitsOfLevel(4);
        _expectNoOverlap(k4Units, '$tag K4');
        expect(
          '${k4Units[0].x1}..${k4Units[0].x2}',
          '0..128',
          reason: '$tag K4 idx0',
        );
        expect(
          '${k4Units[1].x1}..${k4Units[1].x2}',
          '128..419',
          reason: '$tag K4 idx1',
        );
        final k4Frames = track.displayFrames(4);
        expect(
          '${k4Frames.first.x1}..${k4Frames.first.x2}',
          '0..419',
          reason: '$tag K4 first frame span',
        );
        expect(k4Frames.first.fx, 'TOP', reason: '$tag K4 first frame fx');
        expect(k4Frames.first.count, 2, reason: '$tag K4 first frame count');
      });
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    '000009 日线全量 end8452：K4/K5 首框扩张后的旧冻结重叠清理',
    () async {
      final repo = RobotVerifyPaths.resolveRepoRoot(
        klineRoot: Directory.current.path,
      );
      if (repo == null) return;
      final path = _csvPath(repo, '000009');
      if (!File(path).existsSync()) return;
      final all = await KlineCacheStore.readBars(path);
      if (all == null || all.length < 8453) return;
      final end = all.length - 1;
      ChanBridge.instance.ensureInitialized();
      final bundle = ChanBridge.instance.buildKlineCombineBundle(
        all,
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      _expectFourCombos(all, bundle, end, (track, tag) {
        final k4Units = track.poleUnitsOfLevel(4);
        _expectNoOverlap(k4Units, '$tag K4');
        expect(
          '${k4Units[0].x1}..${k4Units[0].x2}',
          '0..346',
          reason: '$tag K4 idx0',
        );
        expect(
          '${k4Units[1].x1}..${k4Units[1].x2}',
          '346..382',
          reason: '$tag K4 idx1',
        );
        final k4Frames = track.displayFrames(4);
        expect(
          '${k4Frames.first.x1}..${k4Frames.first.x2}',
          '0..1182',
          reason: '$tag K4 first frame span',
        );
        expect(k4Frames.first.count, 4, reason: '$tag K4 first frame count');

        final k5Units = track.poleUnitsOfLevel(5);
        _expectNoOverlap(k5Units, '$tag K5');
        expect(
          '${k5Units[0].x1}..${k5Units[0].x2}',
          '0..1182',
          reason: '$tag K5 idx0',
        );
        expect(
          '${k5Units[1].x1}..${k5Units[1].x2}',
          '1182..2224',
          reason: '$tag K5 idx1',
        );
        final k5Frames = track.displayFrames(5);
        expect(
          '${k5Frames.first.x1}..${k5Frames.first.x2}',
          '0..2224',
          reason: '$tag K5 first frame span',
        );
        expect(k5Frames.first.fx, 'TOP', reason: '$tag K5 first frame fx');
        expect(k5Frames.first.count, 2, reason: '$tag K5 first frame count');
        expect(
          k5Frames.first.low,
          closeTo(2.57, 1e-9),
          reason: '$tag K5 first frame low',
        );
      });
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
