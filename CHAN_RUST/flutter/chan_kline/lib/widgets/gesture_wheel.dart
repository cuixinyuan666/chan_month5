import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_palette.dart';

/// 轮盘扇区定义（6 等分，屏幕坐标角度：0°=右，顺时针增大）。
/// 每个扇区中心角与功能，由外部 [GestureWheel.sectorLabels] 提供文案。
enum WheelAction {
  verticalZoom, // 上：竖向缩放
  crosshairInfo, // 右上：十字线+信息窗
  crosshairOnly, // 右偏上：十字线定位
  historyMove, // 右偏下：向后移动(Ctrl冻结)
  togglePlay, // 右下：播放/暂停
  resetView, // 下：重置视图
  restartFirst, // 左下：退至首根
  horizontalZoom, // 左下：横向缩放
  runToEnd, // 左：进至末根
  openSettings, // 左上：设置
}

/// 扇区数量（10 等分，每 36°）。
const int kWheelSectorCount = 10;

/// 长按中间区弹出的金属质感轮盘：仅负责绘制与扇区几何，手势由外部驱动。
class GestureWheel extends StatelessWidget {
  const GestureWheel({
    super.key,
    required this.center,
    required this.selectedIndex,
    this.radius = 130,
  });

  /// 圆心（相对 KlineChart 本地坐标）。
  final Offset center;

  /// 当前高亮扇区 0..5，-1=未选中。
  final int selectedIndex;

  final double radius;

  /// 10 扇区中心角（度，从上方 270° 顺时针每 36°）。顺序即 [WheelAction] index。
  static const List<double> sectorAngles = [
    270, 306, 342, 18, 54, 90, 126, 162, 198, 234,
  ];

  /// 扇区文案（精简，10 扇区空间有限）。
  static const List<String> sectorLabels = [
    '竖向缩放',
    '十字线\n信息窗',
    '十字线',
    '向后移动',
    '播放/\n暂停',
    '重置视图',
    '退至首根',
    '横向缩放',
    '进至末根',
    '设置',
  ];

  /// 角度(度)→扇区 index；返回 -1 表示不在任何扇区。
  static int indexFromAngle(double angleDeg) {
    var a = angleDeg % 360;
    if (a < 0) a += 360;
    // 找与哪个扇区中心角最近（圆周距离），且在 ±18° 内（10 扇区每 36°）。
    var best = -1;
    var bestDiff = 999.0;
    for (var i = 0; i < sectorAngles.length; i++) {
      var d = (a - sectorAngles[i]).abs();
      if (d > 180) d = 360 - d;
      if (d < bestDiff) {
        bestDiff = d;
        best = i;
      }
    }
    return bestDiff <= 18 ? best : -1;
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          children: [
            Positioned(
              left: center.dx - radius - 8,
              top: center.dy - radius - 8,
              child: CustomPaint(
                size: Size((radius + 8) * 2, (radius + 8) * 2),
                painter: _WheelPainter(
                  radius: radius,
                  selectedIndex: selectedIndex,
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
      ),
    );
  }

  Widget _buildSector(int i, Offset c, double radius) {
    final selected = selectedIndex == i;
    final angle = sectorAngles[i] * math.pi / 180;
    final labelR = radius * 0.70;
    final x = c.dx + labelR * math.cos(angle);
    final y = c.dy + labelR * math.sin(angle);
    // 9 扇区空间有限：文字标签圆角矩形，尺寸随选中微放大。
    final w = selected ? 62.0 : 58.0;
    final h = selected ? 34.0 : 32.0;
    return Positioned(
      left: x - w / 2,
      top: y - h / 2,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: selected
              ? AppPalette.accent.withValues(alpha: 0.92)
              : AppPalette.canvasBg.withValues(alpha: 0.82),
          border: Border.all(
            color: selected ? Colors.white : AppPalette.border,
            width: selected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: AppPalette.accent.withValues(alpha: 0.6),
                    blurRadius: 12,
                    spreadRadius: 2,
                  ),
                ]
              : null,
        ),
        child: Center(
          child: Text(
            sectorLabels[i],
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: selected ? 11 : 10,
              height: 1.05,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? Colors.white : AppPalette.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

/// 金属质感盘面：径向渐变 + 扇区分隔 + 高光边 + 外阴影。
class _WheelPainter extends CustomPainter {
  _WheelPainter({required this.radius, required this.selectedIndex});

  final double radius;
  final int selectedIndex;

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

    // 金属盘面：径向渐变（亮灰→深灰）
    final grad = RadialGradient(
      center: const Alignment(-0.35, -0.45),
      radius: 0.9,
      colors: [
        AppPalette.rgb(0xF0C8CDD4),
        AppPalette.rgb(0xE09098A3),
        AppPalette.rgb(0xD8565E68),
      ],
      stops: const [0.0, 0.55, 1.0],
    );
    canvas.drawCircle(
      c,
      radius,
      Paint()..shader = grad.createShader(Rect.fromCircle(center: c, radius: radius)),
    );

    // 扇区分隔线（10 条，每 36°）
    final sep = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..strokeWidth = 1.5;
    for (var i = 0; i < kWheelSectorCount; i++) {
      final a = (GestureWheel.sectorAngles[i] + 18) * math.pi / 180;
      canvas.drawLine(
        c,
        c + Offset(math.cos(a), math.sin(a)) * radius,
        sep,
      );
    }

    // 选中扇区高亮
    if (selectedIndex >= 0 && selectedIndex < kWheelSectorCount) {
      final start = GestureWheel.sectorAngles[selectedIndex] - 18;
      final sweep = Paint()
        ..color = AppPalette.accent.withValues(alpha: 0.32)
        ..style = PaintingStyle.fill;
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: radius - 2),
        start * math.pi / 180,
        36 * math.pi / 180,
        true,
        sweep,
      );
    }

    // 高光边
    canvas.drawCircle(
      c,
      radius,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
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

  @override
  bool shouldRepaint(covariant _WheelPainter old) =>
      old.selectedIndex != selectedIndex || old.radius != radius;
}
