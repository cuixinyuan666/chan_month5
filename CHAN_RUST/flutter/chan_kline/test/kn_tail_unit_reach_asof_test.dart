import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:flutter_test/flutter_test.dart';

/// 末根进行中 K 的时间线必须跟到当前根（2026-12-11 用户确认 · 全层同构）。
///
/// 背景：002269 日线 2024（K0 idx=20 = 2024-01-30）四窗口分屏时，K0 / K1 末根到 20，
/// 而 K2 末根停在 `14..19`、K3 首根停在 `0..19` —— 进行中止步于「方向极值所在 K」，
/// 上层框与下一层首根跟着停在过去的日期。
///
/// 口径：价位（开/高/低/收）仍按极值或上一层收盘取，**只把右端拉到 asOf**。
void main() {
  KlineBar bar(int idx, double o, double h, double l, double c) => KlineBar(
        idx: idx,
        timeMs: idx,
        timeText: 't$idx',
        open: o,
        high: h,
        low: l,
        close: c,
        volume: 1,
        amount: 1,
      );

  KlineCombineFrame frame(
    int x1,
    int x2, {
    String fx = 'TOP',
    double high = 10,
    double low = 9,
    int count = 2,
  }) =>
      KlineCombineFrame(
        x1: x1,
        x2: x2,
        t1: 't$x1',
        t2: 't$x2',
        high: high,
        low: low,
        fx: fx,
        count: count,
      );

  // 0..3 顶分型框（高点 10.0 在 idx=3），随后回落到 5 出最低 5.0，再横到 8。
  final bars = <KlineBar>[
    bar(0, 9.2, 9.6, 9.0, 9.5),
    bar(1, 9.5, 9.7, 9.3, 9.6),
    bar(2, 9.6, 9.8, 9.4, 9.7),
    bar(3, 9.7, 10.0, 9.6, 9.8),
    bar(4, 9.8, 9.9, 9.2, 9.3),
    bar(5, 9.3, 9.4, 5.0, 5.2),
    bar(6, 5.2, 5.6, 5.1, 5.5),
    bar(7, 5.5, 5.8, 5.4, 5.7),
    bar(8, 5.7, 5.9, 5.6, 5.8),
  ];

  test('首框多于 1 根：末根动态 K 右端取 asOf，不取极值那根', () {
    final out = buildPreFirstDynamicK1Bars(
      bars: bars,
      parentFrames: [frame(0, 3)],
      asOf: 8,
    );
    expect(out.length, 2);
    final tail = out[1];
    expect(tail.x1, 3);
    expect(tail.x2, 8, reason: '极值在 5，但末根进行中 K 必须跟到当前根 8');
    expect(tail.low, closeTo(5.0, 1e-9), reason: '价位仍取极值');
    expect(tail.confirmX, 8);
  });

  test('首框只有 1 根：末根动态 K 右端取 asOf，不取极值那根', () {
    final out = buildPreFirstSingleHeadBar(
      bars: bars,
      head: frame(0, 0, high: 9.6, low: 9.0, count: 1),
      asOf: 8,
    );
    expect(out, isNotNull);
    expect(out!.x1, 0);
    expect(out.x2, 8, reason: '极值在 5，但末根进行中 K 必须跟到当前根 8');
    expect(out.low, closeTo(5.0, 1e-9));
  });
}
