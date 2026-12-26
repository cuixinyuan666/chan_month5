import 'dart:convert';
import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/display_track_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:chan_kline/robot_verify/robot_verify_paths.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _frameJson(dynamic f) => {
      'x1': f.x1,
      'x2': f.x2,
      'high': f.high,
      'low': f.low,
      'fx': f.fx,
      'count': f.count,
      'beforeFirstStandardFx': f.beforeFirstStandardFx,
    };

Map<String, Object?> _viewJson(dynamic v) {
  final b = v.bar;
  return {
    'idx': b.idx,
    'dir': b.dir,
    'x1': b.x1,
    'x2': b.x2,
    'open': b.open,
    'high': b.high,
    'low': b.low,
    'close': b.close,
    'confirmX': b.confirmX,
  };
}

int _fnv1a32(List<int> bytes) {
  var h = 2166136261;
  for (final b in bytes) {
    h = ((h ^ b) * 16777619) & 0xFFFFFFFF;
  }
  return h;
}

/// 用公共入口 DisplayTrackComputer 重放「默认 002269 日线 70 步 × 单图/分窗 × 5 层」，
/// 落盘快照做逐字节回归锁。
/// - 2026-12-17 步骤 A 定基：FNV-1a 32 = 2747396583（bytes = 318667）。
/// - 2026-12-18 子窗口步进蜡烛修复后重新定基：子窗口 `segAsOf==null` 与十字线停在
///   末根同源走 `asOfLevelVirtualK1Bars`（K2 首单元 0..5，不再误用引擎 0..11），
///   仅分窗快照变化；FNV-1a 32 = 753777119（bytes = 318708）。
void main() {
  test('步骤 A：公共展示轨入口默认数据全量快照（2026-12-18 子窗口步进修复后定基）', () async {
    ChanBridge.instance.ensureInitialized();
    final repo = RobotVerifyPaths.resolveRepoRoot(
      klineRoot: Directory.current.path,
    );
    expect(repo, isNotNull);
    final path = '$repo${Platform.pathSeparator}a_Data${Platform.pathSeparator}'
        '.kline_cache${Platform.pathSeparator}002269${Platform.pathSeparator}'
        '1d_20260901093000_20261216093000.csv';
    final bars = await KlineCacheStore.readBars(path);
    expect(bars, isNotNull);
    expect(bars!.length, 70);

    final records = <Map<String, Object?>>[];
    for (var step = 0; step < bars.length; step++) {
      final prefix = bars.sublist(0, step + 1);
      final bundle = ChanBridge.instance.buildKlineCombineBundle(
        prefix,
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      for (final subWindow in [true, false]) {
        final track = DisplayTrackComputer(
          bars: prefix,
          levels: bundle.levels,
          barFeatures: bundle.barFeatures,
          combineFrames: bundle.frames,
          k1CombineFrames: bundle.k1CombineFrames,
          subWindow: subWindow,
          earlyDynamicUnit: true,
          preFirstFractalMode: PreFirstFractalMode.highHigh,
          truncationCheck: true,
        );
        for (var lvl = 0; lvl < 5; lvl++) {
          records.add({
            'dataset': 'default_002269_1d',
            'step': step,
            'subWindow': subWindow,
            'unitLevel': lvl,
            'frames': track
                .displayFrames(lvl + 1)
                .map(_frameJson)
                .toList(),
            'views':
                track.unitViewsForLevel(lvl).map(_viewJson).toList(),
          });
        }
      }
    }
    expect(records.length, 700);
    final bytes = utf8.encode(jsonEncode(records));
    expect(bytes.length, 318708);
    expect(_fnv1a32(bytes), 753777119);
  });
}