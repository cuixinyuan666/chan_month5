import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/models/k1_bar.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2026-12-25：Kn>0 所有 idx=0 K 线统一无影线包络口径（首框真实极值 → 开收两端价）。
KlineBar _bar(int i, double high, double low, {double? open, double? close}) =>
    KlineBar(
      idx: i,
      open: open ?? low,
      high: high,
      low: low,
      close: close ?? high,
      volume: 1,
      timeMs: 1783000000000 + i * 60000,
      timeText: '09:${(30 + i).toString().padLeft(2, '0')}',
      amount: 0,
    );

KlineCombineFrame _frame(
  int x1,
  int x2, {
  String fx = 'UNKNOWN',
  double high = 20,
  double low = 5,
  int count = 2,
}) =>
    KlineCombineFrame(
      x1: x1,
      x2: x2,
      t1: '',
      t2: '',
      high: high,
      low: low,
      fx: fx,
      count: count,
    );

bool _noShadow(K1Bar b) =>
    (b.open == b.high || b.open == b.low) &&
    (b.close == b.high || b.close == b.low) &&
    b.high >= b.low;

void main() {
  test('preFirstExtremeOrderDir：先低后高阳、先高后低阴、同根兜底阳', () {
    final lowFirst = [_bar(0, 11, 8), _bar(1, 15, 9)];
    expect(preFirstExtremeOrderDir(lowFirst, 0, 1), 1);
    final highFirst = [_bar(0, 15, 10), _bar(1, 11, 8)];
    expect(preFirstExtremeOrderDir(highFirst, 0, 1), -1);
    final sameBar = [_bar(0, 15, 8)];
    expect(preFirstExtremeOrderDir(sameBar, 0, 0), 1);
  });

  test('buildPreFirstHeadComposite：首框多根合成 idx=0 无影线、取真实极值不取框沿', () {
    final bars = [
      _bar(0, 11, 8, open: 10, close: 9.5),
      _bar(1, 15, 9),
      _bar(2, 12, 10, open: 11, close: 9),
    ];
    // 框沿故意放大到 20/5，结果必须用框内真实极值 15/8
    final unknown = buildPreFirstHeadComposite(
      bars: bars,
      parentHead: _frame(0, 2, high: 20, low: 5),
      asOf: 2,
      confirmed: false,
    )!;
    expect((unknown.open, unknown.high, unknown.low, unknown.close),
        (8.0, 15.0, 8.0, 15.0));
    expect(unknown.dir, 1);
    expect(_noShadow(unknown), isTrue);

    final top = buildPreFirstHeadComposite(
      bars: bars,
      parentHead: _frame(0, 2, fx: 'TOP'),
      asOf: 2,
      confirmed: true,
    )!;
    expect((top.open, top.high, top.low, top.close), (8.0, 15.0, 8.0, 15.0));
    expect(top.dir, 1);

    // 2026-12-26 用户确认：bars 最低 8.0 在首根 x=0（tpole == hx1），
    // BOTTOM 二元素成立时取消首框合成，返回 null；用 low 在 x=1 的 highFirst 测 BOTTOM 包络。
    expect(
      buildPreFirstHeadComposite(
        bars: bars,
        parentHead: _frame(0, 2, fx: 'BOTTOM'),
        asOf: 2,
        confirmed: true,
      ),
      isNull,
    );

    final highFirst = [
      _bar(0, 15, 10),
      _bar(1, 13, 8),
    ];
    final bottom = buildPreFirstHeadComposite(
      bars: highFirst,
      parentHead: _frame(0, 1, fx: 'BOTTOM'),
      asOf: 1,
      confirmed: true,
    )!;
    expect((bottom.open, bottom.high, bottom.low, bottom.close),
        (15.0, 15.0, 8.0, 8.0));
    expect(bottom.dir, -1);
    expect(_noShadow(bottom), isTrue);
    final down = buildPreFirstHeadComposite(
      bars: highFirst,
      parentHead: _frame(0, 1),
      asOf: 1,
      confirmed: false,
    )!;
    expect((down.open, down.high, down.low, down.close),
        (15.0, 15.0, 8.0, 8.0));
    expect(down.dir, -1);
  });

  test('buildPreFirstSingleHeadBar：开口射线 idx=0 收盘取反向极值、无影线', () {
    final bars = [
      _bar(0, 15, 10),
      _bar(1, 12, 8),
    ];
    final out = buildPreFirstSingleHeadBar(
      bars: bars,
      head: _frame(0, 0, fx: 'TOP', count: 1),
      asOf: 1,
    )!;
    expect((out.open, out.high, out.low, out.close), (15.0, 15.0, 8.0, 8.0));
    expect(out.dir, -1);
    expect(_noShadow(out), isTrue);
  });

  test('buildPreFirstDynamicK1Bars：动态首根 idx=0 无影线、取真实极值', () {
    final bars = [
      _bar(0, 11, 8, open: 10, close: 9.5),
      _bar(1, 15, 9),
      _bar(2, 12, 10, open: 11, close: 9),
    ];
    final out = buildPreFirstDynamicK1Bars(
      bars: bars,
      parentFrames: [_frame(0, 2, high: 20, low: 5)],
      asOf: 2,
    );
    expect(out.length, 1);
    expect((out[0].open, out[0].high, out[0].low, out[0].close),
        (8.0, 15.0, 8.0, 15.0));
    expect(_noShadow(out[0]), isTrue);

    // 首框单根 + TOP 章：开口射线收盘也贴到反向极值
    final single = buildPreFirstDynamicK1Bars(
      bars: [
        _bar(0, 15, 10),
        _bar(1, 12, 8),
      ],
      parentFrames: [_frame(0, 0, fx: 'TOP', count: 1)],
      asOf: 1,
    );
    expect(single.length, 1);
    expect((single[0].open, single[0].high, single[0].low, single[0].close),
        (15.0, 15.0, 8.0, 8.0));
    expect(_noShadow(single[0]), isTrue);
  });

  test('boxedFirstFractalCandleBars：首分型框 idx=0 无影线', () {
    final bars = [
      _bar(0, 11, 8),
      _bar(1, 15, 9),
      _bar(2, 12, 10),
    ];
    final units = [
      K1Bar(
        idx: 0,
        dir: 1,
        x1: 0,
        x2: 0,
        open: 10,
        high: 10,
        low: 10,
        close: 10,
        confirmX: 0,
      ),
    ];
    final out = boxedFirstFractalCandleBars(
      units: units,
      bars: bars,
      firstFractalX1: 0,
      firstFractalX2: 2,
      asOf: 2,
    );
    expect(out.first.open, 8.0);
    expect(out.first.close, 15.0);
    expect(_noShadow(out.first), isTrue);
  });

  test('preConfirmDefaultK1Bar：默认首根 idx=0 无影线', () {
    final bars = [
      _bar(0, 11, 8, open: 10, close: 9.5),
      _bar(1, 15, 9),
    ];
    final out = preConfirmDefaultK1Bar(bars, 1)!;
    expect((out.open, out.high, out.low, out.close), (8.0, 15.0, 8.0, 15.0));
    expect(_noShadow(out), isTrue);
  });
}