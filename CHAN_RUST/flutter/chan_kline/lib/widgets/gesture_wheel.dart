import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_palette.dart';

/// 轮盘扇区定义（10 等分，屏幕坐标角度：0°=右，顺时针增大）。
/// 声明顺序即扇区 index（=角度数组下标 = 文案下标）。布局原则：
///   同类同色；有对立关系的扇区放在相隔 180°（index±5）的对角线上。
///   - 竖向缩放(0/顶) ↔ 横向缩放(5/底)  —— 缩放对立
///   - 退至首根(1)    ↔ 进至末根(6)    —— 走时首尾对立
///   - 十字线(2)      ↔ 十字信息窗(7)  —— 同十字类对角
enum WheelAction {
  verticalZoom, // 0 顶(270°)：竖向缩放        [缩放/青]
  restartFirst, // 1 右上(306°)：退至首根       [走时/橙]
  crosshairOnly, // 2 右上(342°)：十字线(或关闭) [十字/紫]
  historyMove, // 3 右下(18°)：向后移动(冻结)  [十字/紫]
  togglePlay, // 4 右下(54°)：播放/暂停        [走时/橙]
  horizontalZoom, // 5 底(90°)：横向缩放         [缩放/青] —— 与 0 对角
  runToEnd, // 6 左下(126°)：进至末根        [走时/橙] —— 与 1 对角
  crosshairInfo, // 7 左下(162°)：十字线+信息窗 [十字/紫] —— 与 2 对角
  resetView, // 8 左上(198°)：重置视图        [视图/灰]
  openSettings, // 9 左上(234°)：设置           [视图/灰]
}

/// 扇区数量（10 等分，每 36°）。
const int kWheelSectorCount = 10;

/// 扇区类别：同类使用同一颜色。
enum WheelCategory {
  zoom, // 缩放：竖向/横向缩放
  traverse, // 走时：退首/进尾/播放暂停
  crosshair, // 十字线：十字线/十字信息窗/向后移动
  view, // 视图配置：重置视图/设置
}

/// 每个动作所属类别。
const Map<WheelAction, WheelCategory> kWheelActionCategory = {
  WheelAction.verticalZoom: WheelCategory.zoom,
  WheelAction.horizontalZoom: WheelCategory.zoom,
  WheelAction.restartFirst: WheelCategory.traverse,
  WheelAction.runToEnd: WheelCategory.traverse,
  WheelAction.togglePlay: WheelCategory.traverse,
  WheelAction.crosshairOnly: WheelCategory.crosshair,
  WheelAction.crosshairInfo: WheelCategory.crosshair,
  WheelAction.historyMove: WheelCategory.crosshair,
  WheelAction.resetView: WheelCategory.view,
  WheelAction.openSettings: WheelCategory.view,
};

/// 类别主题色（鲜亮青春色系：薄荷青/蜜桃橙/樱花粉/柠檬黄，糖果感、高饱和不刺眼）。
Color wheelCategoryColor(WheelCategory c) => switch (c) {
  WheelCategory.zoom => const Color(0xFF2FE6D8), // 薄荷青 —— 缩放
  WheelCategory.traverse => const Color(0xFFFF9452), // 蜜桃橙 —— 走时
  WheelCategory.crosshair => const Color(0xFFFF6FA3), // 樱花粉 —— 十字线
  WheelCategory.view => const Color(0xFFFFE066), // 柠檬黄 —— 视图配置
};

/// 长按中间区弹出的金属质感轮盘：仅负责绘制与扇区几何，手势由外部驱动。
///
/// 由外层（通常是全屏 Overlay）用 `Positioned.fill` 包裹，坐标使用全局屏幕坐标，
/// 避免在单个 K 线窗口/分窗格内被裁剪。
class GestureWheel extends StatelessWidget {
  const GestureWheel({
    super.key,
    required this.center,
    required this.selectedIndex,
    this.radius = defaultRadius,
    this.crosshairEnabled = false,
    this.disabledIndices = const <int>{},
    this.inConfirmZone = false,
  });

  /// 默认半径（逻辑像素）= 盘面小圆半径。
  static const double defaultRadius = 130;

  /// 标签中心所在半径比例。
  static const double labelRadiusFactor = 0.70;

  /// 回到中心取消的判定半径比例。
  static const double cancelRadiusFactor = 0.35;

  /// 确认区【内边界】比例（=盘面小圆边缘 1.0R）：手指越过小圆即进入确认区。
  /// 扇区环（标签附近）内滑动只高亮、不执行，形成「先选扇区 → 再外滑确认」两段式。
  static const double confirmRadiusFactor = 1.0;

  /// 确认区【外边界】比例（外圈大圆）：小圆(1.0R)与大圆(此值)之间的环带即确认区。
  static const double confirmOuterFactor = 1.36;

  /// 手指当前是否落在确认环带内（环带变绿作为反馈）。
  final bool inConfirmZone;

  /// 圆心（全屏坐标，由调用方保证在屏幕内）。
  final Offset center;

  /// 当前高亮扇区 0..9，-1=未选中。
  final int selectedIndex;

  final double radius;

  /// 十字线已开启时，把“十字线”扇区文案改为“关闭十字线”，
  /// 由调用的 KlineChart 负责把 crosshairOnly 解释为关闭。
  final bool crosshairEnabled;

  /// 当前不可用的扇区 index（绘制为置灰，触发层也不会执行）。
  final Set<int> disabledIndices;

  /// 10 扇区中心角（度，从上方 270° 顺时针每 36°）。顺序即 [WheelAction] index。
  static const List<double> sectorAngles = [
    270,
    306,
    342,
    18,
    54,
    90,
    126,
    162,
    198,
    234,
  ];

  /// 扇区文案（精简，10 扇区空间有限）。顺序必须对应 [WheelAction] 声明顺序。
  static const List<String> sectorLabels = [
    '竖向缩放', // 0 顶
    '退至首根', // 1
    '十字线', // 2
    '向后移动', // 3
    '播放/\n暂停', // 4
    '横向缩放', // 5 底
    '进至末根', // 6
    '十字线\n信息窗', // 7
    '重置视图', // 8
    '设置', // 9
  ];

  /// 角度(度)→最近扇区 index（每扇区覆盖中心 ±18°，无死区）。
  static int indexFromAngle(double angleDeg) {
    var a = angleDeg % 360;
    if (a < 0) a += 360;
    var best = 0;
    var bestDiff = 360.0;
    for (var i = 0; i < sectorAngles.length; i++) {
      var d = (a - sectorAngles[i]).abs();
      if (d > 180) d = 360 - d;
      if (d < bestDiff) {
        bestDiff = d;
        best = i;
      }
    }
    return best;
  }

  String _labelFor(int i) {
    if (crosshairEnabled && i == WheelAction.crosshairOnly.index) {
      return '关闭\n十字线';
    }
    return sectorLabels[i];
  }

  /// 扇区 index 对应的类别主题色（同类同色）。
  static Color categoryColorAt(int i) {
    final action = WheelAction.values[i];
    return wheelCategoryColor(kWheelActionCategory[action]!);
  }

  @override
  Widget build(BuildContext context) {
    final selectedDisabled =
        selectedIndex >= 0 && disabledIndices.contains(selectedIndex);
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            left: center.dx - radius * GestureWheel.confirmOuterFactor - 8,
            top: center.dy - radius * GestureWheel.confirmOuterFactor - 8,
            child: CustomPaint(
              size: Size(
                (radius * GestureWheel.confirmOuterFactor + 8) * 2,
                (radius * GestureWheel.confirmOuterFactor + 8) * 2,
              ),
              painter: _WheelPainter(
                radius: radius,
                selectedIndex: selectedIndex,
                selectedDisabled: selectedDisabled,
                inConfirmZone: inConfirmZone,
                sectorColors: [
                  for (var i = 0; i < kWheelSectorCount; i++)
                    GestureWheel.categoryColorAt(i),
                ],
              ),
            ),
          ),
          // 图标 + 文案
          for (var i = 0; i < kWheelSectorCount; i++)
            _buildSector(i, center, radius),
          // 中心圆点
          Positioned(
            left: center.dx - 9,
            top: center.dy - 9,
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppPalette.accent.withValues(alpha: 0.85),
                border: Border.all(color: Colors.white70, width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black54,
                    blurRadius: 6,
                    spreadRadius: 1,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 扇区中心角 → 可读的弧切向旋转角（度）：令标签沿轮盘弧度排布，
  /// 并折回 (-90°, 90°] 区间，避免下半圈文字被转得上下颠倒。
  static double _arcTiltDeg(double sectorAngleDeg) {
    var t = sectorAngleDeg + 90;
    t = ((t + 180) % 360) - 180;
    if (t > 90 || t < -90) {
      t += 180;
      t = ((t + 180) % 360) - 180;
    }
    return t;
  }

  Widget _buildSector(int i, Offset c, double radius) {
    final selected = selectedIndex == i;
    final disabled = disabledIndices.contains(i);
    final angle = sectorAngles[i] * math.pi / 180;
    final labelR = radius * labelRadiusFactor;
    final x = c.dx + labelR * math.cos(angle);
    final y = c.dy + labelR * math.sin(angle);
    // 10 扇区：标签框收窄到 50/54、高 28，保证相邻轴对齐矩形不再相交。
    final w = selected ? 54.0 : 50.0;
    const h = 28.0;
    final catColor = categoryColorAt(i);
    final bgColor = selected
        ? (disabled
              ? Colors.white.withValues(alpha: 0.16)
              : catColor.withValues(alpha: 0.96))
        : Color.lerp(
              const Color(0xFF2B1946), // 深糖紫底，衬鲜亮青春盘面
              catColor,
              disabled ? 0.04 : 0.22,
            )!
            .withValues(alpha: disabled ? 0.62 : 0.95);
    // 未选中时用类别色描边（同类同色一眼可辨）；选中时白边 + 类别色底。
    final borderColor = disabled
        ? AppPalette.border.withValues(alpha: 0.45)
        : (selected ? Colors.white : catColor);
    final textColor = disabled
        ? AppPalette.textPrimary.withValues(alpha: 0.32)
        : Colors.white;
    // 标签整体绕自身中心倾斜，令基线贴合轮盘圆弧切线（沿弧度排布）：
    // 顶/底扇区保持水平，两侧扇区自然立起，且始终可读、不会上下颠倒。
    final tiltDeg = _arcTiltDeg(sectorAngles[i]);
    return Positioned(
      left: x - w / 2,
      top: y - h / 2,
      child: Transform.rotate(
        angle: tiltDeg * math.pi / 180,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: bgColor,
            border: Border.all(
              color: borderColor,
              width: selected ? 2.4 : 1.6,
            ),
            borderRadius: BorderRadius.circular(h / 2),
            boxShadow: selected && !disabled
                ? [
                    BoxShadow(
                      color: catColor.withValues(alpha: 0.65),
                      blurRadius: 12,
                      spreadRadius: 2,
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: Text(
              _labelFor(i),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: selected ? 11 : 10,
                height: 1.0,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: textColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 金属质感盘面：径向渐变 + 扇区分隔 + 高光边 + 外阴影。
class _WheelPainter extends CustomPainter {
  _WheelPainter({
    required this.radius,
    required this.selectedIndex,
    required this.selectedDisabled,
    required this.sectorColors,
    required this.inConfirmZone,
  });

  final double radius;
  final int selectedIndex;
  final bool selectedDisabled;
  /// 每个扇区的类别色（同类同色）。
  final List<Color> sectorColors;
  /// 手指是否落在确认环带内（环带变绿）。
  final bool inConfirmZone;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);

    // 外阴影
    canvas.drawCircle(
      c,
      radius + 6,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );

    // 盘面：鲜亮青春的糖果色径向渐变（中心云朵粉白 → 果汁蓝 → 薰衣草紫边缘）。
    final grad = RadialGradient(
      center: const Alignment(-0.35, -0.45),
      radius: 0.92,
      colors: [
        AppPalette.rgb(0xFFFFF0FA), // 中心：云朵粉白，提亮整盘
        AppPalette.rgb(0xFF8FE3FF), // 中段：果汁蓝
        AppPalette.rgb(0xFF7C6CF2), // 边缘：薰衣草紫，收住青春感
      ],
      stops: const [0.0, 0.5, 1.0],
    );
    canvas.drawCircle(
      c,
      radius,
      Paint()
        ..shader = grad.createShader(
          Rect.fromCircle(center: c, radius: radius),
        ),
    );

    // 每个扇区铺一层类别色淡底（同类同色，一眼可辨分组）。
    for (var i = 0; i < kWheelSectorCount && i < sectorColors.length; i++) {
      final start = (GestureWheel.sectorAngles[i] - 18) * math.pi / 180;
      final isSel = i == selectedIndex;
      final tint = Paint()
        ..color = sectorColors[i].withValues(
          alpha: isSel ? 0.42 : 0.16,
        )
        ..style = PaintingStyle.fill;
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: radius - 1),
        start,
        36 * math.pi / 180,
        true,
        tint,
      );
    }

    // 扇区分隔线（10 条，每 36°）
    final sep = Paint()
      ..color = Colors.white.withValues(alpha: 0.38)
      ..strokeWidth = 1.6;
    for (var i = 0; i < kWheelSectorCount; i++) {
      final a = (GestureWheel.sectorAngles[i] + 18) * math.pi / 180;
      canvas.drawLine(c, c + Offset(math.cos(a), math.sin(a)) * radius, sep);
    }

    // 选中扇区已在上面的类别色淡底里以更高透明度(0.42)强调，这里不再叠加 accent 色。

    // ── 确认区（同心环带）：小圆(盘面边缘 radius) 与 外圈大圆(outerR) 之间 ──
    // 这是「确认区域」：手指滑入环带时环带整体变绿作为反馈，越过内边界即确认执行。
    final innerR = radius * GestureWheel.confirmRadiusFactor; // 盘面小圆边缘
    final outerR = radius * GestureWheel.confirmOuterFactor; // 外圈大圆
    const confirmGreen = Color(0xFF3DDC84);
    // 环带填充：默认淡绿半透明；手指进入时变成饱和亮绿。
    final band = Paint()
      ..color = inConfirmZone
          ? confirmGreen.withValues(alpha: 0.62)
          : confirmGreen.withValues(alpha: 0.20)
      ..style = PaintingStyle.fill;
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addOval(Rect.fromCircle(center: c, radius: outerR))
        ..addOval(Rect.fromCircle(center: c, radius: innerR)),
      band,
    );
    // 外圈大圆：虚线边界（进入时变绿加粗）。
    _drawDashedCircle(
      canvas,
      c,
      outerR,
      Paint()
        ..color = inConfirmZone
            ? confirmGreen.withValues(alpha: 1.0)
            : confirmGreen.withValues(alpha: 0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = inConfirmZone ? 3 : 2,
      dashLen: 11,
      gapLen: 7,
    );
    // 内圈（小圆）边界描边：进入确认区时同为绿色。
    canvas.drawCircle(
      c,
      innerR,
      Paint()
        ..color = inConfirmZone
            ? confirmGreen.withValues(alpha: 0.95)
            : confirmGreen.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = inConfirmZone ? 2.5 : 1.5,
    );
    // 内圈暗环
    canvas.drawCircle(
      c,
      radius * 0.32,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  /// 用短弧段画虚线圆（确认环）。
  void _drawDashedCircle(
    Canvas canvas,
    Offset c,
    double r,
    Paint paint, {
    double dashLen = 9,
    double gapLen = 7,
  }) {
    final rect = Rect.fromCircle(center: c, radius: r);
    final step = dashLen + gapLen;
    final count = (2 * math.pi * r / step).floor();
    for (var i = 0; i < count; i++) {
      canvas.drawArc(
        rect,
        (i * step) / r,
        dashLen / r,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WheelPainter old) =>
      old.selectedIndex != selectedIndex ||
      old.radius != radius ||
      old.selectedDisabled != selectedDisabled ||
      old.inConfirmZone != inConfirmZone;
}
