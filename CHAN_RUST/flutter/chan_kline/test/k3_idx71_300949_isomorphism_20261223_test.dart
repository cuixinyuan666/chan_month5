import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/compute/display_track_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/k1_bar.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:chan_kline/robot_verify/robot_verify_paths.dart';
import 'package:flutter_test/flutter_test.dart';

/// 300949 日线 K0 idx=71（全量加载/前缀 72 根）：
/// K3 冻结单元右端 47 恰好对齐父层 K2 末尾盖章极点 47。
/// 共享展示轨派生必须统一给出 0..71 UNKNOWN h143 l52.58 count=2，
/// 不得出现 47..47 零跨度鬼单元，也不得在单图步进下退化成 l52.65。
void main() {
  test('300949 日线 idx71：K3 合并框/单元/连线四组合全层同构', () async {
    final repo = RobotVerifyPaths.resolveRepoRoot(
      klineRoot: Directory.current.path,
    );
    if (repo == null) return;
    final candidates = <String>[
      '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}.kline_cache'
          '${Platform.pathSeparator}v2${Platform.pathSeparator}300949'
          '${Platform.pathSeparator}1d__src-protocol__mode-native__ft-0__fb-0__full.csv',
      '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}.kline_cache'
          '${Platform.pathSeparator}300949'
          '${Platform.pathSeparator}1d__src-protocol__mode-native__ft-0__fb-0__full.csv',
    ];
    String? path;
    for (final c in candidates) {
      if (File(c).existsSync()) {
        path = c;
        break;
      }
    }
    if (path == null) return;
    final all = await KlineCacheStore.readBars(path);
    if (all == null || all.length <= 71) return;
    final bars = all.sublist(0, 72);
    ChanBridge.instance.ensureInitialized();
    final bundle = ChanBridge.instance.buildKlineCombineBundle(
      bars,
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );

    for (final subWindow in [true, false]) {
      for (final segAsOf in [71, null]) {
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
        final tag = 'sub=$subWindow asOf=$segAsOf';
        final frames = track.displayFrames(3);
        expect(frames.length, 1, reason: '$tag K3 frame count');
        final f = frames.single;
        expect('${f.x1}..${f.x2}', '0..71', reason: '$tag span');
        expect(f.fx, 'UNKNOWN', reason: '$tag fx');
        expect(f.high, 143.0, reason: '$tag high');
        expect(f.low, 52.58, reason: '$tag low');
        expect(f.count, 2, reason: '$tag count');
        expect(f.beforeFirstStandardFx, isTrue, reason: '$tag pre');

        final units = track.poleUnitsOfLevel(3);
        expect(units.length, 2, reason: '$tag K3 unit count');
        for (final u in units) {
          expect(u.x1 < u.x2, isTrue,
              reason: '$tag zero-span unit ${u.idx}: ${u.x1}..${u.x2}');
        }
        expect('${units.first.x1}..${units.first.x2}', '0..47');
        expect('${units.last.x1}..${units.last.x2}', '47..71');
        expect(units.last.open, 52.58, reason: '$tag tail open');
        expect(units.last.high, 57.38, reason: '$tag tail high');
        expect(units.last.low, 52.58, reason: '$tag tail low');
        // 尾段收盘跟随上一层（K2）展示轨最新单元收盘，夹在高低内。
        final k2Units = track.poleUnitsOfLevel(2);
        expect(units.last.close, k2Units.last.close,
            reason: '$tag tail close');
        expect(units.last.close >= units.last.low &&
                units.last.close <= units.last.high,
            isTrue,
            reason: '$tag tail close in range');

        // K2 既有正确结果保持不变，且同样不得出现零跨度单元。
        final k2Frames = track.displayFrames(2);
        expect(
          k2Frames
              .map((e) => '${e.x1}..${e.x2}:${e.fx}')
              .toList(),
          ['0..47:TOP', '47..55:BOTTOM', '55..71:UNKNOWN'],
          reason: '$tag K2 frames regression',
        );
        expect(k2Units.map((u) => '${u.x1}..${u.x2}').toList(),
            ['0..10', '10..47', '47..53', '53..55', '55..65', '65..71'],
            reason: '$tag K2 units regression');

        final lines = linesFromStampedFrames(
          bars: bars,
          asOf: 71,
          frames: frames,
          virtualUnits: units,
          frozenIdx: {
            for (final u in units)
              if (u.confirmX <= 71) u.idx,
          },
          poleUnits: units,
          refineUnitEndpointToFirstBar: true,
        );
        expect(lines.length, 0, reason: '$tag K3 lines');
      }
    }

    // asOf 早于 K3 首确认（confirmX=54）时，不得提前带出未来冻结单元。
    final early = DisplayTrackComputer(
      bars: bars,
      levels: bundle.levels,
      barFeatures: bundle.barFeatures,
      combineFrames: bundle.frames,
      k1CombineFrames: bundle.k1CombineFrames,
      segAsOf: 50,
      subWindow: true,
      earlyDynamicUnit: true,
      preFirstFractalMode: PreFirstFractalMode.highHigh,
      truncationCheck: true,
    );
    for (final u in early.poleUnitsOfLevel(3)) {
      // 动态尾段 confirmX=asOf+1 是构建中标记；x2 不得越过 asOf。
      expect(u.x2 <= 50, isTrue, reason: 'asOf=50 leak x2=${u.x2}');
      expect(u.x1 < u.x2, isTrue,
          reason: 'asOf=50 zero-span ${u.x1}..${u.x2}');
      expect('${u.x1}..${u.x2}' == '0..47', isFalse,
          reason: 'asOf=50 提前带出未来冻结单元 0..47');
    }
  });

  test('300949 日线 idx72：K3 重叠单元合并，idx1=47..72 动态尾段', () async {
    final repo = RobotVerifyPaths.resolveRepoRoot(
      klineRoot: Directory.current.path,
    );
    if (repo == null) return;
    final path = '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}'
        '.kline_cache${Platform.pathSeparator}v2${Platform.pathSeparator}300949'
        '${Platform.pathSeparator}1d__src-protocol__mode-native__ft-0__fb-0__full.csv';
    if (!File(path).existsSync()) return;
    final all = await KlineCacheStore.readBars(path);
    if (all == null || all.length <= 72) return;
    final bars = all.sublist(0, 73);
    ChanBridge.instance.ensureInitialized();
    final bundle = ChanBridge.instance.buildKlineCombineBundle(
      bars,
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );
    final k3Raw = bundle.levels.firstWhere((l) => l.level == 2);
    expect(k3Raw.unitBars.map((u) => '${u.x1}..${u.x2}').toList(), ['0..47'],
        reason: 'K3 原始冻结单元不得再产出 47..47 重叠鬼单元');

    for (final subWindow in [true, false]) {
      for (final segAsOf in [72, null]) {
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
        final tag = 'sub=$subWindow asOf=$segAsOf';
        final frames = track.displayFrames(3);
        expect(frames.length, 1, reason: '$tag K3 frame count');
        final f = frames.single;
        expect('${f.x1}..${f.x2}', '0..72', reason: '$tag span');
        expect(f.fx, 'UNKNOWN', reason: '$tag fx');
        expect(f.high, 143.0, reason: '$tag high');
        expect(f.low, 52.58, reason: '$tag low');
        expect(f.count, 2, reason: '$tag count');
        expect(f.beforeFirstStandardFx, isTrue, reason: '$tag pre');

        final units = track.poleUnitsOfLevel(3);
        expect(units.map((u) => '${u.x1}..${u.x2}').toList(),
            ['0..47', '47..72'],
            reason: '$tag K3 units');
        for (final u in units) {
          expect(u.x1 < u.x2, isTrue,
              reason: '$tag zero-span unit ${u.idx}: ${u.x1}..${u.x2}');
        }
        final tail = units.last;
        expect(tail.idx, 1, reason: '$tag idx1');
        expect(tail.open, 52.58, reason: '$tag idx1 open');
        expect(tail.high, 57.38, reason: '$tag idx1 high');
        expect(tail.low, 52.58, reason: '$tag idx1 low');
        expect(tail.close, 54.88, reason: '$tag idx1 close');
        expect(tail.confirmX, 73, reason: '$tag idx1 confirmX');

        final lines = linesFromStampedFrames(
          bars: bars,
          asOf: 72,
          frames: frames,
          virtualUnits: units,
          frozenIdx: {
            for (final u in units)
              if (u.confirmX <= 72) u.idx,
          },
          poleUnits: units,
          refineUnitEndpointToFirstBar: true,
        );
        expect(lines.length, 0, reason: '$tag K3 lines');
      }
    }
  });

  test('boxedFirstFractalCandleBars：重合单元丢弃，不裁出零跨度单元', () {
    final bars = <KlineBar>[
      for (var i = 0; i < 4; i++)
        KlineBar(
          idx: i,
          timeMs: i,
          timeText: '$i',
          open: 10.0 + i,
          high: 11.0 + i,
          low: 9.0 + i,
          close: 10.5 + i,
          volume: 1,
          amount: 1,
        ),
    ];
    final units = <K1Bar>[
      K1Bar(
          idx: 0,
          dir: 1,
          x1: 0,
          x2: 0,
          open: 10,
          high: 11,
          low: 9,
          close: 10.5,
          confirmX: 2),
      K1Bar(
          idx: 1,
          dir: 1,
          x1: 0,
          x2: 2,
          open: 10,
          high: 12,
          low: 9,
          close: 12.5,
          confirmX: 2),
      K1Bar(
          idx: 2,
          dir: 1,
          x1: 2,
          x2: 3,
          open: 12,
          high: 14,
          low: 11,
          close: 13.5,
          confirmX: 3),
    ];
    final out = boxedFirstFractalCandleBars(
      units: units,
      bars: bars,
      firstFractalX1: 0,
      firstFractalX2: 2,
      asOf: 3,
    );
    expect(out.map((u) => '${u.x1}..${u.x2}').toList(), ['0..2', '2..3']);
    for (final u in out) {
      expect(u.x1 < u.x2, isTrue, reason: '不应有零跨度单元 ${u.x1}..${u.x2}');
    }
  });
}