import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/compute/k1_combine_compute.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:flutter_test/flutter_test.dart';

/// 首分型前 idx=1：右组与首框共用交界 K 时，交界 K 同时属于右组
/// （2026-12-07 用户明确 · 全层同构）。
///
/// 复现 002003 1m K0 idx=105：K1 首框 `0..104`（TOP，最高 12.33@93），
/// 右组框 `104..105`；K1 第一条虚线构建线 = `93@12.33 → 104@12.08`。
/// 修复前 idx=1 只从 105 起扫右组，得 low=12.12，漏掉交界根 104 的 12.08。
///
/// 纯函数测试：不读 custom.1m.csv、不走 FFI。
void main() {
  KlineBar bar(int i, double o, double h, double l, double c) => KlineBar(
        idx: i,
        timeMs: 0,
        timeText: 't$i',
        open: o,
        high: h,
        low: l,
        close: c,
        volume: 1,
        amount: 0,
      );

  KlineCombineFrame frame(
    int x1,
    int x2,
    double h,
    double l, {
    String fx = 'UNKNOWN',
    int count = 1,
  }) =>
      KlineCombineFrame(
        x1: x1,
        x2: x2,
        t1: 't$x1',
        t2: 't$x2',
        high: h,
        low: l,
        fx: fx,
        count: count,
      );

  // 002003 1m 前 106 根的关键价位（其余根为 12.15 附近的平盘）。
  List<KlineBar> idx105Bars() {
    final bars = <KlineBar>[
      for (var i = 0; i <= 105; i++) bar(i, 12.15, 12.16, 12.14, 12.15),
    ];
    bars[0] = bar(0, 11.66, 11.66, 11.66, 11.66);
    bars[93] = bar(93, 12.33, 12.33, 12.29, 12.30);
    bars[103] = bar(103, 12.11, 12.12, 12.10, 12.10);
    bars[104] = bar(104, 12.10, 12.10, 12.08, 12.08);
    bars[105] = bar(105, 12.12, 12.13, 12.12, 12.13);
    return bars;
  }

  final firstTop = frame(0, 104, 12.33, 12.13, fx: 'TOP', count: 105);
  final rightShared = frame(104, 105, 12.13, 12.08, count: 2);

  test('idx=105：右组含交界根 104 → idx=1 = 93@12.33 → 104@12.08', () {
    final s = buildPreFirstSecondBar(
      bars: idx105Bars(),
      parentFrames: [firstTop, rightShared],
      asOf: 105,
    );
    expect(s, isNotNull);
    expect(s!.idx, 1);
    expect(s.dir, -1, reason: '顶分型 → 向下');
    expect(s.open, closeTo(12.33, 1e-9));
    expect(s.high, closeTo(12.33, 1e-9));
    expect(s.low, closeTo(12.08, 1e-9), reason: '交界根 104 属于右组；旧口径得 12.12');
    expect(s.close, closeTo(12.08, 1e-9));
    expect([s.x1, s.x2], [104, 105],
        reason: '动态期（右组未盖章）从首框右端盖到右组框当前右端 105，价位不变');
    expect(s.confirmX, 106, reason: '右组未盖章 → 动态（asOf+1）');
  });

  test('交界根与右组其它根一起参与：105 更低时取 105', () {
    final bars = idx105Bars();
    bars[104] = bar(104, 12.10, 12.10, 12.10, 12.10);
    bars[105] = bar(105, 12.10, 12.10, 12.05, 12.05);
    final s = buildPreFirstSecondBar(
      bars: bars,
      parentFrames: [firstTop, rightShared],
      asOf: 105,
    );
    expect(s!.low, closeTo(12.05, 1e-9));
    expect(s.x2, 105);
  });

  test('底分型对称：右组含交界根，取右组最高（含交界根）', () {
    // 首框 0..4 BOTTOM，最低 9.70@2；右组 4..5，交界根 4 最高 10.30，5 最高 10.20。
    final bars = <KlineBar>[
      for (var i = 0; i <= 5; i++) bar(i, 10.00, 10.05, 9.95, 10.00),
    ];
    bars[2] = bar(2, 9.80, 9.85, 9.70, 9.75);
    bars[4] = bar(4, 10.10, 10.30, 10.05, 10.25);
    bars[5] = bar(5, 10.15, 10.20, 10.10, 10.15);
    final s = buildPreFirstSecondBar(
      bars: bars,
      parentFrames: [
        frame(0, 4, 10.30, 9.70, fx: 'BOTTOM', count: 5),
        frame(4, 5, 10.30, 10.10, count: 2),
      ],
      asOf: 5,
    );
    expect(s!.dir, 1);
    expect(s.open, closeTo(9.70, 1e-9));
    expect(s.low, closeTo(9.70, 1e-9));
    expect(s.high, closeTo(10.30, 1e-9), reason: '交界根 4 的 10.30 属于右组');
    expect(s.close, closeTo(10.30, 1e-9));
    expect([s.x1, s.x2], [4, 5]);
  });

  test('右组不与首框共用交界根时行为不变：只扫右组框', () {
    final bars = idx105Bars();
    final s = buildPreFirstSecondBar(
      bars: bars,
      parentFrames: [
        frame(0, 103, 12.33, 12.13, fx: 'TOP', count: 104),
        frame(104, 105, 12.13, 12.08, count: 2),
      ],
      asOf: 105,
    );
    expect(s!.low, closeTo(12.08, 1e-9));
    expect([s.x1, s.x2], [103, 105]);
  });

  test('统一取轨 + 高高合并：K2 首合并框 = 12.33 / 12.08（纯高高，合并规则不变）', () {
    final bars = idx105Bars();
    final units = buildPreFirstUnifiedUnits(
      bars: bars,
      parentFrames: [firstTop, rightShared],
      asOf: 105,
    );
    expect(units.length, 2);
    // idx=0 = 首框真实高低
    expect(units[0].high, closeTo(12.33, 1e-9));
    expect(units[0].low, closeTo(11.66, 1e-9));
    // idx=1 = 93@12.33 → 104@12.08
    expect(units[1].high, closeTo(12.33, 1e-9));
    expect(units[1].low, closeTo(12.08, 1e-9));
    expect([units[1].x1, units[1].x2], [104, 105]);

    final frames = computeK1CombineFrames(
      bars,
      units,
      mode: PreFirstFractalMode.highHigh,
    );
    expect(frames.length, 1, reason: '两根有包含 → 一只合并框');
    expect(frames.first.high, closeTo(12.33, 1e-9));
    expect(frames.first.low, closeTo(12.08, 1e-9),
        reason: '高高：high/low 都取较大；idx=1 的 low 错成 12.12 / 11.94 就会不对');
  });

  test('动态期随步进变宽：右组 104..110 未盖章 → idx=1 x=104..110，价位不变', () {
    final bars = idx105Bars();
    for (var i = 106; i <= 110; i++) {
      bars.add(bar(i, 12.15, 12.16, 12.14, 12.15));
    }
    final s = buildPreFirstSecondBar(
      bars: bars,
      parentFrames: [firstTop, frame(104, 110, 12.18, 12.08, count: 7)],
      asOf: 110,
    );
    expect(s!.high, closeTo(12.33, 1e-9));
    expect(s.low, closeTo(12.08, 1e-9));
    expect([s.x1, s.x2], [104, 110]);
    expect(s.confirmX, 111, reason: '动态 → asOf+1');
  });

  test('右组盖章后沿用原口径：x2 = 右组极值所在 K、confirmX = 该 K（盖章后定住方式待用户另定）', () {
    final bars = idx105Bars();
    for (var i = 106; i <= 110; i++) {
      bars.add(bar(i, 12.15, 12.16, 12.14, 12.15));
    }
    final s = buildPreFirstSecondBar(
      bars: bars,
      parentFrames: [
        firstTop,
        frame(104, 110, 12.18, 12.08, fx: 'BOTTOM', count: 7),
      ],
      asOf: 110,
    );
    expect([s!.x1, s.x2], [104, 104]);
    expect(s.confirmX, 104);
  });

  test('动态期 close 随上一窗口最新一根 K：传 12.13 → idx=1 close=12.13（价位、跨度不变）', () {
    final s = buildPreFirstSecondBar(
      bars: idx105Bars(),
      parentFrames: [firstTop, rightShared],
      asOf: 105,
      close: 12.13,
    );
    expect(s!.close, closeTo(12.13, 1e-9));
    expect(s.high, closeTo(12.33, 1e-9));
    expect(s.low, closeTo(12.08, 1e-9));
    expect([s.x1, s.x2], [104, 105]);
  });

  test('close 夹在 idx=1 的高低内', () {
    final bars = idx105Bars();
    final up = buildPreFirstSecondBar(bars: bars, parentFrames: [firstTop, rightShared], asOf: 105, close: 13.5);
    final dn = buildPreFirstSecondBar(bars: bars, parentFrames: [firstTop, rightShared], asOf: 105, close: 11.0);
    expect(up!.close, closeTo(12.33, 1e-9));
    expect(dn!.close, closeTo(12.08, 1e-9));
  });

  test('右组盖章后 idx=1 已是实线：close 定住为右组极值价，不再随传入的 close 变', () {
    final bars = idx105Bars();
    final s = buildPreFirstSecondBar(
      bars: bars,
      parentFrames: [firstTop, frame(104, 105, 12.13, 12.08, fx: 'BOTTOM', count: 2)],
      asOf: 105,
      close: 12.20,
    );
    expect(s!.close, closeTo(12.08, 1e-9));
    expect(s.confirmX, 104);
  });
}

