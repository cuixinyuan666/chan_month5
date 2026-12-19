import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_palette.dart';

/// 轮盘扇区定义（10 等分，屏幕坐标角度：0°=右，顺时针增大）。
/// 每个扇区中心角与功能，由外部 [GestureWheel.sectorLabels] 提供文案。
enum WheelAction {
  verticalZoom, // 上：竖向缩放
  crosshairInfo, // 右上：十字线+信息窗
  crosshairOnly, // 右偏上：十字线定位（十字线已开启时作为“关闭十字线”）
  historyMove, // 右偏下：向后移动(轮盘冻结)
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
  });

  /// 默认半径（逻辑像素）。
  static const double defaultRadius = 130;

  /// 标签中心所在半径比例。
  static const double labelRadiusFactor = 0.70;

  /// 回到中心取消的判定半径比例。
  static const double cancelRadiusFactor = 0.35;

  /// 滑到标签环触发扇区的半径比例（与标签中心 0.70 对齐）。
  static const double triggerRadiusFactor = 0.72;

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

  @override
  Widget build(BuildContext context) {
    final selectedDisabled =
        selectedIndex >= 0 && disabledIndices.contains(selectedIndex);
    return IgnorePointer(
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
                selectedDisabled: selectedDisabled,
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
    final bgColor = selected
        ? (disabled
              ? Colors.white.withValues(alpha: 0.16)
              : AppPalette.accent.withValues(alpha: 0.92))
        : AppPalette.canvasBg.withValues(alpha: disabled ? 0.55 : 0.82);
    final borderColor = selected
        ? (disabled ? Colors.white38 : Colors.white)
        : (disabled
              ? AppPalette.border.withValues(alpha: 0.45)
              : AppPalette.border);
    final textColor = disabled
        ? AppPalette.textPrimary.withValues(alpha: 0.32)
        : (selected ? Colors.white : AppPalette.textPrimary);
    return Positioned(
      left: x - w / 2,
      top: y - h / 2,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: bgColor,
          border: Border.all(color: borderColor, width: selected ? 2 : 1),
          borderRadius: BorderRadius.circular(7),
          boxShadow: selected && !disabled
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
    );
  }
}

/// 金属质感盘面：径向渐变 + 扇区分隔 + 高光边 + 外阴影。
class _WheelPainter extends CustomPainter {
  _WheelPainter({
    required this.radius,
    required this.selectedIndex,
    required this.selectedDisabled,
  });

  final double radius;
  final int selectedIndex;
  final bool selectedDisabled;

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
      Paint()
        ..shader = grad.createShader(
          Rect.fromCircle(center: c, radius: radius),
        ),
    );

    // 扇区分隔线（10 条，每 36°）
    final sep = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..strokeWidth = 1.5;
    for (var i = 0; i < kWheelSectorCount; i++) {
      final a = (GestureWheel.sectorAngles[i] + 18) * math.pi / 180;
      canvas.drawLine(c, c + Offset(math.cos(a), math.sin(a)) * radius, sep);
    }

    // 选中扇区高亮
    if (selectedIndex >= 0 && selectedIndex < kWheelSectorCount) {
      final start = GestureWheel.sectorAngles[selectedIndex] - 18;
      final sweep = Paint()
        ..color = selectedDisabled
            ? Colors.white.withValues(alpha: 0.14)
            : AppPalette.accent.withValues(alpha: 0.32)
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
      old.selectedIndex != selectedIndex ||
      old.radius != radius ||
      old.selectedDisabled != selectedDisabled;
}
