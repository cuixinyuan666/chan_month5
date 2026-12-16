import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/models/k1_bar.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:flutter_test/flutter_test.dart';

/// 步骤 B：开口端点按承载单元取价 + 同根极点去重记录修复（2026-12-16）。
void main() {
  KlineBar bar(int idx, double high, double low) => KlineBar(
        idx: idx,
        timeMs: idx,
        timeText: 't$idx',
        open: low,
        high: high,
        low: low,
        close: high,
        volume: 1,
        amount: 1,
      );

  KlineCombineFrame frame({
    required int x1,
    required int x2,
    required double high,
    required double low,
    required String fx,
  }) =>
      KlineCombineFrame(
        x1: x1,
        x2: x2,
        t1: 't$x1',
        t2: 't$x2',
        high: high,
        low: low,
        fx: fx,
        count: x2 - x1 + 1,
      );

  K1Bar unit(
    int idx,
    int x1,
    int x2, {
    required double open,
    required double high,
    required double low,
    required double close,
  }) =>
      K1Bar(
        idx: idx,
        dir: close >= open ? 1 : -1,
        x1: x1,
        x2: x2,
        open: open,
        high: high,
        low: low,
        close: close,
        confirmX: x2,
      );

  test('同根极点去重：后一只盖章框仍推进最后身份、方向与起点价', () {
    const highs = [8.0, 9.0, 11.0, 7.0, 6.0, 8.0, 7.5];
    const lows = [7.0, 6.0, 1.0, 3.0, 4.0, 5.0, 5.5];
    final bars = [
      for (var i = 0; i < highs.length; i++) bar(i, highs[i], lows[i]),
    ];
    final frames = [
      frame(x1: 0, x2: 2, high: 11.0, low: 1.0, fx: 'TOP'),
      frame(x1: 2, x2: 4, high: 11.0, low: 1.0, fx: 'BOTTOM'),
      frame(x1: 4, x2: 6, high: 8.0, low: 4.0, fx: 'UNKNOWN'),
    ];
    final lines = linesFromStampedFrames(
      bars: bars,
      asOf: 6,
      frames: frames,
    );
    expect(lines.length, 1, reason: '两极点在交界 K idx2 同根，不重复出顶点');
    final tip = lines.single;
    expect(tip.isOpenTip, isTrue);
    expect(tip.dir, 1, reason: '最后盖章框是 BOTTOM，开口方向向上');
    expect(tip.begin.barIdx, 2);
    expect(tip.begin.price, 1.0, reason: '起点端点取后一只盖章框的极点');
    expect(tip.end.barIdx, 5);
    expect(tip.end.price, 8.0);
  });

  test('更新框必须是未盖章框：最右框已盖章时 helper 直接返回 null', () {
    const highs = [8.0, 9.0, 11.0, 7.0, 6.0];
    const lows = [7.0, 6.0, 1.0, 3.0, 4.0];
    final bars = [
      for (var i = 0; i < highs.length; i++) bar(i, highs[i], lows[i]),
    ];
    final frames = [
      frame(x1: 0, x2: 2, high: 11.0, low: 1.0, fx: 'TOP'),
      frame(x1: 2, x2: 4, high: 7.0, low: 3.0, fx: 'BOTTOM'),
    ];
    final ep = latestFrameOpenTipEndpoint(
      bars: bars,
      frames: frames,
      lastStampedFrameIndex: 0,
      openDir: -1,
      asOf: 4,
      startPoleBarIdx: 2,
    );
    expect(ep, isNull);
  });

  test('承载单元取价：升单元高点在 x2、降单元低点在 x2，不看 K0 原始 K 极值', () {
    final bars = [
      for (var i = 0; i < 15; i++)
        bar(i, i == 10 ? 99.0 : 6.0, i == 12 ? 2.0 : 4.0),
    ];
    final frames = [
      frame(x1: 0, x2: 2, high: 10.0, low: 5.0, fx: 'TOP'),
      frame(x1: 8, x2: 14, high: 9.0, low: 3.0, fx: 'UNKNOWN'),
    ];
    final up = unit(0, 8, 11, open: 5, high: 9, low: 4, close: 8);
    final down = unit(1, 12, 14, open: 8, high: 8.5, low: 3, close: 4);

    final topEp = latestFrameOpenTipEndpoint(
      bars: bars,
      frames: frames,
      lastStampedFrameIndex: 0,
      openDir: 1,
      asOf: 14,
      startPoleBarIdx: 1,
      poleUnits: [up, down],
    );
    expect(topEp, isNotNull);
    expect(topEp!.barIdx, 11, reason: '升单元高点端在 x2');
    expect(topEp.price, 9.0, reason: '取单元 high，不取 K0 idx10 的 99');

    final bottomEp = latestFrameOpenTipEndpoint(
      bars: bars,
      frames: frames,
      lastStampedFrameIndex: 0,
      openDir: -1,
      asOf: 14,
      startPoleBarIdx: 1,
      poleUnits: [up, down],
    );
    expect(bottomEp, isNotNull);
    expect(bottomEp!.barIdx, 14, reason: '降单元低点端在 x2');
    expect(bottomEp.price, 3.0);

    final downHighEp = latestFrameOpenTipEndpoint(
      bars: bars,
      frames: frames,
      lastStampedFrameIndex: 0,
      openDir: 1,
      asOf: 14,
      startPoleBarIdx: 1,
      poleUnits: [down],
    );
    expect(downHighEp, isNotNull);
    expect(downHighEp!.barIdx, 12, reason: '降单元高点端在 x1');
    expect(downHighEp.price, 8.5);
  });

  test('K1 回映：单元极值同价先现在内部 K 时取该首现根（68 同高不漂）', () {
    const highs = [9.0, 9.0, 9.0, 9.0, 9.0, 9.0, 9.5, 10.0, 10.0, 9.8];
    const lows = [8.0, 8.0, 8.0, 8.0, 8.0, 8.0, 8.5, 8.0, 8.2, 8.0];
    final bars = [
      for (var i = 0; i < highs.length; i++) bar(i, highs[i], lows[i]),
    ];
    final frames = [
      frame(x1: 0, x2: 4, high: 9.0, low: 8.0, fx: 'BOTTOM'),
      frame(x1: 4, x2: 9, high: 10.0, low: 8.0, fx: 'UNKNOWN'),
    ];
    // 升单元 6..8，high=10.0，端点在 x2=8；K0 idx7 同价先现。
    final up = unit(0, 6, 8, open: 8.5, high: 10.0, low: 8.0, close: 9.5);
    final ep = latestFrameOpenTipEndpoint(
      bars: bars,
      frames: frames,
      lastStampedFrameIndex: 0,
      openDir: 1,
      asOf: 9,
      startPoleBarIdx: 4,
      poleUnits: [up],
      refineUnitEndpointToFirstBar: true,
    );
    expect(ep, isNotNull);
    expect(ep!.barIdx, 7, reason: '单元端在 8，但同价首现 K0 在 7');
    expect(ep.price, 10.0);
  });

  test('单根单元 x1==x2 取本根', () {
    final bars = [for (var i = 0; i < 15; i++) bar(i, 6.0, 4.0)];
    final frames = [
      frame(x1: 0, x2: 2, high: 10.0, low: 5.0, fx: 'TOP'),
      frame(x1: 8, x2: 14, high: 9.0, low: 3.0, fx: 'UNKNOWN'),
    ];
    final one = unit(0, 10, 10, open: 7, high: 8, low: 6, close: 7);
    final topEp = latestFrameOpenTipEndpoint(
      bars: bars,
      frames: frames,
      lastStampedFrameIndex: 0,
      openDir: 1,
      asOf: 14,
      startPoleBarIdx: 1,
      poleUnits: [one],
    );
    expect(topEp, isNotNull);
    expect(topEp!.barIdx, 10);
    expect(topEp.price, 8.0);

    final bottomEp = latestFrameOpenTipEndpoint(
      bars: bars,
      frames: frames,
      lastStampedFrameIndex: 0,
      openDir: -1,
      asOf: 14,
      startPoleBarIdx: 1,
      poleUnits: [one],
    );
    expect(bottomEp, isNotNull);
    expect(bottomEp!.barIdx, 10);
    expect(bottomEp.price, 6.0);
  });

  test('单元极点与起点同根：跳过；没有别的端点时返回 null 且不退回 K0 扫价', () {
    final bars = [
      for (var i = 0; i < 8; i++)
        bar(i, i == 5 ? 99.0 : 6.0, i == 5 ? 1.0 : 4.0),
    ];
    final frames = [
      frame(x1: 0, x2: 2, high: 10.0, low: 5.0, fx: 'TOP'),
      frame(x1: 4, x2: 6, high: 9.0, low: 3.0, fx: 'UNKNOWN'),
    ];
    final u = unit(0, 4, 6, open: 5, high: 9, low: 3, close: 8);
    final ep = latestFrameOpenTipEndpoint(
      bars: bars,
      frames: frames,
      lastStampedFrameIndex: 0,
      openDir: 1,
      asOf: 6,
      startPoleBarIdx: 6,
      poleUnits: [u],
    );
    expect(ep, isNull);
  });

  test('优先完整落在最新框内的单元；没有完整单元才取左端在框内的单元', () {
    final bars = [for (var i = 0; i < 20; i++) bar(i, i == 10 ? 99.0 : 6.0, 4.0)];
    final frames = [
      frame(x1: 0, x2: 2, high: 10.0, low: 5.0, fx: 'TOP'),
      frame(x1: 8, x2: 14, high: 9.0, low: 3.0, fx: 'UNKNOWN'),
    ];
    final partial =
        unit(0, 9, 16, open: 9, high: 99, low: 3, close: 4);
    final complete =
        unit(1, 10, 13, open: 5, high: 8, low: 4, close: 7);

    final epComplete = latestFrameOpenTipEndpoint(
      bars: bars,
      frames: frames,
      lastStampedFrameIndex: 0,
      openDir: 1,
      asOf: 14,
      startPoleBarIdx: 1,
      poleUnits: [partial, complete],
    );
    expect(epComplete, isNotNull);
    expect(epComplete!.barIdx, 13);
    expect(epComplete.price, 8.0, reason: '完整单元优先，不取部分单元的 99');

    final epPartial = latestFrameOpenTipEndpoint(
      bars: bars,
      frames: frames,
      lastStampedFrameIndex: 0,
      openDir: 1,
      asOf: 14,
      startPoleBarIdx: 1,
      poleUnits: [partial],
    );
    expect(epPartial, isNotNull);
    expect(epPartial!.barIdx, 9, reason: '部分单元左端在框内，降单元高点取 x1');
    expect(epPartial.price, 99.0);
  });

  test('单元列表为空才退回 K0 原始 K 扫价', () {
    final bars = [for (var i = 0; i < 15; i++) bar(i, i == 12 ? 50.0 : 6.0, 4.0)];
    final frames = [
      frame(x1: 0, x2: 2, high: 10.0, low: 5.0, fx: 'TOP'),
      frame(x1: 8, x2: 14, high: 9.0, low: 3.0, fx: 'UNKNOWN'),
    ];
    final ep = latestFrameOpenTipEndpoint(
      bars: bars,
      frames: frames,
      lastStampedFrameIndex: 0,
      openDir: 1,
      asOf: 14,
      startPoleBarIdx: 1,
    );
    expect(ep, isNotNull);
    expect(ep!.barIdx, 12);
    expect(ep.price, 50.0);
  });

  test('同价取先出现根（端点 barIdx 小者优先）', () {
    final bars = [for (var i = 0; i < 15; i++) bar(i, 6.0, 4.0)];
    final frames = [
      frame(x1: 0, x2: 2, high: 10.0, low: 5.0, fx: 'TOP'),
      frame(x1: 8, x2: 14, high: 9.0, low: 3.0, fx: 'UNKNOWN'),
    ];
    final u0 = unit(0, 8, 11, open: 5, high: 9, low: 4, close: 8);
    final u1 = unit(1, 12, 14, open: 8, high: 9, low: 3, close: 4);
    final ep = latestFrameOpenTipEndpoint(
      bars: bars,
      frames: frames,
      lastStampedFrameIndex: 0,
      openDir: 1,
      asOf: 14,
      startPoleBarIdx: 1,
      poleUnits: [u0, u1],
    );
    expect(ep, isNotNull);
    expect(ep!.barIdx, 11);
    expect(ep.price, 9.0);
  });
}