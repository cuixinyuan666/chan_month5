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
/// 与抽取前（旧 painter 私有逻辑）落盘快照逐字节等价（2026-12-17 重新定基）：
/// 首分型前分型对比统一改按合并框边界、去掉真包络，
/// 默认 002269 首分型由 BOTTOM@5[3..4] 变为 TOP@3[0..2] → 后续触点随口径变化；
/// FNV-1a 32 = 2747396583（bytes = 318667）。（旧真包络基线：2322327508 / 304356）
void main() {
  test('步骤 A：公共展示轨入口默认数据全量快照与旧逻辑逐字节一致', () async {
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
    expect(bytes.length, 318667);
    expect(_fnv1a32(bytes), 2747396583);
  });
}