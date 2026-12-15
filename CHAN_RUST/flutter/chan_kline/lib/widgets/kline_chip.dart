import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/chip_config.dart';
import 'package:chan_kline/theme/app_palette.dart';

/// Rust/Dart 共用的筹码分桶结果。
class ChipProfileData {
  const ChipProfileData({
    required this.profileId,
    required this.cutoffX,
    required this.bucketStep,
    required this.prices,
    required this.s,
    required this.b,
    required this.total,
    required this.maxTotal,
    this.w = const [],
    this.source = 'rust',
  });

  final String profileId;
  final int cutoffX;
  final double bucketStep;
  final List<double> prices;
  final List<double> s;
  final List<double> b;
  /// 灰度（无方向分笔），total=s+b+w
  final List<double> w;
  final List<double> total;
  final double maxTotal;
  final String source;

  bool get isEmpty => prices.isEmpty || maxTotal <= 0;

  factory ChipProfileData.fromJson(Map<String, dynamic> json) {
    List<double> f64List(dynamic v) {
      if (v is! List) return const [];
      return v.map((e) => (e as num).toDouble()).toList();
    }

    return ChipProfileData(
      profileId: json['profile_id']?.toString() ?? '',
      cutoffX: (json['cutoff_x'] as num?)?.toInt() ?? -1,
      bucketStep: (json['bucket_step'] as num?)?.toDouble() ?? 0.1,
      prices: f64List(json['prices']),
      s: f64List(json['s']),
      b: f64List(json['b']),
      w: f64List(json['w']),
      total: f64List(json['total']),
      maxTotal: (json['max_total'] as num?)?.toDouble() ?? 0,
      source: json['source']?.toString() ?? 'rust',
    );
  }

  /// 局部峰索引（v >= 左邻 && v > 右邻，平顶峰取右端）。
  List<int> peakIndices() {
    final n = total.length;
    if (n == 0) return const [];
    final out = <int>[];
    for (var i = 0; i < n; i++) {
      final v = total[i];
      if (v <= 0) continue;
      final leftOk = i == 0 || v >= total[i - 1];
      final rightOk = i + 1 >= n || v > total[i + 1];
      if (leftOk && rightOk) out.add(i);
    }
    return out;
  }
}

/// 右侧筹码窗格的并排分栏（「峰线」与「直方图」可同时显示，共用价格纵轴）。
///
/// 列序固定：**峰线在内**（贴主图，延长线直达主图不跨栏）、**直方图在外**（靠窗口右缘，
/// 自带右侧价签槽）。单列时宽度恒为 `paneWidth`；双列时每列以 `paneWidth` 为基准宽，
/// 总宽封顶窗口宽度的 [maxWindowFraction]（分窗窄格时两列等比缩，保证 K 线仍可读）。
class ChipPaneColumns {
  const ChipPaneColumns({
    required this.peakWidth,
    required this.histogramWidth,
  });

  final double peakWidth;
  final double histogramWidth;

  double get totalWidth => peakWidth + histogramWidth;
  bool get isEmpty => totalWidth <= 0;

  /// 双列总宽占窗口宽度的上限（单列不受此限，保持旧行为）。
  static const double maxWindowFraction = 0.38;
  static const double minSingleWidth = 24;

  static ChipPaneColumns resolve({
    required double windowWidth,
    required double paneWidth,
    required bool showPeak,
    required bool showHistogram,
  }) {
    final base = math.max(minSingleWidth, paneWidth);
    if (!showPeak && !showHistogram) {
      return const ChipPaneColumns(peakWidth: 0, histogramWidth: 0);
    }
    if (showPeak && !showHistogram) {
      return ChipPaneColumns(peakWidth: base, histogramWidth: 0);
    }
    if (!showPeak && showHistogram) {
      return ChipPaneColumns(peakWidth: 0, histogramWidth: base);
    }
    final capped = math.max(base, windowWidth * maxWindowFraction);
    final total = math.min(base * 2, capped);
    final each = total / 2;
    return ChipPaneColumns(peakWidth: each, histogramWidth: each);
  }

  @override
  bool operator ==(Object other) =>
      other is ChipPaneColumns &&
      other.peakWidth == peakWidth &&
      other.histogramWidth == histogramWidth;

  @override
  int get hashCode => Object.hash(peakWidth, histogramWidth);
}

/// 主图「筹码分布直方图」画笔（价格纵轴与主图共用，横条右对齐向左伸）。
///
/// 数据与「筹码分布·峰线」同源（[ChipProfileData]，按 [ChipProfileData.bucketStep]
/// 细桶累计），渲染时把**可见价段**重采样成 [bins] 条：
/// * 每根柱高 = 可见价段 / 档数，不再受全历史价格跨度影响（旧实现按全历史档高并
///   clamp 60px，全历史底座一撑大就糊成整块色块）；
/// * 获利盘（收盘价以下）红、套牢盘（以上）绿，右端实、左端渐淡；
/// * 收盘价黄虚线；右侧留价签槽，不再压住主图价格刻度。
abstract final class ChipHistogramPainter {
  static const Color profitColor = Color(0xFFF43F5E);
  static const Color trappedColor = Color(0xFF22C55E);
  static const Color closeColor = Color(0xFFEAB308);

  /// 窗格右侧给主图价签让出的槽宽（逻辑像素）。
  static const double labelGutter = 24;

  /// 把 [profile] 在 [priceMin, priceMax] 可见价段上的筹码量按价格均分成 [bins] 条
  /// （返回低 → 高）。每条取该价段内的平均筹码密度：细桶跨档时自动平滑，档数越大越细。
  static List<double> sampleVisibleBars({
    required ChipProfileData profile,
    required double priceMin,
    required double priceMax,
    required int bins,
  }) {
    if (bins <= 0 || profile.prices.isEmpty || profile.total.isEmpty) {
      return const [];
    }
    final lo = math.min(priceMin, priceMax);
    final hi = math.max(priceMin, priceMax);
    final span = hi - lo;
    final out = List<double>.filled(bins, 0);
    if (!(span > 0) || !span.isFinite) return out;

    final step = profile.bucketStep > 1e-9 ? profile.bucketStep : 0.01;
    final kLo = (lo / step).floor();
    final kHi = (hi / step).ceil();
    final nFine = kHi - kLo + 1;
    if (nFine <= 0 || nFine > 200000) return out;

    // 可见价段内的细桶（profile.prices 是桶下沿 k*step；稀疏，缺桶为 0）。
    final dense = List<double>.filled(nFine, 0);
    final n = math.min(profile.prices.length, profile.total.length);
    for (var i = 0; i < n; i++) {
      final k = (profile.prices[i] / step).round();
      if (k < kLo || k > kHi) continue;
      dense[k - kLo] += profile.total[i];
    }
    // 前缀和：桶 k（单位：sum total）覆盖 [k*step, (k+1)*step)。
    final pref = List<double>.filled(nFine + 1, 0);
    for (var i = 0; i < nFine; i++) {
      pref[i + 1] = pref[i] + dense[i];
    }
    double integralTo(double price) {
      final t = price / step - kLo;
      if (t <= 0) return 0;
      if (t >= nFine) return pref[nFine];
      final i = t.floor();
      return pref[i] + (t - i) * dense[i];
    }

    final d = span / bins;
    for (var j = 0; j < bins; j++) {
      final a = lo + j * d;
      final b = a + d;
      // 该价段内平均每细桶筹码量 = 段内总量 / 段宽含细桶数。
      final v = (integralTo(b) - integralTo(a)) * step / d;
      out[j] = v.isFinite && v > 0 ? v : 0.0;
    }
    return out;
  }

  /// 对比度拉伸：与 [ChipProfilePainter] 同口径的 gamma（1/(1+stretch*0.08)），
  /// 按可见段内峰值归一。全 0 时返回全 0。
  static List<double> stretchRatios(List<double> values, int stretchLevel) {
    var peak = 0.0;
    for (final v in values) {
      if (v > peak) peak = v;
    }
    if (peak <= 1e-12) return List<double>.filled(values.length, 0);
    final stretch = stretchLevel.clamp(1, 20);
    final gamma = 1.0 / (1.0 + stretch * 0.08);
    return [
      for (final v in values)
        v <= 0
            ? 0.0
            : math.pow(v / peak, gamma).toDouble().clamp(0.0, 1.0).toDouble(),
    ];
  }

  /// 画直方图列。价格纵轴与 K 线共用：[yOfPrice] 让柱沿贴住 K 线价位。
  /// [paneLeft]/[paneWidth] 为本列窗格（双列时是右侧外列，非主图右缘）。
  static void draw({
    required Canvas canvas,
    required ChipProfileData profile,
    required double? close,
    required double paneLeft,
    required double plotTop,
    required double plotBottom,
    required double priceMin,
    required double priceMax,
    required double Function(double price) yOfPrice,
    required double paneWidth,
    required int bins,
    int stretchLevel = 5,
  }) {
    if (profile.isEmpty || bins <= 0) return;
    final paneW = math.max(24.0, paneWidth);
    final paneRight = paneLeft + paneW;
    final plotH = plotBottom - plotTop;
    if (plotH <= 2) return;

    final gutter = math.min(labelGutter, paneW * 0.34);
    final barLeft = paneLeft + 5;
    final barRight = paneRight - gutter;
    final maxBarW = barRight - barLeft;
    if (maxBarW <= 2) return;

    // 窗格底板 + 左边界（与峰线窗格同区域，但让出右侧价签槽）。
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(paneLeft + 1, plotTop, paneRight - 1, plotBottom),
        const Radius.circular(5),
      ),
      Paint()..color = AppPalette.surfaceAlt.withValues(alpha: 0.55),
    );
    canvas.drawLine(
      Offset(paneLeft, plotTop),
      Offset(paneLeft, plotBottom),
      Paint()
        ..color = AppPalette.border
        ..strokeWidth = 1,
    );

    final values = sampleVisibleBars(
      profile: profile,
      priceMin: priceMin,
      priceMax: priceMax,
      bins: bins,
    );
    if (values.isEmpty) return;
    final ratios = stretchRatios(values, stretchLevel);
    final lo = math.min(priceMin, priceMax);
    final hi = math.max(priceMin, priceMax);
    final span = hi - lo;
    if (!(span > 0)) return;
    final d = span / bins;

    // 阶梯轮廓：低 → 高 = 下 → 上，单条 path 不留柱间缝。
    final path = Path()..moveTo(barRight, plotBottom);
    for (var j = 0; j < bins; j++) {
      final x = barRight - ratios[j] * maxBarW;
      final yB = yOfPrice(lo + j * d).clamp(plotTop, plotBottom).toDouble();
      final yT = yOfPrice(lo + (j + 1) * d).clamp(plotTop, plotBottom).toDouble();
      path.lineTo(x, yB);
      path.lineTo(x, yT);
    }
    path.lineTo(barRight, plotTop);
    path.close();

    final shaderRect = Rect.fromLTRB(barLeft, plotTop, barRight, plotBottom);
    Paint grad(Color base) => Paint()
      ..isAntiAlias = true
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          base.withValues(alpha: 0.14),
          base.withValues(alpha: 0.88),
        ],
      ).createShader(shaderRect);

    final cY = close == null
        ? null
        : yOfPrice(close).clamp(plotTop, plotBottom).toDouble();

    canvas.save();
    canvas.clipRect(Rect.fromLTRB(paneLeft, plotTop, paneRight, plotBottom));
    if (cY == null) {
      canvas.drawPath(path, grad(profitColor));
    } else {
      // 收盘价以上（套牢盘）绿，按 y 上半段裁；以下（获利盘）红，按下半段裁。
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(paneLeft, plotTop, paneRight, cY));
      canvas.drawPath(path, grad(trappedColor));
      canvas.restore();
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(paneLeft, cY, paneRight, plotBottom));
      canvas.drawPath(path, grad(profitColor));
      canvas.restore();
    }
    canvas.restore();

    // 收盘价黄虚线（只画柱区，不挤右侧价签）。
    if (close != null) {
      final y = yOfPrice(close);
      if (y >= plotTop && y <= plotBottom) {
        _drawDashedSegment(
          canvas,
          Offset(paneLeft + 3, y),
          Offset(barRight, y),
          Paint()
            ..color = closeColor
            ..strokeWidth = 1.2,
        );
      }
    }
  }

  static void _drawDashedSegment(Canvas canvas, Offset a, Offset b, Paint paint) {
    const dash = 5.0;
    const gap = 3.0;
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len < 1) return;
    final ux = dx / len;
    final uy = dy / len;
    var t = 0.0;
    while (t < len) {
      final t2 = math.min(len, t + dash);
      canvas.drawLine(
        Offset(a.dx + ux * t, a.dy + uy * t),
        Offset(a.dx + ux * t2, a.dy + uy * t2),
        paint,
      );
      t += dash + gap;
    }
  }
}

/// 主图筹码/笔数分布 + 峰延长线（右对齐或左对齐）。
abstract final class ChipProfilePainter {
  /// [plotLeft]/[plotRight] 为 K 线主图区。
  /// [alignLeft]=false：画在右侧 [plotRight, plotRight+pane]；true：画在左侧 [plotLeft-pane, plotLeft]。
  /// [paneWidth] 非空时覆盖配置里的单列宽（双列并排时传本列宽）。
  /// Y 与主图价格对齐：yOfPrice(price)。
  static void draw({
    required Canvas canvas,
    required ChipProfileData profile,
    required ChipConfig config,
    required double plotLeft,
    required double plotRight,
    required double plotTop,
    required double plotBottom,
    required double Function(double price) yOfPrice,
    int? highlightKn,
    // 十字悬停的单根 B/S/灰度 量（区别于累计角标）
    ({double b, double s, double w})? hoverBar,
    bool alignLeft = false,
    double? paneWidth,
    List<({double price, String label, Color color})>? peakMarks,
  }) {
    if (!config.enabled || profile.isEmpty) return;
    final paneW = math.max(24.0, paneWidth ?? config.paneWidth);
    if (paneW <= 4) return;
    final chipLeft = alignLeft ? plotLeft - paneW : plotRight;
    final chipRight = alignLeft ? plotLeft : plotRight + paneW;

    // 拉伸：gamma = 1 / (1 + stretch*0.08)
    final stretch = config.stretchLevel.clamp(1, 20);
    final gamma = 1.0 / (1.0 + stretch * 0.08);
    final maxT = profile.maxTotal;

    final sPaint = Paint()..color = config.sColorResolved;
    final bPaint = Paint()..color = config.bColorResolved;
    final wPaint = Paint()..color = config.wColorResolved;

    for (var i = 0; i < profile.prices.length; i++) {
      final price = profile.prices[i];
      final y = yOfPrice(price);
      if (y < plotTop - 2 || y > plotBottom + 2) continue;
      final t = profile.total[i];
      if (t <= 0) continue;
      final ratio = math.pow(t / maxT, gamma).toDouble().clamp(0.0, 1.0);
      final barTotalW = (paneW - 4) * ratio;
      if (barTotalW <= 0.5) continue;
      final halfStep = profile.bucketStep / 2;
      final bucketH = (yOfPrice(price - halfStep) - yOfPrice(price + halfStep)).abs().clamp(1.0, 60.0);
      final y0 = y - bucketH / 2;
      final y1 = y + bucketH / 2;
      final sv = i < profile.s.length ? profile.s[i] : 0.0;
      final bv = i < profile.b.length ? profile.b[i] : 0.0;
      final wv = i < profile.w.length ? profile.w[i] : 0.0;
      final sum = sv + bv + wv;
      if (sum <= 0) continue;
      final bShare = bv / sum;
      final sShare = sv / sum;
      final bW = (barTotalW * bShare)
          .clamp(0.0, math.max(0.0, barTotalW - 0.3))
          .toDouble();
      final sW = (barTotalW * sShare)
          .clamp(0.0, math.max(0.0, barTotalW - bW - 0.3))
          .toDouble();
      final wW = math.max(0.0, barTotalW - bW - sW);
      if (alignLeft) {
        // 左栏：外缘 B → S → 灰，向右朝主图生长
        if (bW > 0.3) {
          canvas.drawRect(Rect.fromLTRB(chipLeft, y0, chipLeft + bW, y1), bPaint);
        }
        if (sW > 0.3) {
          canvas.drawRect(
              Rect.fromLTRB(chipLeft + bW, y0, chipLeft + bW + sW, y1), sPaint);
        }
        if (wW > 0.3) {
          canvas.drawRect(
              Rect.fromLTRB(chipLeft + bW + sW, y0, chipLeft + bW + sW + wW, y1),
              wPaint);
        }
      } else {
        // 右栏：右 B → 中 S → 左灰，右对齐
        if (bW > 0.3) {
          canvas.drawRect(Rect.fromLTRB(chipRight - bW, y0, chipRight, y1), bPaint);
        }
        if (sW > 0.3) {
          canvas.drawRect(
              Rect.fromLTRB(chipRight - bW - sW, y0, chipRight - bW, y1), sPaint);
        }
        if (wW > 0.3) {
          canvas.drawRect(
              Rect.fromLTRB(chipRight - bW - sW - wW, y0, chipRight - bW - sW, y1),
              wPaint);
        }
      }
    }

    // 靠主图一侧竖线
    final edgeX = alignLeft ? chipRight : chipRight - 1;
    canvas.drawLine(
      Offset(edgeX, plotTop),
      Offset(edgeX, plotBottom),
      Paint()
        ..color = AppPalette.rgb(0x33FFFFFF)
        ..strokeWidth = 0.8,
    );

    // 角标只在本列内绘制，窄列/大数也不侵入主图。
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(chipLeft, plotTop, chipRight, plotBottom));
    _drawCornerSums(canvas, profile, chipLeft, chipRight, plotTop,
        config: config, hoverBar: hoverBar);
    canvas.restore();

    if (!config.peakLineEnabled || peakMarks == null || peakMarks.isEmpty) {
      return;
    }
    for (final mark in peakMarks) {
      final price = mark.price;
      final y = yOfPrice(price);
      if (y < plotTop || y > plotBottom) continue;
      final Offset from;
      final Offset to;
      final Offset dot;
      if (alignLeft) {
        from = Offset(chipRight, y);
        to = Offset(plotRight, y);
        dot = Offset(chipRight - 3, y);
      } else {
        from = Offset(plotLeft, y);
        to = Offset(chipLeft, y);
        dot = Offset(chipLeft + 3, y);
      }
      final paint = Paint()
        ..color = mark.color
        ..strokeWidth = config.peakLineWidth
        ..style = PaintingStyle.stroke;
      // 线型：bySign 时 + 档虚线 / −档与 IN 档实线；solid 全实、dashed 全虚
      final useDashed = switch (config.peakLineMode) {
        PeakLineMode.solid => false,
        PeakLineMode.dashed => true,
        PeakLineMode.bySign => mark.label.startsWith('+'),
      };
      if (useDashed) {
        _drawDashed(canvas, from, to, paint);
      } else {
        canvas.drawLine(from, to, paint);
      }
      canvas.drawCircle(dot, config.peakDotRadius, Paint()..color = mark.color);
      // 线段左端标注档号（-1/+1/IN1…），与峰线同档色；贴顶时改画线下方
      final tp = TextPainter(
        text: TextSpan(
          text: mark.label,
          style: TextStyle(
            color: mark.color,
            fontSize: 9,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final leftX = from.dx <= to.dx ? from.dx : to.dx;
      final labelY = y - tp.height - 2 < plotTop ? y + 2 : y - tp.height - 2;
      tp.paint(canvas, Offset(leftX + 2, labelY));
    }

    if (highlightKn != null) {
      final tp = TextPainter(
        text: TextSpan(
          text: 'K$highlightKn',
          style: TextStyle(
            color: AppPalette.rgb(0xAAE5E7EB),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(chipLeft + 2, plotTop + 2));
    }
  }

  /// 右上角 B/S/灰度 累计角标；文案过长（如日累计大数）拆两行，不压峰线。
  /// 十字悬停时另起一行高亮「当前」单根 B/S/灰 分布（分色，区别于累计）。
  static void _drawCornerSums(
    Canvas canvas,
    ChipProfileData profile,
    double chipLeft,
    double chipRight,
    double plotTop, {
    required ChipConfig config,
    ({double b, double s, double w})? hoverBar,
  }) {
    double sumOf(List<double> v) {
      var s = 0.0;
      for (final x in v) {
        s += x;
      }
      return s;
    }

    // 整数或去尾零；≥1亿 显示亿（避免「105125.35万」撑出列宽），≥10万 显示万
    String fmt(double v) {
      if (!v.isFinite) return '0';
      if (v >= 1e8) return '${_trimZeros(v / 1e8)}亿';
      if (v >= 1e5) return '${_trimZeros(v / 1e4)}万';
      return (v - v.roundToDouble()).abs() < 1e-6
          ? v.round().toString()
          : _trimZeros(v);
    }

    final sumB = sumOf(profile.b);
    final sumS = sumOf(profile.s);
    final sumW = sumOf(profile.w);
    final full = 'B:${fmt(sumB)}, S:${fmt(sumS)}, 灰度:${fmt(sumW)}';
    final style = TextStyle(color: AppPalette.rgb(0x99FFFFFF), fontSize: 12);
    final avail = math.max(10.0, chipRight - chipLeft - 6);
    final xRight = chipRight - 3;
    var y = plotTop + 3;
    TextPainter measure(String s) => TextPainter(
          text: TextSpan(text: s, style: style),
          textDirection: TextDirection.ltr,
        )..layout();
    final rows = <String>[];
    final tpFull = measure(full);
    if (tpFull.width <= avail) {
      rows.add(full);
    } else {
      final row1 = 'B:${fmt(sumB)}, S:${fmt(sumS)}';
      if (measure(row1).width <= avail) {
        rows.add(row1);
        rows.add('灰度:${fmt(sumW)}');
      } else {
        // 单列很窄再拆成三行，逐项都放不下时由调用处按列宽裁剪。
        rows
          ..add('B:${fmt(sumB)}')
          ..add('S:${fmt(sumS)}')
          ..add('灰度:${fmt(sumW)}');
      }
    }
    for (final r in rows) {
      final t = measure(r);
      t.paint(canvas, Offset(xRight - t.width, y));
      y += t.height + 2;
    }

    if (hoverBar == null) return;
    // 悬停单根：分色高亮，区别于累计角标
    final dim = TextStyle(color: AppPalette.rgb(0x66FFFFFF), fontSize: 12);
    final valStyle = const TextStyle(fontSize: 12, fontWeight: FontWeight.w700);
    final hSpan = TextSpan(children: [
      TextSpan(text: '当前 ', style: dim),
      TextSpan(
        text: 'B:${fmt(hoverBar.b)}',
        style: valStyle.copyWith(color: config.bColorResolved),
      ),
      TextSpan(text: ' ', style: dim),
      TextSpan(
        text: 'S:${fmt(hoverBar.s)}',
        style: valStyle.copyWith(color: config.sColorResolved),
      ),
      TextSpan(text: ' ', style: dim),
      TextSpan(
        text: '灰:${fmt(hoverBar.w)}',
        style: valStyle.copyWith(color: config.wColorResolved),
      ),
    ]);
    final ht = TextPainter(text: hSpan, textDirection: TextDirection.ltr)
      ..layout();
    ht.paint(canvas, Offset(xRight - ht.width, y));
  }

  static String _trimZeros(double v) {
    var s = v.toStringAsFixed(2);
    while (s.contains('.') && s.endsWith('0')) {
      s = s.substring(0, s.length - 1);
    }
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
    return s;
  }

  static void _drawDashed(Canvas canvas, Offset a, Offset b, Paint paint) {
    const dash = 5.0;
    const gap = 3.0;
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len < 1) return;
    final ux = dx / len;
    final uy = dy / len;
    var t = 0.0;
    while (t < len) {
      final t2 = math.min(len, t + dash);
      canvas.drawLine(
        Offset(a.dx + ux * t, a.dy + uy * t),
        Offset(a.dx + ux * t2, a.dy + uy * t2),
        paint,
      );
      t += dash + gap;
    }
  }

  /// 峰延长线按档配色：外侧 ±n 取绝对值同色（+1 与 -1 同色、+2 与 -2 同色…）；
  /// 框内 INn 另给一组中性色，便于与对称档区分。
  static List<Color> get _outerRingPalette => <Color>[
    AppPalette.rgb(0xFF22D3EE), // 1 青
    AppPalette.rgb(0xFF34D399), // 2 翠绿
    AppPalette.rgb(0xFFFBBF24), // 3 琥珀
    AppPalette.rgb(0xFFFB923C), // 4 橙
    AppPalette.rgb(0xFFF472B6), // 5 粉
    AppPalette.rgb(0xFFA78BFA), // 6 紫
    AppPalette.rgb(0xFF38BDF8), // 7 天蓝
  ];
  static List<Color> get _inBoxPalette => <Color>[
    AppPalette.rgb(0xFFCBD5E1), // IN1 浅岩灰
    AppPalette.rgb(0xFF94A3B8), // IN2 岩灰
    AppPalette.rgb(0xFF64748B), // IN3 深岩灰
  ];
  /// 纯量级筹码峰（PURE1..PUREn）配色：暖色系按量降序，避免与 ±档/框内混淆。
  static List<Color> get _purePalette => <Color>[
    AppPalette.rgb(0xFFEF4444), // 1 红
    AppPalette.rgb(0xFFF97316), // 2 橙
    AppPalette.rgb(0xFFEAB308), // 3 黄
    AppPalette.rgb(0xFF84CC16), // 4 黄绿
    AppPalette.rgb(0xFF14B8A6), // 5 青绿
    AppPalette.rgb(0xFF3B82F6), // 6 蓝
    AppPalette.rgb(0xFF8B5CF6), // 7 紫
    AppPalette.rgb(0xFFEC4899), // 8 玫红
  ];

  /// 由峰后缀（-1/+2/IN3/PURE3）解析配色。
  static Color peakRingColor(String suffix) {
    if (suffix.startsWith('PURE')) {
      final n = int.tryParse(suffix.substring(4)) ?? 1;
      final idx = (n - 1).clamp(0, _purePalette.length - 1);
      return _purePalette[idx];
    }
    if (suffix.startsWith('IN')) {
      final n = int.tryParse(suffix.substring(2)) ?? 1;
      final idx = (n - 1).clamp(0, _inBoxPalette.length - 1);
      return _inBoxPalette[idx];
    }
    final signChar = suffix.startsWith('-') ? '-' : '+';
    final n = int.tryParse(suffix.replaceFirst(signChar, '')) ?? 1;
    final ring = n.abs();
    final idx = (ring - 1).clamp(0, _outerRingPalette.length - 1);
    return _outerRingPalette[idx];
  }
}
