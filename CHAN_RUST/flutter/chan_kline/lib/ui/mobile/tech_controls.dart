import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'package:chan_kline/theme/app_palette.dart';

/// 安卓交互模式「现代科技风」共性视觉与控件。
///
/// 只供移动端设置外壳与设置共性组件的安卓分支使用；桌面分支不引用本文件
/// 的渲染结果（仅共享类型），保证 Windows 设计零变化。
/// 配色收敛为一条青蓝渐变主色 + 中性灰阶（取自 AppPalette），
/// 深色为主打观感，浅色/护眼同样成立。
abstract final class TechPalette {
  static const cyan = Color(0xFF2FE6D8);
  static const blue = Color(0xFF6C8CFF);

  /// 主渐变：薄荷青 → 鸢尾蓝。
  static const gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [cyan, blue],
  );

  static LinearGradient gradientAlpha(double a, double b) => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      cyan.withValues(alpha: a),
      blue.withValues(alpha: b),
    ],
  );

  /// 选中/辉光色（按主题微调明度，保证浅色下也可读）。
  static Color get glow => AppPalette.isDark ? cyan : const Color(0xFF0E9B8E);

  static Color get accentText =>
      AppPalette.isDark ? cyan : const Color(0xFF0B7C8C);

  /// 玻璃卡底：半透明次级底，深色更透、浅色更实。
  static Color get glassFill =>
      AppPalette.surfaceAlt.withValues(alpha: AppPalette.isDark ? 0.34 : 0.55);

  static Color get hairline =>
      AppPalette.border.withValues(alpha: AppPalette.isDark ? 0.55 : 0.72);

  /// 数值等宽字体族（系统等宽，缺失时自动回退）。
  static const mono = 'monospace';

  /// 玻璃卡装饰：半透明底 + 顶部高光边（渐变描边近似）+ 深色微弱外发光。
  static BoxDecoration glassCard({double radius = 20}) {
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.alphaBlend(
            Colors.white.withValues(alpha: AppPalette.isDark ? 0.07 : 0.35),
            glassFill,
          ),
          glassFill,
        ],
      ),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: hairline),
      boxShadow: [
        if (AppPalette.isDark)
          BoxShadow(
            color: blue.withValues(alpha: 0.10),
            blurRadius: 18,
            offset: const Offset(0, 6),
          )
        else
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.035),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
      ],
    );
  }

  /// 渐变消隐分割线。
  static Widget fadeDivider() {
    return Container(
      height: 1,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.transparent,
            hairline,
            cyan.withValues(alpha: 0.35),
            hairline,
            Colors.transparent,
          ],
          stops: const [0, 0.25, 0.5, 0.75, 1],
        ),
      ),
    );
  }
}

/// 动态科技风 v2 动效参数：克制不晕，交互 200~450ms，极光慢周期。
abstract final class TechMotion {
  static const auroraPeriod = Duration(seconds: 14);
  static const entrance = Duration(milliseconds: 420);
  static const sheetEntrance = Duration(milliseconds: 430);
  static const spring = SpringDescription(mass: 1, stiffness: 260, damping: 24);
}

/// 流光极光背景：青蓝光晕缓慢漂移 + 极淡科技网格/星点。
/// 自绘低透明度；尊重系统「减少动态」（disableAnimations）时静止一帧，
/// 页面不可见（TickerMode 关）时停表，不空转耗电。
class TechAuroraBackground extends StatefulWidget {
  const TechAuroraBackground({super.key});

  @override
  State<TechAuroraBackground> createState() => _TechAuroraBackgroundState();
}

class _TechAuroraBackgroundState extends State<TechAuroraBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: TechMotion.auroraPeriod,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    final visible = TickerMode.valuesOf(context).enabled;
    if (reduce || !visible) {
      _c.stop();
      if (_c.value == 0) _c.value = 0.18; // 静止时停在有光晕的一帧
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          key: const Key('tech-aurora'),
          animation: _c,
          builder: (_, _) => CustomPaint(
            painter: _AuroraPainter(t: _c.value, dark: AppPalette.isDark),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _AuroraPainter extends CustomPainter {
  const _AuroraPainter({required this.t, required this.dark});

  final double t;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final phase = t * 2 * math.pi;
    // 两团极光光晕沿椭圆轨迹缓慢漂移，径向渐变消隐。
    void blob(double cx, double cy, double r, Color color, double alpha) {
      final rect = Rect.fromCircle(center: Offset(cx, cy), radius: r);
      canvas.drawCircle(
        Offset(cx, cy),
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: alpha),
              color.withValues(alpha: 0),
            ],
          ).createShader(rect),
      );
    }

    final a = dark ? 0.20 : 0.13;
    blob(
      w * (0.22 + 0.16 * math.sin(phase)),
      h * (0.16 + 0.10 * math.cos(phase * 0.9)),
      w * 0.62,
      TechPalette.cyan,
      a,
    );
    blob(
      w * (0.82 + 0.14 * math.cos(phase * 0.8)),
      h * (0.55 + 0.16 * math.sin(phase * 1.1)),
      w * 0.70,
      TechPalette.blue,
      a * 0.9,
    );
    blob(
      w * (0.45 + 0.20 * math.sin(phase * 0.6 + 2)),
      h * (0.92 + 0.06 * math.cos(phase)),
      w * 0.55,
      TechPalette.cyan,
      a * 0.55,
    );

    // 科技网格：极淡细线，缓慢横移半格后循环。
    final grid = Paint()
      ..color = (dark ? Colors.white : TechPalette.blue).withValues(
        alpha: dark ? 0.035 : 0.05,
      )
      ..strokeWidth = 1;
    const step = 30.0;
    final drift = (t * step) % step;
    for (var x = -step + drift; x < w; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), grid);
    }
    for (var y = 0.0; y < h; y += step) {
      canvas.drawLine(Offset(0, y), Offset(w, y), grid);
    }

    // 星点：确定性伪随机位置，呼吸闪烁。
    final star = Paint();
    for (var i = 0; i < 64; i++) {
      final sx = ((i * 137.5) % 997) / 997 * w;
      final sy = ((i * 269.3) % 991) / 991 * h;
      final tw = 0.5 + 0.5 * math.sin(phase * 2 + i * 1.7);
      star.color = (i.isEven ? TechPalette.cyan : Colors.white).withValues(
        alpha: (dark ? 0.16 : 0.10) * tw,
      );
      canvas.drawCircle(Offset(sx, sy), i % 5 == 0 ? 1.6 : 1.0, star);
    }
  }

  @override
  bool shouldRepaint(_AuroraPainter old) => old.t != t || old.dark != dark;
}

/// 按压缩放反馈：按下 0.98，松开弹性回弹。
class TechPressScale extends StatefulWidget {
  const TechPressScale({super.key, required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  @override
  State<TechPressScale> createState() => _TechPressScaleState();
}

class _TechPressScaleState extends State<TechPressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Listener(
      onPointerDown: (_) => setState(() => _down = true),
      onPointerUp: (_) => setState(() => _down = false),
      onPointerCancel: (_) => setState(() => _down = false),
      child: AnimatedScale(
        scale: _down ? 0.975 : 1,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutBack,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            boxShadow: _down
                ? [
                    BoxShadow(
                      color: TechPalette.cyan.withValues(alpha: 0.35),
                      blurRadius: 22,
                      spreadRadius: 1,
                    ),
                  ]
                : const [],
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// 列表逐项错落入场：淡入 + 上移，按序号延迟。
class TechStaggerIn extends StatefulWidget {
  const TechStaggerIn({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<TechStaggerIn> createState() => _TechStaggerInState();
}

class _TechStaggerInState extends State<TechStaggerIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: 45 * widget.index), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final anim = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    return AnimatedBuilder(
      animation: anim,
      builder: (_, child) {
        final v = anim.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, 18 * (1 - v)),
            child: v >= 1
                ? child
                : ImageFiltered(
                    imageFilter: ImageFilter.blur(
                      sigmaX: 5 * (1 - v),
                      sigmaY: 5 * (1 - v),
                    ),
                    child: child,
                  ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// 流体开关（安卓分支）：弹簧滑块带形变拖尾，打开时青蓝光晕扩散。
class TechSwitch extends StatefulWidget {
  const TechSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  State<TechSwitch> createState() => _TechSwitchState();
}

class _TechSwitchState extends State<TechSwitch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    value: widget.value ? 1 : 0,
    lowerBound: -0.15,
    upperBound: 1.15,
  );

  @override
  void didUpdateWidget(TechSwitch old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      _c.animateWith(
        SpringSimulation(
          TechMotion.spring,
          _c.value,
          widget.value ? 1 : 0,
          _c.velocity,
        ),
      );
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    return Semantics(
      toggled: widget.value,
      button: true,
      child: GestureDetector(
        key: const Key('tech-switch'),
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                widget.onChanged!(!widget.value);
              }
            : null,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) {
            final t = _c.value.clamp(0.0, 1.0);
            // 行程中段滑块拉长成水滴，落点回圆。
            final stretch = 9 * 4 * t * (1 - t);
            final thumbW = 22 + stretch;
            return Container(
              width: 52,
              height: 30,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                gradient: t > 0.02 && enabled
                    ? LinearGradient(
                        colors: [
                          TechPalette.cyan.withValues(alpha: 0.25 + 0.75 * t),
                          TechPalette.blue.withValues(alpha: 0.25 + 0.75 * t),
                        ],
                      )
                    : null,
                color: t > 0.02 && enabled
                    ? null
                    : AppPalette.border.withValues(
                        alpha: AppPalette.isDark ? 0.55 : 0.8,
                      ),
                border: Border.all(
                  color: Color.lerp(
                    TechPalette.hairline,
                    TechPalette.cyan.withValues(alpha: 0.65),
                    t,
                  )!,
                ),
                boxShadow: enabled && t > 0.02
                    ? [
                        BoxShadow(
                          color: TechPalette.cyan.withValues(alpha: 0.45 * t),
                          blurRadius: 6 + 12 * t,
                          spreadRadius: 2.5 * t,
                        ),
                      ]
                    : null,
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: (52 - 6 - thumbW) * t,
                    top: 0,
                    bottom: 0,
                    width: thumbW,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        color: Colors.white.withValues(
                          alpha: enabled ? 1 : 0.6,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.18),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 液态分段控制器：指示块弹簧滑动，中途拉伸形变、落点弹性过冲。
class TechSegmented<T> extends StatefulWidget {
  const TechSegmented({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final List<({T value, String title})> options;
  final ValueChanged<T>? onChanged;

  @override
  State<TechSegmented<T>> createState() => _TechSegmentedState<T>();
}

class _TechSegmentedState<T> extends State<TechSegmented<T>>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    value: _indexOf(widget.value).toDouble(),
    lowerBound: -0.3,
    upperBound: 8,
  );

  int _indexOf(T v) {
    final i = widget.options.indexWhere((o) => o.value == v);
    return i < 0 ? 0 : i;
  }

  @override
  void didUpdateWidget(TechSegmented<T> old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      _c.animateWith(
        SpringSimulation(
          TechMotion.spring,
          _c.value,
          _indexOf(widget.value).toDouble(),
          _c.velocity,
        ),
      );
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final segW = c.maxWidth / widget.options.length;
        return Container(
          height: 46,
          decoration: BoxDecoration(
            color: TechPalette.glassFill,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: TechPalette.hairline),
          ),
          child: Stack(
            children: [
              AnimatedBuilder(
                animation: _c,
                builder: (_, _) {
                  final pos = _c.value;
                  // 离整数位越远拉得越长，像液体被拖过去。
                  final frac = (pos - pos.round()).abs();
                  final stretch = math.sin(frac * math.pi) * segW * 0.42;
                  final width = segW - 6 + stretch;
                  final center = (pos + 0.5) * segW;
                  final left = (center - width / 2).clamp(
                    3.0,
                    c.maxWidth - width - 3,
                  );
                  return Positioned(
                    left: left,
                    top: 3,
                    bottom: 3,
                    width: width,
                    child: Container(
                      key: const Key('tech-segment-indicator'),
                      decoration: BoxDecoration(
                        gradient: TechPalette.gradient,
                        borderRadius: BorderRadius.circular(11),
                        boxShadow: [
                          BoxShadow(
                            color: TechPalette.cyan.withValues(alpha: 0.40),
                            blurRadius: 10 + stretch * 0.15,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              Row(
                children: [
                  for (final o in widget.options)
                    Expanded(
                      child: InkWell(
                        key: Key('tech-segment-${o.title}'),
                        borderRadius: BorderRadius.circular(14),
                        splashColor: TechPalette.cyan.withValues(alpha: 0.18),
                        highlightColor: Colors.transparent,
                        onTap: widget.onChanged == null
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                widget.onChanged!(o.value);
                              },
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 200),
                              style: TextStyle(
                                fontFamily: DefaultTextStyle.of(
                                  context,
                                ).style.fontFamily,
                                fontSize: 13.5,
                                fontWeight: o.value == widget.value
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                                color: o.value == widget.value
                                    ? const Color(0xFF06222B)
                                    : AppPalette.textPrimary.withValues(
                                        alpha: 0.85,
                                      ),
                              ),
                              child: Text(
                                o.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 底部玻璃抽屉外壳：模糊背景 + 顶部高光 + 拖拽把手。
class TechGlassSheet extends StatefulWidget {
  const TechGlassSheet({super.key, required this.child});

  final Widget child;

  @override
  State<TechGlassSheet> createState() => _TechGlassSheetState();
}

class _TechGlassSheetState extends State<TechGlassSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: TechMotion.sheetEntrance,
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final anim = CurvedAnimation(parent: _c, curve: Curves.easeOutBack);
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 0.10),
        end: Offset.zero,
      ).animate(anim),
      child: FadeTransition(
        opacity: CurvedAnimation(parent: _c, curve: Curves.easeOut),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              decoration: BoxDecoration(
                color: AppPalette.surface.withValues(
                  alpha: AppPalette.isDark ? 0.82 : 0.92,
                ),
                border: Border(
                  top: BorderSide(
                    color: TechPalette.cyan.withValues(alpha: 0.35),
                  ),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        gradient: TechPalette.gradientAlpha(0.8, 0.8),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Flexible(child: widget.child),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 底部选择器：选项列表、选中辉光，>8 项带搜索。返回选中值，取消返回 null。
Future<T?> showTechChoiceSheet<T>({
  required BuildContext context,
  required String title,
  required T value,
  required List<({T value, String title})> options,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) =>
        _TechChoiceSheet<T>(title: title, value: value, options: options),
  );
}

class _TechChoiceSheet<T> extends StatefulWidget {
  const _TechChoiceSheet({
    required this.title,
    required this.value,
    required this.options,
  });

  final String title;
  final T value;
  final List<({T value, String title})> options;

  @override
  State<_TechChoiceSheet<T>> createState() => _TechChoiceSheetState<T>();
}

class _TechChoiceSheetState<T> extends State<_TechChoiceSheet<T>> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.text.trim().toLowerCase();
    final hits = [
      for (final o in widget.options)
        if (q.isEmpty || o.title.toLowerCase().contains(q)) o,
    ];
    final maxH = MediaQuery.sizeOf(context).height * 0.72;
    return TechGlassSheet(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Text(
                widget.title,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                  color: AppPalette.textPrimary,
                ),
              ),
            ),
            if (widget.options.length > 8)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: TextField(
                  key: const Key('tech-choice-search'),
                  controller: _query,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(color: AppPalette.textPrimary),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '搜索选项',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    filled: true,
                    fillColor: TechPalette.glassFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: TechPalette.hairline),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: TechPalette.hairline),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(
                        color: TechPalette.cyan,
                        width: 1.6,
                      ),
                    ),
                  ),
                ),
              ),
            Flexible(
              child: ShaderMask(
                shaderCallback: (rect) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.black,
                    Colors.black,
                    Colors.transparent,
                  ],
                  stops: [0, 0.04, 0.96, 1],
                ).createShader(rect),
                blendMode: BlendMode.dstIn,
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                  itemCount: hits.length,
                  itemBuilder: (_, i) {
                    final o = hits[i];
                    final selected = o.value == widget.value;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: TechPressScale(
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            key: Key('tech-choice-${o.title}'),
                            borderRadius: BorderRadius.circular(16),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              Navigator.of(context).pop(o.value);
                            },
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 54),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              decoration: BoxDecoration(
                                gradient: selected
                                    ? TechPalette.gradientAlpha(0.20, 0.20)
                                    : null,
                                color: selected ? null : TechPalette.glassFill,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: selected
                                      ? TechPalette.cyan.withValues(alpha: 0.75)
                                      : TechPalette.hairline,
                                  width: selected ? 1.4 : 1,
                                ),
                                boxShadow: selected
                                    ? [
                                        BoxShadow(
                                          color: TechPalette.cyan.withValues(
                                            alpha: 0.28,
                                          ),
                                          blurRadius: 12,
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      o.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: selected
                                            ? FontWeight.w800
                                            : FontWeight.w500,
                                        color: AppPalette.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (selected)
                                    TweenAnimationBuilder<double>(
                                      tween: Tween(begin: 0.4, end: 1),
                                      duration: const Duration(
                                        milliseconds: 380,
                                      ),
                                      curve: Curves.elasticOut,
                                      builder: (_, v, child) => Transform.scale(
                                        scale: v,
                                        child: child,
                                      ),
                                      child: Container(
                                        padding: const EdgeInsets.all(2),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          boxShadow: [
                                            BoxShadow(
                                              color: TechPalette.cyan
                                                  .withValues(alpha: 0.55),
                                              blurRadius: 10,
                                              spreadRadius: 1,
                                            ),
                                          ],
                                        ),
                                        child: Icon(
                                          Icons.check_circle_rounded,
                                          size: 20,
                                          color: TechPalette.glow,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 滚轮日期时间选择（年月日时分秒六列），返回值与原对话框一致；
/// 超出 [firstDate, lastDate] 时确认键禁用并提示。
Future<DateTime?> showTechDateTimeSheet({
  required BuildContext context,
  required DateTime initial,
  required DateTime firstDate,
  required DateTime lastDate,
  required String title,
}) {
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _TechDateTimeSheet(
      initial: initial,
      firstDate: firstDate,
      lastDate: lastDate,
      title: title,
    ),
  );
}

class _TechDateTimeSheet extends StatefulWidget {
  const _TechDateTimeSheet({
    required this.initial,
    required this.firstDate,
    required this.lastDate,
    required this.title,
  });

  final DateTime initial;
  final DateTime firstDate;
  final DateTime lastDate;
  final String title;

  @override
  State<_TechDateTimeSheet> createState() => _TechDateTimeSheetState();
}

class _TechDateTimeSheetState extends State<_TechDateTimeSheet> {
  late int _year, _month, _day, _hour, _minute, _second;

  @override
  void initState() {
    super.initState();
    final d = widget.initial;
    _year = d.year;
    _month = d.month;
    _day = d.day;
    _hour = d.hour;
    _minute = d.minute;
    _second = d.second;
  }

  int get _daysInMonth => DateTime(_year, _month + 1, 0).day;

  DateTime get _result => DateTime(
    _year,
    _month,
    _day.clamp(1, _daysInMonth),
    _hour,
    _minute,
    _second,
  );

  bool get _inRange =>
      !_result.isBefore(widget.firstDate) && !_result.isAfter(widget.lastDate);

  String _two(int n) => n.toString().padLeft(2, '0');

  Widget _wheel({
    required String label,
    required int value,
    required int min,
    required int max,
    required ValueChanged<int> onChanged,
    bool pad = true,
  }) {
    return Expanded(
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.6,
              color: AppPalette.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 168,
            child: ListWheelScrollView.useDelegate(
              key: Key('tech-wheel-$label'),
              controller: FixedExtentScrollController(initialItem: value - min),
              itemExtent: 40,
              diameterRatio: 1.12,
              useMagnifier: true,
              magnification: 1.08,
              overAndUnderCenterOpacity: 0.32,
              physics: const FixedExtentScrollPhysics(),
              onSelectedItemChanged: (i) {
                HapticFeedback.selectionClick();
                onChanged(min + i);
              },
              childDelegate: ListWheelChildBuilderDelegate(
                childCount: max - min + 1,
                builder: (_, i) {
                  final v = min + i;
                  final selected = v == value;
                  return Center(
                    child: Text(
                      pad ? _two(v) : '$v',
                      style: TextStyle(
                        fontFamily: TechPalette.mono,
                        fontSize: selected ? 20 : 16,
                        fontWeight: selected
                            ? FontWeight.w800
                            : FontWeight.w500,
                        color: selected
                            ? TechPalette.accentText
                            : AppPalette.textSecondary.withValues(alpha: 0.75),
                        shadows: selected
                            ? [
                                Shadow(
                                  color: TechPalette.cyan.withValues(
                                    alpha: 0.8,
                                  ),
                                  blurRadius: 12,
                                ),
                              ]
                            : null,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return TechGlassSheet(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                      color: AppPalette.textPrimary,
                    ),
                  ),
                ),
                Text(
                  '${r.year}/${_two(r.month)}/${_two(r.day)} '
                  '${_two(r.hour)}:${_two(r.minute)}:${_two(r.second)}',
                  key: const Key('tech-datetime-preview'),
                  style: TextStyle(
                    fontFamily: TechPalette.mono,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: TechPalette.accentText,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Stack(
              children: [
                // 中间高亮带
                Positioned(
                  left: 0,
                  right: 0,
                  top: 23 + 64,
                  height: 40,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: TechPalette.gradientAlpha(0.16, 0.16),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: TechPalette.cyan.withValues(alpha: 0.45),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    _wheel(
                      label: '年',
                      value: _year,
                      min: widget.firstDate.year,
                      max: widget.lastDate.year,
                      pad: false,
                      onChanged: (v) => setState(() => _year = v),
                    ),
                    _wheel(
                      label: '月',
                      value: _month,
                      min: 1,
                      max: 12,
                      onChanged: (v) => setState(() {
                        _month = v;
                        if (_day > _daysInMonth) _day = _daysInMonth;
                      }),
                    ),
                    _wheel(
                      label: '日',
                      value: _day.clamp(1, _daysInMonth),
                      min: 1,
                      max: _daysInMonth,
                      onChanged: (v) => setState(() => _day = v),
                    ),
                    _wheel(
                      label: '时',
                      value: _hour,
                      min: 0,
                      max: 23,
                      onChanged: (v) => setState(() => _hour = v),
                    ),
                    _wheel(
                      label: '分',
                      value: _minute,
                      min: 0,
                      max: 59,
                      onChanged: (v) => setState(() => _minute = v),
                    ),
                    _wheel(
                      label: '秒',
                      value: _second,
                      min: 0,
                      max: 59,
                      onChanged: (v) => setState(() => _second = v),
                    ),
                  ],
                ),
              ],
            ),
            if (!_inRange)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '时间超出可选范围',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const Key('tech-datetime-cancel'),
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      shape: const StadiumBorder(),
                      side: BorderSide(color: TechPalette.hairline),
                      foregroundColor: AppPalette.textPrimary,
                    ),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TechPressScale(
                    enabled: _inRange,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: _inRange ? TechPalette.gradient : null,
                        color: _inRange
                            ? null
                            : AppPalette.border.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: _inRange
                            ? [
                                BoxShadow(
                                  color: TechPalette.cyan.withValues(
                                    alpha: 0.40,
                                  ),
                                  blurRadius: 14,
                                ),
                              ]
                            : null,
                      ),
                      child: FilledButton(
                        key: const Key('tech-datetime-confirm'),
                        onPressed: _inRange
                            ? () => Navigator.of(context).pop(_result)
                            : null,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          foregroundColor: const Color(0xFF06222B),
                          textStyle: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                          shape: const StadiumBorder(),
                        ),
                        child: Text(
                          '确定',
                          style: TextStyle(
                            fontFamily: Theme.of(
                              context,
                            ).textTheme.bodyMedium?.fontFamily,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 科技风滑杆主题：渐变感轨道（青色激活段）+ 辉光拇指 + 数值气泡。
/// 设置里暂无统一滑杆入口时，供安卓分支 Slider 包一层即可。
class TechSliderTheme extends StatelessWidget {
  const TechSliderTheme({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SliderTheme(
      data: SliderThemeData(
        trackHeight: 5,
        activeTrackColor: TechPalette.cyan,
        inactiveTrackColor: AppPalette.border.withValues(alpha: 0.6),
        thumbColor: Colors.white,
        overlayColor: TechPalette.cyan.withValues(alpha: 0.18),
        valueIndicatorColor: TechPalette.blue,
        valueIndicatorTextStyle: const TextStyle(
          fontFamily: TechPalette.mono,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
        showValueIndicator: ShowValueIndicator.onDrag,
      ),
      child: child,
    );
  }
}
