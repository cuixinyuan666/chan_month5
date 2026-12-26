import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/compute/display_track_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:chan_kline/robot_verify/robot_verify_paths.dart';
import 'package:flutter_test/flutter_test.dart';

/// 000009 日线 K0 idx=1192：K1 展示轨刚盖出底分型后，K2 必须按与 K0→K1
/// 相同的规则立刻派生尾段单元并回映连线端点（全层同构）。
void main() {
  test('000009 日线 1192：K1→K2 单元派生与连线端点全层同构', () async {
    final repo = RobotVerifyPaths.resolveRepoRoot(
      klineRoot: Directory.current.path,
    );
    if (repo == null) return;
    final path = '$repo${Platform.pathSeparator}a_Data'
        '${Platform.pathSeparator}.kline_cache${Platform.pathSeparator}000009'
        '${Platform.pathSeparator}1d_19910625150000_20261221150000.csv';
    if (!File(path).existsSync()) return;
    final all = await KlineCacheStore.readBars(path);
    if (all == null || all.length <= 1192) return;
    final bars = all.sublist(0, 1193);
    ChanBridge.instance.ensureInitialized();
    final bundle = ChanBridge.instance.buildKlineCombineBundle(
      bars,
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );
    DisplayTrackComputer trackAt(int? segAsOf) => DisplayTrackComputer(
          bars: bars,
          levels: bundle.levels,
          barFeatures: bundle.barFeatures,
          combineFrames: bundle.frames,
          k1CombineFrames: bundle.k1CombineFrames,
          segAsOf: segAsOf,
          subWindow: true,
          earlyDynamicUnit: true,
          preFirstFractalMode: PreFirstFractalMode.highHigh,
          truncationCheck: true,
        );
    final on = trackAt(1192);
    final off = trackAt(null);

    // K1 展示轨底分型落在 1182@2.57
    final k1Frames = on.displayFrames(1);
    final k1Units = on.poleUnitsOfLevel(1);
    final k1Pole = framePoleForLines(
      bars,
      k1Frames[k1Frames.length - 2],
      1192,
      k1Units,
      refineUnitEndpointToFirstBar: true,
    );
    expect(k1Pole?.barIdx, 1182);
    expect(k1Pole?.price, 2.57);

    // K2 尾段：下行单元在 1182 收盘，另起 1182..1192 动态上行单元
    // 路线 A 包络口径（2026-12-25）：K1 结构输入随包络变化，K2 单元总数 69 → 71。
    final k2Units = on.poleUnitsOfLevel(2);
    expect(k2Units.length, 71);
    final down = k2Units[k2Units.length - 2];
    final up = k2Units.last;
    expect(down.x1, 1108);
    expect(down.x2, 1182);
    expect(down.low, 2.57);
    expect(up.x1, 1182);
    expect(up.x2, 1192);
    expect(up.high, 3.12);
    expect(up.low, 2.57);

    // K2 开口虚线端点回映到 1182@2.57（不再是 1192@2.57）
    final k2Frames = on.displayFrames(2);
    final k2Lines = linesFromStampedFrames(
      bars: bars,
      asOf: 1192,
      frames: k2Frames,
      virtualUnits: k2Units,
      frozenIdx: {
        for (final u in k2Units)
          if (u.confirmX <= 1192) u.idx,
      },
      poleUnits: k2Units,
      refineUnitEndpointToFirstBar: true,
    );
    final openTip = k2Lines.lastWhere((l) => l.isOpenTip);
    expect(openTip.end.barIdx, 1182);
    expect(openTip.end.price, 2.57);

    // 十字线停在末根与子窗口步进末态完全同源（全层）
    for (var lv = 0; lv <= 4; lv++) {
      final a = on.unitViewsForLevel(lv);
      final b = off.unitViewsForLevel(lv);
      expect(a.length, b.length, reason: 'level $lv unit count');
      for (var i = 0; i < a.length; i++) {
        expect(
          '${a[i].bar.idx}/${a[i].bar.x1}..${a[i].bar.x2}/'
          '${a[i].bar.open}/${a[i].bar.high}/${a[i].bar.low}/${a[i].bar.close}',
          '${b[i].bar.idx}/${b[i].bar.x1}..${b[i].bar.x2}/'
          '${b[i].bar.open}/${b[i].bar.high}/${b[i].bar.low}/${b[i].bar.close}',
          reason: 'level $lv idx $i',
        );
      }
    }
  });
}