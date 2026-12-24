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

void main() {
  test(
    '601098 日线 idx135/136：K1/K2/K3 尾段收盘跟随 K0 最新收盘，K3 合框不变',
    () async {
      final repo = RobotVerifyPaths.resolveRepoRoot(
        klineRoot: Directory.current.path,
      );
      if (repo == null) return;
      final path = _csvPath(repo, '601098');
      if (!File(path).existsSync()) return;
      final all = await KlineCacheStore.readBars(path);
      if (all == null || all.length <= 136) return;
      ChanBridge.instance.ensureInitialized();

      final expected = <int, ({double close, double k3Low})>{
        135: (close: 10.65, k3Low: 10.61),
        136: (close: 10.50, k3Low: 10.34),
      };
      for (final end in expected.keys) {
        final bars = all.sublist(0, end + 1);
        final bundle = ChanBridge.instance.buildKlineCombineBundle(
          bars,
          truncationCheck: true,
          earlyDynamicUnit: true,
          preFirstHighHigh: true,
        );
        final exp = expected[end]!;
        for (final subWindow in [true, false]) {
          for (final segAsOf in [end, null]) {
            final tag = 'end=$end sub=$subWindow asOf=$segAsOf';
            final track = _track(
              bars,
              bundle,
              subWindow: subWindow,
              segAsOf: segAsOf,
            );
            for (final kn in [1, 2, 3]) {
              final units = track.poleUnitsOfLevel(kn);
              expect(units, isNotEmpty, reason: '$tag K$kn units');
              expect(
                units.last.close,
                closeTo(exp.close, 1e-9),
                reason: '$tag K$kn 尾段收盘必须跟随 K0 最新收盘',
              );
              expect(
                units.last.close >= units.last.low &&
                    units.last.close <= units.last.high,
                isTrue,
                reason: '$tag K$kn 收盘必须在高低内',
              );
            }

            final k3 = track.poleUnitsOfLevel(3);
            expect(k3.length, 4, reason: '$tag K3 unit count');
            expect('${k3.last.x1}..${k3.last.x2}', '117..$end',
                reason: '$tag K3 最后单元跨度');
            expect(k3.last.dir, -1, reason: '$tag K3 最后单元方向');
            expect(k3.last.open, closeTo(11.68, 1e-9),
                reason: '$tag K3 最后单元开盘');
            expect(k3.last.high, closeTo(11.68, 1e-9),
                reason: '$tag K3 最后单元高点');
            expect(k3.last.low, closeTo(exp.k3Low, 1e-9),
                reason: '$tag K3 最后单元低点');
            expect(k3.last.confirmX, end + 1,
                reason: '$tag K3 最后单元 confirmX');

            final k3Frames = track.displayFrames(3);
            expect(
              k3Frames
                  .map((f) => '${f.x1}..${f.x2}:${f.fx}:${f.high}:${f.low}:${f.count}:pre=${f.beforeFirstStandardFx}')
                  .toList(),
              end == 135
                  ? [
                      '0..64:TOP:15.18:11.7:2:pre=true',
                      '64..135:UNKNOWN:11.68:10.58:2:pre=true',
                    ]
                  : [
                      '0..64:TOP:15.18:11.7:2:pre=true',
                      '64..117:UNKNOWN:11.81:10.58:1:pre=true',
                      '117..136:UNKNOWN:11.68:10.34:1:pre=true',
                    ],
              reason: '$tag K3 合并框（包含合并/跌破拆框）必须保持既定口径',
            );
          }
        }
      }
    },
  );
}