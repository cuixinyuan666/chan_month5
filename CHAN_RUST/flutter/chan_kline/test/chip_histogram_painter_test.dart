import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:chan_kline/widgets/kline_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ChipProfileData _profile({
  required double step,
  required List<(double price, double total)> buckets,
}) {
  final prices = <double>[];
  final s = <double>[];
  final b = <double>[];
  final w = <double>[];
  final total = <double>[];
  var maxTotal = 0.0;
  for (final (price, mass) in buckets) {
    if (mass <= 0) continue;
    prices.add(price);
    s.add(0);
    b.add(mass);
    w.add(0);
    total.add(mass);
    if (mass > maxTotal) maxTotal = mass;
  }
  return ChipProfileData(
    profileId: 'test',
    cutoffX: 0,
    bucketStep: step,
    prices: prices,
    s: s,
    b: b,
    w: w,
    total: total,
    maxTotal: maxTotal,
  );
}

void main() {
  test('可见价段重采样：条数等于档数，柱高不受历史远端大筹码影响', () {
    // 全历史远端 30 元有一大堆筹码（历史高价区），可见价段 1.0~2.0 有一小撮：
    // 按可见价段归一，远端筹码不能把可见柱压扁，也不能变成一整块。
    final buckets = <(double, double)>[];
    for (var k = 120; k < 180; k++) {
      final p = k * 0.01;
      // 1.45 附近单峰：两端 0，中间 1。
      final t = 1.0 - ((p - 1.5).abs() / 0.3).clamp(0.0, 1.0);
      buckets.add((p, t));
    }
    buckets.add((30.0, 1e9));
    final profile = _profile(step: 0.01, buckets: buckets);

    final values = ChipHistogramPainter.sampleVisibleBars(
      profile: profile,
      priceMin: 1.0,
      priceMax: 2.0,
      bins: 40,
    );
    expect(values.length, 40);
    var peak = 0.0;
    var peakIdx = 0;
    for (var i = 0; i < values.length; i++) {
      if (values[i] > peak) {
        peak = values[i];
        peakIdx = i;
      }
    }
    // 峰应落在 1.5 附近（(1.5-1.0)/1.0*40 = 20），而不是被 30 元筹码压到 0。
    expect(peak, greaterThan(0));
    expect(peakIdx, inInclusiveRange(15, 25));

    final ratios = ChipHistogramPainter.stretchRatios(values, 5);
    expect(ratios.length, 40);
    final nonZero = ratios.where((r) => r > 0.08).length;
    // 单峰剖面：可见段内应有多条不同长度的柱，而不是一根满宽色块。
    expect(nonZero, greaterThan(6));
    expect(ratios.reduce(math.max), closeTo(1.0, 1e-9));
    expect(ratios.reduce(math.min), lessThan(0.5));

    // 档数可调：32/200 条，长度跟随设置；端点价段（价 1.0 起）无筹码不虚高。
    final v32 = ChipHistogramPainter.sampleVisibleBars(
      profile: profile,
      priceMin: 1.0,
      priceMax: 2.0,
      bins: 32,
    );
    final v200 = ChipHistogramPainter.sampleVisibleBars(
      profile: profile,
      priceMin: 1.0,
      priceMax: 2.0,
      bins: 200,
    );
    expect(v32.length, 32);
    expect(v200.length, 200);
    expect(v32.first, closeTo(0, 1e-9));
    expect(v32.last, closeTo(0, 1e-9));
  });

  test('对比度拉伸 gamma 与 ChipProfilePainter 同口径（1/(1+stretch*0.08)）', () {
    final ratios = ChipHistogramPainter.stretchRatios(
      [1.0, 0.5, 0.25, 0.0],
      5,
    );
    final gamma = 1.0 / (1.0 + 5 * 0.08);
    expect(ratios[0], closeTo(1.0, 1e-12));
    expect(ratios[1], closeTo(math.pow(0.5, gamma).toDouble(), 1e-12));
    expect(ratios[2], closeTo(math.pow(0.25, gamma).toDouble(), 1e-12));
    expect(ratios[3], 0.0);
    // 档位越夸张，比例越接近峰（拉伸更明显）。
    final more = ChipHistogramPainter.stretchRatios([1.0, 0.5], 20);
    expect(more[1], greaterThan(ratios[1]));
  });

  test('稀疏细桶跨档求平均：不把空桶当成筹码，也不丢桶内量', () {
    // 0.01 桶宽、仅 1.00~1.04 有量，可见段 1.00~1.40 分 8 条（每条 0.05）：
    // 第 0 条含 1.00~1.04 的量（4 个桶 × 1），其余条为 0；条内平均而非总量。
    final profile = _profile(step: 0.01, buckets: [
      (1.00, 1.0),
      (1.01, 1.0),
      (1.02, 1.0),
      (1.03, 1.0),
    ]);
    final v = ChipHistogramPainter.sampleVisibleBars(
      profile: profile,
      priceMin: 1.0,
      priceMax: 1.4,
      bins: 8,
    );
    expect(v.length, 8);
    expect(v[0], greaterThan(0));
    for (var i = 1; i < v.length; i++) {
      expect(v[i], closeTo(0, 1e-12));
    }
    // 条内平均：4 个桶、每条宽 0.05（5 个桶）= 4/5。
    expect(v[0], closeTo(0.8, 1e-9));
  });

  test('绘制按收盘价分色（下红上绿）+ 右留价签槽 + 黄虚线收盘', () async {
    final buckets = <(double, double)>[];
    for (var k = 100; k < 200; k++) {
      buckets.add((k * 0.01, 1.0));
    }
    final profile = _profile(step: 0.01, buckets: buckets);
    const w = 140.0;
    const h = 220.0;
    const top = 10.0;
    const bottom = 210.0;
    const plotRight = 12.0;
    double yOf(double p) => top + (2.0 - p) / 1.0 * (bottom - top);

    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, w, h),
      Paint()..color = const Color(0xFFF6F7F9),
    );
    ChipHistogramPainter.draw(
      canvas: canvas,
      profile: profile,
      close: 1.5,
      plotRight: plotRight,
      plotTop: top,
      plotBottom: bottom,
      priceMin: 1.0,
      priceMax: 2.0,
      yOfPrice: yOf,
      paneWidth: 96,
      bins: 32,
      stretchLevel: 1,
    );
    final img = await rec.endRecording().toImage(w.toInt(), h.toInt());
    final data = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final Uint8List px = data.buffer.asUint8List();
    ({int r, int g, int b, int a}) at(int x, int y) {
      final i = (y * w.toInt() + x) * 4;
      return (r: px[i], g: px[i + 1], b: px[i + 2], a: px[i + 3]);
    }

    // 柱区右边界 = plotRight + paneWidth - 24 = 84；取靠右的柱内像素。
    final barX = 60;
    final closeY = yOf(1.5).round(); // 110
    final below = at(barX, closeY + 30); // 价 < 收盘 → 获利盘红
    final above = at(barX, closeY - 30); // 价 > 收盘 → 套牢盘绿
    expect(below.r, greaterThan(below.g));
    expect(above.g, greaterThan(above.r));
    // 绘制像素不透明（底板为不透明画布底色）。
    expect(below.a, 255);
    expect(above.a, 255);

    // 右侧价签槽（x > 84）：不被柱覆盖，保持画布底色（浅灰）。
    final gutter = at(92, closeY + 30);
    expect(gutter.r, greaterThan(200));
    expect(gutter.g, greaterThan(200));
    expect(gutter.b, greaterThan(200));

    // 收盘价黄虚线：收盘价一行附近存在黄色像素（R/G 高、B 低）。
    var yellow = 0;
    for (var x = 14; x < 54; x++) {
      for (var dy = -2; dy <= 2; dy++) {
        final c = at(x, closeY + dy);
        if (c.r > 200 && c.g > 150 && c.b < 110) yellow++;
      }
    }
    expect(yellow, greaterThan(0));
  });
}
