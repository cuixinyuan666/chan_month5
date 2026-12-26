import 'dart:io';

import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/models/k1_bar.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:flutter_test/flutter_test.dart';

/// 002269 日线 2024 窗口 K0 idx=177（2024/09/25）：
/// K3 idx=1 的时间跨度必须止于右组极值根 114，idx=2 从 114 起，两者不得重叠。
///
/// 回归背景（2026-12-11）：展示轨按「引擎根数」分叉，K3 只有 2 根引擎单元、第 2 根
/// 还在进行中（25..177），续接腿从 114 起直接插进它里面 → idx=1 被拉到 177、idx=2 重叠。
void main() {
  late List<KlineBar> bars;

  setUpAll(() {
    final raw = File('test/fixtures/002269_2024_day.csv').readAsStringSync();
    final rows = raw.trim().split('\n');
    bars = <KlineBar>[];
    for (var i = 1; i < rows.length; i++) {
      final p = rows[i].trim().split(',');
      if (p.length < 6) continue;
      bars.add(KlineBar(
        idx: bars.length,
        timeMs: 0,
        timeText: p[0],
        open: double.parse(p[1]),
        high: double.parse(p[2]),
        low: double.parse(p[3]),
        close: double.parse(p[4]),
        volume: double.parse(p[5]),
        amount: 0,
      ));
    }
  });

  KlineCombineFrame frame(int x1, int x2, String fx, double high, double low) {
    return KlineCombineFrame(
      x1: x1,
      x2: x2,
      t1: '',
      t2: '',
      high: high,
      low: low,
      fx: fx,
      count: x2 - x1 + 1,
      beforeFirstStandardFx: true,
    );
  }

  test('K3 idx=1 止于右组极值根，idx=2 从该根起且不重叠', () {
    const asOf = 177;
    // K2 展示轨首框/右组/末框（真 painter 在 asOf=177 的实际取值）。
    final parentFrames = <KlineCombineFrame>[
      frame(0, 25, 'TOP', 1.97, 1.44),
      frame(25, 163, 'BOTTOM', 1.44, 0.94),
      frame(163, 177, 'UNKNOWN', 1.46, 1.32),
    ];
    final legs = <K1Bar>[
      const K1Bar(
        idx: 2,
        dir: 1,
        x1: 114,
        x2: 177,
        open: 0.94,
        high: 1.46,
        low: 0.94,
        close: 1.40,
        confirmX: 178,
      ),
    ];

    final units = buildPreFirstUnifiedUnits(
      bars: bars,
      parentFrames: parentFrames,
      asOf: asOf,
      legs: legs,
    );

    expect(units.length, 3, reason: 'K3 应为首根 + 第二根 + 一条续接腿');
    expect([units[0].x1, units[0].x2], [0, 25]);
    expect([units[1].x1, units[1].x2], [25, 114],
        reason: 'idx=1 右端应止于右组极值根 114，不能盖到 asOf');
    expect(units[1].close, closeTo(0.94, 1e-9),
        reason: '右组已盖章，idx=1 收盘 = 右组极值价');
    expect([units[2].x1, units[2].x2], [114, 177]);
    for (var i = 0; i + 1 < units.length; i++) {
      expect(units[i].x2 <= units[i + 1].x1, isTrue,
          reason: '相邻两根时间不得重叠：${units[i].x2} > ${units[i + 1].x1}');
    }
  });

  test('appendDynamicLegs 把进行中单元收到腿链起点', () {
    const units = <K1Bar>[
      K1Bar(
        idx: 0,
        dir: -1,
        x1: 0,
        x2: 25,
        open: 1.72,
        high: 1.97,
        low: 1.44,
        close: 1.58,
        confirmX: 36,
      ),
      // 引擎进行中单元：盖到 asOf
      K1Bar(
        idx: 1,
        dir: -1,
        x1: 25,
        x2: 177,
        open: 1.97,
        high: 1.97,
        low: 0.94,
        close: 1.40,
        confirmX: 177,
      ),
    ];
    const legs = <K1Bar>[
      K1Bar(
        idx: 2,
        dir: 1,
        x1: 114,
        x2: 177,
        open: 0.94,
        high: 1.46,
        low: 0.94,
        close: 1.40,
        confirmX: 178,
      ),
    ];

    final merged = appendDynamicLegs(units: units, legs: legs);
    expect(merged.length, 3);
    expect([merged[1].x1, merged[1].x2], [25, 114],
        reason: '前一根必须收到后一根起点，不得重叠');
    expect(merged[1].high, 1.97);
    expect(merged[1].low, closeTo(0.94, 1e-9));
  });

  test('clampUnitSpans 对任意相邻重叠统一收口', () {
    const units = <K1Bar>[
      K1Bar(idx: 0, dir: 1, x1: 0, x2: 10, open: 1, high: 1, low: 1, close: 1, confirmX: 10),
      K1Bar(idx: 1, dir: 1, x1: 5, x2: 20, open: 1, high: 1, low: 1, close: 1, confirmX: 20),
      K1Bar(idx: 2, dir: 1, x1: 18, x2: 30, open: 1, high: 1, low: 1, close: 1, confirmX: 30),
    ];
    final out = clampUnitSpans(units);
    expect(out[0].x2, 5);
    expect(out[1].x2, 18);
    expect(out[2].x2, 30);
  });
}
