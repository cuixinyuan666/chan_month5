import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/display_track_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:chan_kline/robot_verify/robot_verify_paths.dart';
import 'package:flutter_test/flutter_test.dart';

/// 路线 A（2026-12-25 用户确认 · 全层同构）：
/// Kn 已确认单元（含展示轨按父层极点派生的已确认子单元）开/收取起/终极点价，
/// 高/低取起终点价包络，不扫区间真实极值；相邻已确认单元至少共享一端（high 或 low 相等）。
String _csvPath(String repo, String code) =>
    '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}.kline_cache'
    '${Platform.pathSeparator}v2${Platform.pathSeparator}$code'
    '${Platform.pathSeparator}1d__src-protocol__mode-native__ft-0__fb-0__full.csv';

void main() {
  test(
    '路线 A：正式分型阶段展示轨已确认单元满足起终点包络且相邻共享端点（四组合全层）',
    () async {
      final repo = RobotVerifyPaths.resolveRepoRoot(
        klineRoot: Directory.current.path,
      );
      if (repo == null) return;
      ChanBridge.instance.ensureInitialized();
      const cases = <String, int>{
        '601098': 3240,
        '000009': 1192,
        '300949': 539,
      };
      for (final entry in cases.entries) {
        final path = _csvPath(repo, entry.key);
        if (!File(path).existsSync()) continue;
        final all = await KlineCacheStore.readBars(path);
        if (all == null || all.length <= entry.value) continue;
        final end = entry.value;
        final bars = all.sublist(0, end + 1);
        final bundle = ChanBridge.instance.buildKlineCombineBundle(
          bars,
          truncationCheck: true,
          earlyDynamicUnit: true,
          preFirstHighHigh: true,
        );
        for (final subWindow in [true, false]) {
          for (final segAsOf in [end, null]) {
            final tag = '${entry.key} end=$end sub=$subWindow asOf=$segAsOf';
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
            var checked = 0;
            for (var kn = 1; kn <= 6; kn++) {
              final frames = track.displayFrames(kn);
              if (frames.isEmpty) continue;
              // 本节只管正式分型阶段；首分型前动态链按各自既定口径。
              if (frames.first.beforeFirstStandardFx) continue;
              final units = track.poleUnitsOfLevel(kn);
              for (final u in units) {
                if (u.idx == 0 || u.confirmX > end) continue;
                if (u.dir > 0) {
                  expect(u.open, closeTo(u.low, 1e-9),
                      reason: '$tag K$kn idx${u.idx} 上升段 open=low');
                  expect(u.close, closeTo(u.high, 1e-9),
                      reason: '$tag K$kn idx${u.idx} 上升段 close=high');
                } else {
                  expect(u.open, closeTo(u.high, 1e-9),
                      reason: '$tag K$kn idx${u.idx} 下降段 open=high');
                  expect(u.close, closeTo(u.low, 1e-9),
                      reason: '$tag K$kn idx${u.idx} 下降段 close=low');
                }
                checked++;
              }
              for (var i = 1; i < units.length; i++) {
                final a = units[i - 1];
                final b = units[i];
                if (a.confirmX > end || b.confirmX > end) continue;
                final share = (a.high - b.high).abs() < 1e-9 ||
                    (a.low - b.low).abs() < 1e-9;
                expect(
                  share,
                  isTrue,
                  reason: '$tag K$kn 相邻已确认单元未共享端点: '
                      'idx${a.idx}[${a.open}/${a.high}/${a.low}/${a.close}] -> '
                      'idx${b.idx}[${b.open}/${b.high}/${b.low}/${b.close}]',
                );
              }
            }
            expect(checked, greaterThan(0), reason: '$tag 应检查到已确认单元');
          }
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}