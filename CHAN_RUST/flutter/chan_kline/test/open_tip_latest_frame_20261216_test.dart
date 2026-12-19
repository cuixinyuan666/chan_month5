import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:flutter_test/flutter_test.dart';

/// 开口端点新口径（2026-12-16）：最后盖章框之后取最新（最右）合并框的方向极值首现根。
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
    bool preFirst = false,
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
        beforeFirstStandardFx: preFirst,
      );

  List<KlineBar> defaultLikeBars() {
    // 仿默认数据形态：
    // 底分型框 2..8 内含旧口径会命中的更高点 idx5@7.5；
    // 最新框 8..10 内最高价首现 idx9@7.0。
    const highs = [8.0, 10.0, 8.5, 7.0, 6.0, 7.5, 7.0, 6.5, 6.5, 7.0, 6.8];
    const lows = [7.0, 8.0, 7.5, 5.0, 5.5, 6.0, 6.0, 5.8, 6.0, 6.2, 6.1];
    return [
      for (var i = 0; i < highs.length; i++) bar(i, highs[i], lows[i]),
    ];
  }

  test('底分型开口向上：只在最新合并框内取最高价首现根，不回扫底分型自身框', () {
    final bars = defaultLikeBars();
    final frames = [
      frame(x1: 0, x2: 2, high: 10.0, low: 7.0, fx: 'TOP'),
      frame(x1: 2, x2: 8, high: 8.5, low: 5.0, fx: 'BOTTOM'),
      frame(x1: 8, x2: 10, high: 7.0, low: 6.0, fx: 'UNKNOWN'),
    ];
    final lines = linesFromStampedFrames(
      bars: bars,
      asOf: 10,
      frames: frames,
    );
    expect(lines.length, 2);
    expect(lines[0].asSolid, isTrue);
    expect(lines[0].begin.barIdx, 1);
    expect(lines[0].begin.price, 10.0);
    expect(lines[0].end.barIdx, 3);
    expect(lines[0].end.price, 5.0);

    final tip = lines[1];
    expect(tip.isOpenTip, isTrue);
    expect(tip.asSolid, isFalse);
    expect(tip.begin.barIdx, 3);
    expect(tip.begin.price, 5.0);
    expect(tip.end.barIdx, 9);
    expect(tip.end.price, 7.0);
    expect(tip.end.barIdx, isNot(5), reason: '不得落到分型自身框的旧高点 idx=5');
  });

  test('顶分型镜像：只在最新合并框内取最低价首现根', () {
    // 顶分型框 2..8 内含旧口径会命中的更低点 idx5@5.5；
    // 最新框 8..10 内最低价首现 idx9@6.0。
    const highs = [8.0, 7.0, 8.0, 10.0, 9.0, 7.0, 7.5, 8.0, 7.5, 7.0, 7.2];
    const lows = [7.0, 5.0, 6.0, 7.0, 7.5, 5.5, 6.5, 6.4, 6.2, 6.0, 6.1];
    final bars = [
      for (var i = 0; i < highs.length; i++) bar(i, highs[i], lows[i]),
    ];
    final frames = [
      frame(x1: 0, x2: 2, high: 8.0, low: 5.0, fx: 'BOTTOM'),
      frame(x1: 2, x2: 8, high: 10.0, low: 5.5, fx: 'TOP'),
      frame(x1: 8, x2: 10, high: 7.5, low: 6.0, fx: 'UNKNOWN'),
    ];
    final lines = linesFromStampedFrames(
      bars: bars,
      asOf: 10,
      frames: frames,
    );
    expect(lines.length, 2);
    final tip = lines[1];
    expect(tip.isOpenTip, isTrue);
    expect(tip.dir, -1);
    expect(tip.begin.barIdx, 3);
    expect(tip.begin.price, 10.0);
    expect(tip.end.barIdx, 9);
    expect(tip.end.price, 6.0);
    expect(tip.end.barIdx, isNot(5));
  });

  test('最新框内同价：取首次出现根（严格大于/小于才后移）', () {
    // 最新框 4..6 内 idx4 与 idx5 同为最高 9.0 → 取首次出现根 idx4。
    const highs = [8.0, 10.0, 8.0, 7.0, 9.0, 9.0, 8.0];
    const lows = [7.0, 8.0, 6.0, 5.0, 5.5, 6.0, 6.0];
    final bars = [
      for (var i = 0; i < highs.length; i++) bar(i, highs[i], lows[i]),
    ];
    final frames = [
      frame(x1: 0, x2: 2, high: 10.0, low: 7.0, fx: 'TOP'),
      frame(x1: 2, x2: 4, high: 8.0, low: 5.0, fx: 'BOTTOM'),
      frame(x1: 4, x2: 6, high: 9.0, low: 5.5, fx: 'UNKNOWN'),
    ];
    final lines = linesFromStampedFrames(
      bars: bars,
      asOf: 6,
      frames: frames,
    );
    expect(lines.length, 2);
    expect(lines[1].begin.barIdx, 3);
    expect(lines[1].begin.price, 5.0);
    expect(lines[1].end.barIdx, 4, reason: 'idx4 是框内最高 9.0 的首次出现根');
    expect(lines[1].end.price, 9.0);
  });

  test('多只未盖章框：明确取最后盖章框之后最右一只（frames.last）', () {
    const highs = [8.0, 10.0, 8.5, 7.0, 6.0, 7.5, 7.0, 6.5, 6.5, 9.0, 7.0, 7.5, 7.2];
    const lows = [7.0, 8.0, 7.5, 5.0, 5.5, 6.0, 6.0, 5.8, 6.0, 6.2, 6.1, 6.0, 6.0];
    final bars = [
      for (var i = 0; i < highs.length; i++) bar(i, highs[i], lows[i]),
    ];
    final frames = [
      frame(x1: 0, x2: 2, high: 10.0, low: 7.0, fx: 'TOP'),
      frame(x1: 2, x2: 8, high: 8.5, low: 5.0, fx: 'BOTTOM'),
      frame(x1: 8, x2: 10, high: 9.0, low: 6.0, fx: 'UNKNOWN'),
      frame(x1: 10, x2: 12, high: 7.5, low: 6.0, fx: 'UNKNOWN'),
    ];
    final lines = linesFromStampedFrames(
      bars: bars,
      asOf: 12,
      frames: frames,
    );
    expect(lines.length, 2);
    final tip = lines[1];
    expect(tip.end.barIdx, 11,
        reason: '取最右未盖章框 10..12 的最高价首现根，不取中间框 8..10');
    expect(tip.end.price, 7.5);
  });

  test('交界 K 恰为分型极点：跳过与起点同根，在框内剩余 K 取极值首现根', () {
    // 底分型框 2..4 极点落在交界 K idx4（low=5）；最新框 4..6 中 idx4 high=7.5 最高，
    // 但它与起点同根 → 跳过，取剩余 K 的最高 7.0@idx5。
    const highs = [8.0, 10.0, 8.0, 7.0, 7.5, 7.0, 6.5];
    const lows = [7.0, 8.0, 6.0, 5.5, 5.0, 6.0, 5.8];
    final bars = [
      for (var i = 0; i < highs.length; i++) bar(i, highs[i], lows[i]),
    ];
    final frames = [
      frame(x1: 0, x2: 2, high: 10.0, low: 7.0, fx: 'TOP'),
      frame(x1: 2, x2: 4, high: 8.0, low: 5.0, fx: 'BOTTOM'),
      frame(x1: 4, x2: 6, high: 7.5, low: 5.8, fx: 'UNKNOWN'),
    ];
    final lines = linesFromStampedFrames(
      bars: bars,
      asOf: 6,
      frames: frames,
    );
    expect(lines.length, 2);
    final tip = lines[1];
    expect(tip.begin.barIdx, 4);
    expect(tip.begin.price, 5.0);
    expect(tip.end.barIdx, 5);
    expect(tip.end.price, 7.0);
    expect(tip.end.barIdx, isNot(tip.begin.barIdx));
  });

  test('交界 K 是分型极点且最新框只剩这一根：不画开口虚线（不回退旧扫价）', () {
    const highs = [8.0, 10.0, 8.0, 7.0, 7.5];
    const lows = [7.0, 8.0, 6.0, 5.5, 5.0];
    final bars = [
      for (var i = 0; i < highs.length; i++) bar(i, highs[i], lows[i]),
    ];
    final frames = [
      frame(x1: 0, x2: 2, high: 10.0, low: 7.0, fx: 'TOP'),
      frame(x1: 2, x2: 4, high: 8.0, low: 5.0, fx: 'BOTTOM'),
      frame(x1: 4, x2: 4, high: 7.5, low: 5.0, fx: 'UNKNOWN'),
    ];
    final lines = linesFromStampedFrames(
      bars: bars,
      asOf: 4,
      frames: frames,
    );
    expect(lines.length, 1, reason: '只剩零长度开口虚线时不画');
    expect(lines.single.asSolid, isTrue);
  });

  test('最后盖章框就是最右框（无更新框）：保留旧扫价兜底', () {
    final bars = defaultLikeBars();
    final frames = [
      frame(x1: 0, x2: 2, high: 10.0, low: 7.0, fx: 'TOP'),
      frame(x1: 2, x2: 8, high: 8.5, low: 5.0, fx: 'BOTTOM'),
    ];
    final lines = linesFromStampedFrames(
      bars: bars,
      asOf: 10,
      frames: frames,
    );
    expect(lines.length, 2);
    final tip = lines[1];
    expect(tip.isOpenTip, isTrue);
    expect(tip.begin.barIdx, 3);
    expect(tip.end.barIdx, 5, reason: '无更新框时沿用旧扫价 from 53..asOf');
    expect(tip.end.price, 7.5);
  });

  test('首分型前二元素章阶段：右组框（最新框）反向极值口径保持一致', () {
    const highs = [8.0, 10.0, 8.0, 7.0, 6.5, 6.8, 6.2];
    const lows = [7.0, 8.0, 6.0, 5.0, 5.5, 5.8, 5.2];
    final bars = [
      for (var i = 0; i < highs.length; i++) bar(i, highs[i], lows[i]),
    ];
    final frames = [
      frame(x1: 0, x2: 2, high: 10.0, low: 7.0, fx: 'TOP', preFirst: true),
      frame(x1: 2, x2: 6, high: 8.0, low: 5.0, fx: 'UNKNOWN', preFirst: true),
    ];
    final lines = linesFromStampedFrames(
      bars: bars,
      asOf: 6,
      frames: frames,
    );
    expect(lines.length, 1);
    expect(lines.single.isOpenTip, isTrue);
    expect(lines.single.begin.barIdx, 1);
    expect(lines.single.end.barIdx, 3, reason: '首框 TOP → 最新框内最低价 5.0@3');
    expect(lines.single.end.price, 5.0);
  });
}