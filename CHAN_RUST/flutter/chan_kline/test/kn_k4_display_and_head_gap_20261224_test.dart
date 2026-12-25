import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/chart_view_compute.dart';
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

String _framesTag(List<dynamic> frames) => frames
    .map((f) =>
        '${f.x1}..${f.x2}:${f.fx}:h=${f.high}:l=${f.low}:c=${f.count}:pre=${f.beforeFirstStandardFx}')
    .join('|');

String _unitsTag(List<dynamic> units) => units
    .map((u) =>
        'i${u.idx}:${u.x1}..${u.x2}:d=${u.dir}:o=${u.open}:h=${u.high}:l=${u.low}:c=${u.close}:cx=${u.confirmX}')
    .join('|');

void _expectContiguousUnits(List<dynamic> units, String tag) {
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    expect(u.x1 < u.x2, isTrue,
        reason: '$tag zero/negative span ${u.idx}: ${u.x1}..${u.x2}');
    if (i > 0) {
      final prev = units[i - 1];
      expect(u.x1, prev.x2,
          reason: '$tag gap/overlap ${prev.idx}:${prev.x1}..${prev.x2} -> '
              '${u.idx}:${u.x1}..${u.x2}');
    }
  }
}

void main() {
  test(
    '300949 日线 idx466–539：K4 首条构建虚线、首框锚点取价与空隙补腿四组合一致',
    () async {
      final repo = RobotVerifyPaths.resolveRepoRoot(
        klineRoot: Directory.current.path,
      );
      if (repo == null) return;
      final path = _csvPath(repo, '300949');
      if (!File(path).existsSync()) return;
      final all = await KlineCacheStore.readBars(path);
      if (all == null || all.length <= 539) return;
      ChanBridge.instance.ensureInitialized();

      final expectedFrames = <int, String>{
        466: '0..466:UNKNOWN:h=143.0:l=52.58:c=2:pre=true',
        467: '0..405:TOP:h=143.0:l=52.58:c=2:pre=true|'
            '405..467:UNKNOWN:h=38.8:l=28.51:c=1:pre=true',
        503: '0..405:TOP:h=143.0:l=52.58:c=2:pre=true|'
            '405..503:UNKNOWN:h=44.0:l=28.51:c=1:pre=true',
        504: '0..405:TOP:h=143.0:l=52.58:c=2:pre=true|'
            '405..504:UNKNOWN:h=44.0:l=28.51:c=1:pre=true',
        538: '0..405:TOP:h=143.0:l=52.58:c=2:pre=false|'
            '405..526:BOTTOM:h=44.0:l=28.51:c=2:pre=false|'
            '526..538:UNKNOWN:h=52.2:l=30.5:c=1:pre=false',
        539: '0..405:TOP:h=143.0:l=52.58:c=2:pre=false|'
            '405..526:BOTTOM:h=44.0:l=28.51:c=2:pre=false|'
            '526..539:UNKNOWN:h=52.2:l=30.5:c=1:pre=false',
      };
      final expectedSpans = <int, String>{
        466: 'i0:0..65|i1:65..466',
        467: 'i0:0..65|i1:65..405|i2:405..467',
        503: 'i0:0..65|i1:65..405|i2:405..503',
        504: 'i0:0..65|i1:65..405|i2:405..504',
        538: 'i0:0..65|i1:65..405|i2:405..468|i3:468..526|i4:526..538',
        539: 'i0:0..65|i1:65..405|i2:405..468|i3:468..526|i4:526..539',
      };
      for (final end in expectedFrames.keys) {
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
            final track = _track(
              bars,
              bundle,
              subWindow: subWindow,
              segAsOf: segAsOf,
            );
            final frames = track.displayFrames(4);
            final units = track.poleUnitsOfLevel(4);
            expect(_framesTag(frames), expectedFrames[end],
                reason: '$tag K4 frames');
            expect(
              units.map((u) => 'i${u.idx}:${u.x1}..${u.x2}').join('|'),
              expectedSpans[end],
              reason: '$tag K4 units',
            );
            _expectContiguousUnits(units, '$tag K4');
            if (end >= 504) {
              final u1 = units[1];
              expect(u1.open, closeTo(143.0, 1e-9),
                  reason: '$tag K4 idx1 open');
              expect(u1.high, closeTo(143.0, 1e-9),
                  reason: '$tag K4 idx1 high');
              expect(u1.low, closeTo(28.51, 1e-9),
                  reason: '$tag K4 idx1 low');
              expect(u1.close, closeTo(28.51, 1e-9),
                  reason: '$tag K4 idx1 close');
            }
            if (end == 538) {
              expect(units[2].close, closeTo(44.0, 1e-9),
                  reason: '$tag K4 idx2 close');
              expect(units[4].close, closeTo(48.6, 1e-9),
                  reason: '$tag K4 idx4 close');
            }
            if (end == 539) {
              expect(units[2].close, closeTo(44.0, 1e-9),
                  reason: '$tag K4 idx2 close');
              expect(units[2].confirmX, 539,
                  reason: '$tag K4 idx2 confirmX');
              expect(units[4].close, closeTo(41.75, 1e-9),
                  reason: '$tag K4 idx4 close');
            }
            if (end >= 504) {
              // 全层同构联动：父层 K4 修正后 K5 不得再出现 405..405 零跨度单元。
              final k5 = track.poleUnitsOfLevel(5);
              expect(
                k5.map((u) => '${u.x1}..${u.x2}').toList(),
                ['0..405', '405..$end'],
                reason: '$tag K5 units',
              );
              _expectContiguousUnits(k5, '$tag K5');
              expect(track.displayFrames(5).length, 1,
                  reason: '$tag K5 单框');
            }

            // 画线通道：首分型前只依赖展示轨两框，不能等结构层 bundle。
            final structureAllowed = levelLineDrawAllowed(
              levels: bundle.levels,
              barFeatures: bundle.barFeatures,
              level: 4,
              asOf: end,
            );
            final preFirstAllowed = preFirstDisplayLinesAllowed(
              displayFrames: frames,
              earlyDynamicUnit: true,
            );
            if (end == 467) {
              expect(bundleAtStructureLevel(bundle.levels, 4), isNull,
                  reason: '$tag K4 bundle 尚未生成');
              expect(structureAllowed, isFalse,
                  reason: '$tag structure gate false');
            }
            if (end == 503) {
              // 路线 A 包络口径（2026-12-25）：K4 bundle 在 end=503 已生成。
              expect(bundleAtStructureLevel(bundle.levels, 4), isNotNull,
                  reason: '$tag 包络口径后 K4 bundle 已生成');
              expect(structureAllowed, isTrue,
                  reason: '$tag structure gate true');
            }
            if (end == 467 || end == 503) {
              expect(preFirstAllowed, isTrue,
                  reason: '$tag preFirst display gate true');
            }
            if (end == 466) {
              expect(preFirstAllowed, isFalse,
                  reason: '$tag 单框不画线');
            }
            final lines = computeDisplayBuildingLines(
              bars: bars.cast(),
              asOf: end,
              virtualUnits: const [],
              frozenIdx: const {},
              displayFrames: frames,
              poleUnits: units,
              refineUnitEndpointToFirstBar: true,
            );
            if (end == 466) {
              expect(lines, isEmpty, reason: '$tag 单框无线');
            }
            if (end == 467 || end == 503) {
              expect(lines.length, 1, reason: '$tag K4 首条构建虚线');
              final l = lines.single;
              expect(l.asSolid, isFalse, reason: '$tag 首条应虚线');
              expect(l.isOpenTip, isTrue, reason: '$tag 开口尖端');
              expect(l.begin.barIdx, 0, reason: '$tag 起点根');
              expect(l.begin.price, closeTo(143.0, 1e-9),
                  reason: '$tag 起点价');
              expect(l.end.barIdx, 405, reason: '$tag 终点根');
              expect(l.end.price, closeTo(28.51, 1e-9),
                  reason: '$tag 终点价');
            }
            if (end == 538 || end == 539) {
              expect(lines.length, 2, reason: '$tag K4 实线+虚线');
              expect(lines[0].asSolid, isTrue, reason: '$tag 首段实线');
              expect(lines[0].isOpenTip, isFalse, reason: '$tag 首段非开口');
              expect(lines[1].asSolid, isFalse, reason: '$tag 末段虚线');
              expect(lines[1].isOpenTip, isTrue, reason: '$tag 末段开口');
            }
            }
        }
      }
      final src = File('lib/widgets/kline_chart.dart').readAsStringSync();
      expect(src.contains('preFirstDisplayLinesAllowed('), isTrue,
          reason: '画线闸门必须调用共享首分型前判断');
      expect(src.contains('_drawBuildingLevelLine('), isTrue);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}