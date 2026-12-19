import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/models/k1_bar.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:flutter_test/flutter_test.dart';

/// 盖章框极点按「承载单元」取位置（2026-12-08 用户明确 · 全层同构）：
/// 极值由框内哪根本层蜡烛单元承载，端点就落在该单元里极值所在的那一端；
/// K1 的底层单元是 K0 原始 K 间的腿，结果与旧口径（K0 原始 K 框内极值）一致。
void main() {
  KlineBar bar(int i, double h, double l) => KlineBar(
        idx: i,
        timeMs: 0,
        timeText: 't$i',
        open: l,
        high: h,
        low: l,
        close: h,
        volume: 1,
        amount: 0,
      );

  K1Bar unit(int idx, int x1, int x2, double o, double h, double l, double c) =>
      K1Bar(
        idx: idx,
        dir: c >= o ? 1 : -1,
        x1: x1,
        x2: x2,
        open: o,
        high: h,
        low: l,
        close: c,
        confirmX: x2,
      );

  KlineCombineFrame frame(int x1, int x2, String fx) => KlineCombineFrame(
        x1: x1,
        x2: x2,
        t1: 't$x1',
        t2: 't$x2',
        high: 0,
        low: 0,
        fx: fx,
        count: 1,
      );

  List<KlineBar> bars() {
    final b = <KlineBar>[for (var i = 0; i <= 150; i++) bar(i, 12.0, 11.9)];
    b[93] = bar(93, 12.33, 12.29);
    b[104] = bar(104, 12.10, 12.08);
    b[127] = bar(127, 12.03, 11.98);
    return b;
  }

  // K2 单元（002003 1m K0 idx=148）
  final k2Units = <K1Bar>[
    unit(0, 0, 104, 11.66, 12.33, 11.66, 12.08),
    unit(1, 104, 127, 12.33, 12.33, 11.98, 11.98),
    unit(2, 127, 136, 11.98, 12.11, 11.98, 12.11),
    unit(3, 136, 148, 12.11, 12.11, 11.97, 11.97),
  ];

  test('K2 idx=148：首框 0..136 TOP → 端点 104@12.33（idx=0 升单元高点在 x2）', () {
    final ep = stampedFramePoleByUnits(bars(), frame(0, 136, 'TOP'), 148, k2Units);
    expect(ep, isNotNull);
    expect(ep!.barIdx, 104);
    expect(ep.price, closeTo(12.33, 1e-9));
  });

  test('旧口径对照：K0 原始 K 框内极值是 93，新入口按单元是 104', () {
    final old = stampedFramePole(bars(), frame(0, 136, 'TOP'), 148);
    expect(old!.barIdx, 93);
    final now = framePoleForLines(bars(), frame(0, 136, 'TOP'), 148, k2Units);
    expect(now!.barIdx, 104);
  });

  test('BOTTOM：框 104..133 → 降单元 idx=1 低点在 x2=127', () {
    final ep = stampedFramePoleByUnits(bars(), frame(104, 133, 'BOTTOM'), 148, k2Units);
    expect(ep!.barIdx, 127);
    expect(ep.price, closeTo(11.98, 1e-9));
  });

  test('K1 形态：单元是 K0 极点间的腿，结果与旧口径一致（93@12.33）', () {
    final legs = <K1Bar>[
      unit(16, 81, 93, 12.0, 12.33, 11.9, 12.33),
      unit(17, 93, 104, 12.33, 12.33, 12.08, 12.08),
    ];
    final a = stampedFramePoleByUnits(bars(), frame(0, 104, 'TOP'), 150, legs);
    final b = stampedFramePole(bars(), frame(0, 104, 'TOP'), 150);
    expect([a!.barIdx, a.price], [b!.barIdx, b.price]);
    expect(a.barIdx, 93);
  });

  test('没有单元 / 框内找不到单元 → 退回旧口径', () {
    expect(stampedFramePoleByUnits(bars(), frame(0, 136, 'TOP'), 148, const []),
        isNull);
    final f = framePoleForLines(bars(), frame(0, 136, 'TOP'), 148, const []);
    expect(f!.barIdx, 93, reason: '退回 stampedFramePole');
    final outside = <K1Bar>[unit(9, 200, 210, 1, 2, 1, 2)];
    expect(stampedFramePoleByUnits(bars(), frame(0, 136, 'TOP'), 148, outside),
        isNull);
  });

  test('不属于本框的单元（跨出框边界）不参与；未盖章框返回 null', () {
    final ep = stampedFramePoleByUnits(bars(), frame(0, 127, 'TOP'), 148, k2Units);
    expect(ep!.barIdx, 104, reason: '只看 0..127 内的 idx=0、1');
    expect(stampedFramePoleByUnits(bars(), frame(0, 136, 'UNKNOWN'), 148, k2Units),
        isNull);
  });

  test('stampedFramePoleIdx 与连线同源：传 poleUnits 后集合是 {104}', () {
    final s = stampedFramePoleIdx(
      bars: bars(),
      frames: [frame(0, 136, 'TOP')],
      asOf: 148,
      poleUnits: k2Units,
    );
    expect(s, {104});
  });
}
