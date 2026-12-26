import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/display_track_compute.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:chan_kline/robot_verify/robot_verify_paths.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2026-12-17 首分型前分型对比统一基于合并框边界（去掉真包络）专项回归。
///
/// 默认 002269 日线（2026/09/01 起）：
/// - 框 `0..2` 高高框沿 `(1.52, 1.47)`（真包络 low 原为 1.46，已废止），
///   与右组 `3..3 (1.50, 1.46)` 比较：`1.52>1.50 && 1.47>1.46` → 两元素 `TOP@3[0..2]`；
/// - K0 IDX=3 处 `3..3` 独立成框，不再被并进 `0..2` 同一只框；
/// - idx=5：`3..4` 经三元素得 `BOTTOM@5[3..4]`；子窗口与单图展示框同为
///   `0..2 TOP` / `3..4 BOTTOM` / `5..5 UNKNOWN`，不存在 `0..4 BOTTOM`。
void main() {
  late List<KlineBar> bars;
  late String repo;

  setUpAll(() async {
    ChanBridge.instance.ensureInitialized();
    repo = RobotVerifyPaths.resolveRepoRoot(
          klineRoot: Directory.current.path,
        ) ??
        '';
    expect(repo, isNotEmpty);
    final path = '$repo${Platform.pathSeparator}a_Data'
        '${Platform.pathSeparator}.kline_cache${Platform.pathSeparator}002269'
        '${Platform.pathSeparator}1d_20260901093000_20261216093000.csv';
    expect(File(path).existsSync(), isTrue, reason: '缺少默认 002269 缓存: $path');
    final loaded = await KlineCacheStore.readBars(path);
    expect(loaded, isNotNull);
    bars = loaded!;
    expect(bars.length, 70);
  });

  List<Map<String, Object?>> framesAt(int asOf, {required bool subWindow}) {
    final prefix = bars.sublist(0, asOf + 1);
    final bundle = ChanBridge.instance.buildKlineCombineBundle(
      prefix,
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );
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
    return [
      for (final f in track.displayFrames(0))
        {
          'x1': f.x1,
          'x2': f.x2,
          'high': f.high,
          'low': f.low,
          'fx': f.fx,
        },
    ];
  }

  test('真包络字段与开关已从内核源码移除', () {
    final engine = File(
      '$repo/CHAN_RUST/rust/chan_data/src/engine.rs',
    ).readAsStringSync();
    final pipeline = File(
      '$repo/CHAN_RUST/rust/chan_data/src/pipeline.rs',
    ).readAsStringSync();
    for (final token in [
      'real_high',
      'real_low',
      'pre_first_merged',
      'pre_first_fx_real',
      'fx_high_low',
    ]) {
      expect(engine.contains(token), isFalse, reason: 'engine.rs 仍含 $token');
    }
    expect(pipeline.contains('pre_first_fx_real'), isFalse);
  });

  test('K0 idx=3：框沿比较盖出 TOP@3[0..2]，idx3 独立成框', () {
    final prefix = bars.sublist(0, 4);
    final bundle = ChanBridge.instance.buildKlineCombineBundle(
      prefix,
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );
    final raw = bundle.frames;
    expect(raw.length, 2);
    expect(raw[0].x1, 0);
    expect(raw[0].x2, 2);
    expect(raw[0].fx, 'TOP');
    expect(raw[0].high, closeTo(1.52, 1e-9));
    expect(raw[0].low, closeTo(1.47, 1e-9), reason: '高高框沿 low 取 max=1.47');
    expect(raw[1].x1, 3);
    expect(raw[1].x2, 3);
    expect(raw[1].fx, 'UNKNOWN');

    final confirms = bundle.k0Confirms;
    expect(confirms.length, 1);
    expect(confirms.single.fx, 'TOP');
    expect(confirms.single.x, 3);
    expect(confirms.single.fractalX1, 0);
    expect(confirms.single.fractalX2, 2);

    for (final sw in [true, false]) {
      final frames = framesAt(3, subWindow: sw);
      expect(frames.length, 2, reason: 'subWindow=$sw');
      expect(frames[0]['x1'], 0);
      expect(frames[0]['x2'], 2);
      expect(frames[0]['fx'], 'TOP');
      expect(frames[1]['x1'], 3);
      expect(frames[1]['x2'], 3);
      expect(frames[1]['fx'], 'UNKNOWN');
    }
  });

  test('K0 idx=5：TOP@3[0..2] + BOTTOM@5[3..4]，无 0..4 合并底分型', () {
    final prefix = bars.sublist(0, 6);
    final bundle = ChanBridge.instance.buildKlineCombineBundle(
      prefix,
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );
    final raw = bundle.frames;
    expect(raw.length, 3);
    expect(
      raw.map((f) => '${f.x1}..${f.x2}:${f.fx}').toList(),
      ['0..2:TOP', '3..4:BOTTOM', '5..5:UNKNOWN'],
    );
    expect(
      bundle.k0Confirms
          .map((c) => '${c.fx}@${c.x}[${c.fractalX1}..${c.fractalX2}]')
          .toList(),
      ['TOP@3[0..2]', 'BOTTOM@5[3..4]'],
    );
    for (final sw in [true, false]) {
      final frames = framesAt(5, subWindow: sw);
      expect(
        frames.map((f) => '${f['x1']}..${f['x2']}:${f['fx']}').toList(),
        ['0..2:TOP', '3..4:BOTTOM', '5..5:UNKNOWN'],
        reason: 'subWindow=$sw',
      );
    }
  });
}
