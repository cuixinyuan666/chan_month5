import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:flutter_test/flutter_test.dart';

/// 首框单根 + 右组盖章 → 切两段（2026-12-14 用户明确 · 全层同构）回归。
///
/// 首框单根自身宽度为零，idx=0 只能开口射线；右组（首框右侧下一只盖章框，
/// 中间 UNKNOWN 框不算段）盖章后才切：idx=0 定住实线、idx=1 动态。
void main() {
  List<KlineBar> mk(List<List<double>> ohlc) => [
        for (var i = 0; i < ohlc.length; i++)
          KlineBar(
            idx: i,
            timeMs: DateTime.utc(2024, 1, 2, 9, 30).millisecondsSinceEpoch +
                i * 86400000,
            timeText: '2024/01/${(2 + i).toString().padLeft(2, '0')} 09:30:00',
            open: ohlc[i][0],
            high: ohlc[i][1],
            low: ohlc[i][2],
            close: ohlc[i][3],
            volume: 1,
            amount: 0,
          ),
      ];

  KlineCombineFrame f(int x1, int x2, double h, double l,
          {String fx = 'UNKNOWN',
          int count = 1,
          bool firstBoxWasSingle = false}) =>
      KlineCombineFrame(
        x1: x1,
        x2: x2,
        t1: 't$x1',
        t2: 't$x2',
        high: h,
        low: l,
        fx: fx,
        count: count,
        firstBoxWasSingle: firstBoxWasSingle,
      );

  // 默认数据 002269 日线前 5 根（2024-01-02 ~ 01-08）。
  final bars = mk([
    [1.71, 1.71, 1.68, 1.68],
    [1.68, 1.70, 1.67, 1.69],
    [1.68, 1.69, 1.66, 1.67],
    [1.67, 1.69, 1.64, 1.65],
    [1.66, 1.81, 1.65, 1.73],
  ]);

  // K0 展示帧：首框单根盖 TOP 章，中间 1..1 未盖章，右组 2..3 盖 BOTTOM 章。
  final frames = [
    f(0, 0, 1.71, 1.71, fx: 'TOP'),
    f(1, 1, 1.70, 1.67),
    f(2, 3, 1.69, 1.64, fx: 'BOTTOM', count: 2),
    f(4, 4, 1.81, 1.65),
  ];

  test('K0 idx=4：首框单根 TOP + 右组 2..3 BOTTOM → 切两根', () {
    final out = buildPreFirstUnifiedUnits(
      bars: bars,
      parentFrames: frames,
      asOf: 4,
    );
    expect(out.length, 2);
    // idx=0 定住：首框极点 0@1.71 → 右组最低 3@1.64，实线（confirmX=asOf）。
    expect([out[0].x1, out[0].x2, out[0].open, out[0].close], [0, 3, 1.71, 1.64]);
    expect([out[0].high, out[0].low], [1.71, 1.64]);
    expect(out[0].confirmX, 4);
    // idx=1 动态：右组极值 3@1.64 → 之后最高 4@1.81，右端跟到 asOf；
    // 收盘与各层同口径 = 上一层最新一根 K 的收盘（K1 的上一层是 K0，第 4 根收 1.73）。
    expect([out[1].x1, out[1].x2, out[1].open], [3, 4, 1.64]);
    expect([out[1].high, out[1].low, out[1].close], [1.81, 1.64, 1.73]);
    expect(out[1].confirmX > 4, isTrue);
  });

  test('K2 层同构：父层首框单根 + 右组盖章 → 同样切两根（收盘取 Kn-1 最新收盘）', () {
    // 父层是 K1 展示轨：首框 0..0 盖 TOP、1..1 未盖章、右组 2..3 盖 BOTTOM。
    final out = buildPreFirstUnifiedUnits(
      bars: bars,
      parentFrames: frames,
      asOf: 4,
      tailClose: 1.80,
    );
    expect(out.length, 2);
    expect([out[0].x1, out[0].x2, out[0].open, out[0].close], [0, 3, 1.71, 1.64]);
    expect([out[1].x1, out[1].x2], [3, 4]);
    expect(out[1].close, 1.80);
  });

  test('首框跨多根但本层只有 1 个单元（并框口径）→ 也切两根，起点取框内真实极值', () {
    final out = buildPreFirstUnifiedUnits(
      bars: bars,
      parentFrames: [
        f(0, 1, 1.71, 1.67, fx: 'TOP', count: 2, firstBoxWasSingle: true),
        f(2, 3, 1.69, 1.64, fx: 'BOTTOM', count: 2),
      ],
      asOf: 4,
      tailClose: 1.73,
    );
    expect(out.length, 2);
    expect([out[0].x1, out[0].x2, out[0].open, out[0].close], [0, 3, 1.71, 1.64]);
    expect([out[1].x1, out[1].x2, out[1].high, out[1].close], [3, 4, 1.81, 1.73]);
  });

  test('右组盖章但极值就在当前根 → 不生成零长度 idx=1', () {    final out = buildPreFirstUnifiedUnits(
      bars: bars,
      parentFrames: [f(0, 0, 1.71, 1.71, fx: 'TOP'), f(1, 3, 1.70, 1.64, fx: 'BOTTOM', count: 3)],
      asOf: 3,
    );
    expect(out.length, 1);
    expect([out.single.x1, out.single.x2], [0, 3]);
  });

  test('右组未盖章 → 仍走开口射线，只有 idx=0 且恒动态', () {
    final out = buildPreFirstUnifiedUnits(
      bars: bars,
      parentFrames: [f(0, 0, 1.71, 1.71, fx: 'TOP'), f(1, 4, 1.81, 1.64)],
      asOf: 4,
    );
    expect(out.length, 1);
    expect([out.single.x1, out.single.x2], [0, 4]);
    expect(out.single.confirmX > 4, isTrue);
  });

  test('右组盖章走 split 后传 close：idx=1 收盘随上层最新收盘并夹在高低内', () {
    final out = buildPreFirstSingleHeadSplit(
      bars: bars,
      parentFrames: frames,
      asOf: 4,
      close: 1.60,
    );
    expect(out, isNotNull);
    expect(out![1].close, 1.64); // 低于 low → 夹到 low
    final up = buildPreFirstSingleHeadSplit(
      bars: bars,
      parentFrames: frames,
      asOf: 4,
      close: 1.90,
    );
    expect(up![1].close, 1.81); // 高于 high → 夹到 high
  });
}
