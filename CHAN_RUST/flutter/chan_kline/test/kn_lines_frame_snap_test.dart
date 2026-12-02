import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:flutter_test/flutter_test.dart';

/// 口径A（2026-12-03 用户确认）：
/// 每只合并框只出一个顶点（框内极高/极低），连线只在相邻两只框之间；
/// 两端框都有分型章才画实线，任一端 UNKNOWN 就是构建中虚线。
///
/// 这里用 002003 1m K1 在 idx=133 / 134 的真实形态做合成复现：
///  - 首框 0..104 顶（极高 12.33@93、极低 12.13）
///  - 第二框 104..133（133 时无章 → 134 盖上底章，极低 11.98@127、极高 12.18）
///  - 第三框 133..134 无章
/// 生成侧在 133 会把顶点从 93 换成框内 117/12.17，吸附后必须回到 93→127。
void main() {
  List<KlineBar> makeBars() {
    final bars = <KlineBar>[];
    for (var i = 0; i < 200; i++) {
      bars.add(KlineBar(
        idx: i,
        timeMs: 0,
        timeText: 't$i',
        open: 12.0,
        high: 12.02,
        low: 12.00,
        close: 12.0,
        volume: 0,
        amount: 0,
      ));
    }
    // 框内极值所在根
    bars[93] = _bar(93, high: 12.33, low: 12.20);
    bars[108] = _bar(108, high: 12.18, low: 12.10);
    bars[127] = _bar(127, low: 11.98, high: 12.02);
    bars[134] = _bar(134, high: 12.09, low: 11.98);
    return bars;
  }

  KlineCombineFrame frame({
    required int x1,
    required int x2,
    required String fx,
    required double high,
    required double low,
  }) =>
      KlineCombineFrame(
        x1: x1,
        x2: x2,
        t1: '',
        t2: '',
        high: high,
        low: low,
        fx: fx,
        count: x2 - x1 + 1,
      );

  DisplayBuildingLine line(int b, double bp, int e, double ep,
          {bool solid = false, bool tip = false}) =>
      DisplayBuildingLine(
        begin: LevelLineEndpoint(barIdx: b, price: bp),
        end: LevelLineEndpoint(barIdx: e, price: ep),
        dir: ep >= bp ? 1 : -1,
        unitIdx: -1,
        anchorX: b,
        beginSrc: 'confirm',
        endSrc: tip ? 'open' : 'judgment',
        asSolid: solid,
        isOpenTip: tip,
      );

  test('133：第二框未成章 → 只剩 93→127 虚线，44→93 与框内 117 不再单独成线', () {
    final bars = makeBars();
    final frames = [
      frame(x1: 0, x2: 104, fx: 'TOP', high: 12.33, low: 12.13),
      frame(x1: 104, x2: 133, fx: 'UNKNOWN', high: 12.18, low: 11.98),
    ];
    final out = snapBuildingLinesToAdjacentFrames(
      lines: [
        line(44, 11.97, 93, 12.33, solid: true),
        line(93, 12.33, 117, 12.17, solid: true), // 顶点拼接出来的跨框段
        line(117, 12.17, 127, 11.98, tip: true),
      ],
      frames: frames,
      bars: bars,
    );
    expect(out.length, 1);
    expect(out.single.begin.barIdx, 93);
    expect(out.single.begin.price, 12.33);
    expect(out.single.end.barIdx, 127);
    expect(out.single.end.price, 11.98);
    expect(out.single.asSolid, isFalse, reason: '第二框还没成章，必须仍是虚线');
    expect(out.single.isOpenTip, isTrue);
  });

  test('134：第二框盖上底章 → 93→127 转实线，再接 127→134 开口尖端', () {
    final bars = makeBars();
    final frames = [
      frame(x1: 0, x2: 104, fx: 'TOP', high: 12.33, low: 12.13),
      frame(x1: 104, x2: 133, fx: 'BOTTOM', high: 12.18, low: 11.98),
      frame(x1: 133, x2: 134, fx: 'UNKNOWN', high: 12.09, low: 11.98),
    ];
    final out = snapBuildingLinesToAdjacentFrames(
      lines: [
        line(44, 11.97, 93, 12.33, solid: true),
        line(93, 12.33, 117, 12.17, solid: true),
        line(117, 12.17, 127, 11.98, solid: true),
        line(127, 11.98, 134, 12.09, tip: true),
      ],
      frames: frames,
      bars: bars,
    );
    expect(out.length, 2);
    expect(out[0].begin.barIdx, 93);
    expect(out[0].end.barIdx, 127);
    expect(out[0].asSolid, isTrue, reason: '两个框都有章，首段必须转实线');
    expect(out[1].begin.barIdx, 127);
    expect(out[1].end.barIdx, 134);
    expect(out[1].asSolid, isFalse);
    expect(out[1].isOpenTip, isTrue);
  });

  test('只有一只合并框时整层没有连线', () {
    final out = snapBuildingLinesToAdjacentFrames(
      lines: [line(1, 12.0, 2, 12.1, tip: true)],
      frames: [frame(x1: 0, x2: 5, fx: 'UNKNOWN', high: 12.1, low: 12.0)],
      bars: makeBars(),
    );
    expect(out, isEmpty);
  });
}

KlineBar _bar(int idx, {required double high, required double low}) => KlineBar(
      idx: idx,
      timeMs: 0,
      timeText: 't$idx',
      open: low,
      high: high,
      low: low,
      close: low,
      volume: 0,
      amount: 0,
    );
