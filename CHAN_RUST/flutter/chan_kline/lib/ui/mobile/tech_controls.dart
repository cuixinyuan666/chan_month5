import 'dart:ui';

import 'package:flutter/material.dart';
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
        scale: _down ? 0.98 : 1,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutBack,
        child: widget.child,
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
    return FadeTransition(
      opacity: anim,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.06),
          end: Offset.zero,
        ).animate(anim),
        child: widget.child,
      ),
    );
  }
}

/// 渐变轨道 + 辉光的自定义开关（安卓分支）。
class TechSwitch extends StatelessWidget {
  const TechSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Semantics(
      toggled: value,
      button: true,
      child: GestureDetector(
        key: const Key('tech-switch'),
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                onChanged!(!value);
              }
            : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          width: 52,
          height: 30,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: value && enabled ? TechPalette.gradient : null,
            color: value && enabled
                ? null
                : AppPalette.border.withValues(
                    alpha: AppPalette.isDark ? 0.55 : 0.8,
                  ),
            border: Border.all(
              color: value
                  ? TechPalette.cyan.withValues(alpha: 0.55)
                  : TechPalette.hairline,
            ),
            boxShadow: value && enabled
                ? [
                    BoxShadow(
                      color: TechPalette.cyan.withValues(alpha: 0.45),
                      blurRadius: 12,
                      spreadRadius: 0.5,
                    ),
                  ]
                : null,
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutBack,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: enabled ? 1 : 0.6),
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
        ),
      ),
    );
  }
}

/// 分段控制器：滑动渐变指示块（2~4 个选项）。
class TechSegmented<T> extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final selectedIndex = options.indexWhere((o) => o.value == value);
    return LayoutBuilder(
      builder: (context, c) {
        final segW = c.maxWidth / options.length;
        return Container(
          height: 46,
          decoration: BoxDecoration(
            color: TechPalette.glassFill,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: TechPalette.hairline),
          ),
          child: Stack(
            children: [
              if (selectedIndex >= 0)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutBack,
                  left: segW * selectedIndex + 3,
                  top: 3,
                  bottom: 3,
                  width: segW - 6,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: TechPalette.gradient,
                      borderRadius: BorderRadius.circular(11),
                      boxShadow: [
                        BoxShadow(
                          color: TechPalette.cyan.withValues(alpha: 0.40),
                          blurRadius: 10,
                        ),
                      ],
                    ),
                  ),
                ),
              Row(
                children: [
                  for (final o in options)
                    Expanded(
                      child: InkWell(
                        key: Key('tech-segment-${o.title}'),
                        borderRadius: BorderRadius.circular(14),
                        onTap: onChanged == null
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                onChanged!(o.value);
                              },
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              o.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: o.value == value
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                                color: o.value == value
                                    ? const Color(0xFF06222B)
                                    : AppPalette.textPrimary.withValues(
                                        alpha: 0.85,
                                      ),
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
class TechGlassSheet extends StatelessWidget {
  const TechGlassSheet({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          decoration: BoxDecoration(
            color: AppPalette.surface.withValues(
              alpha: AppPalette.isDark ? 0.82 : 0.92,
            ),
            border: Border(
              top: BorderSide(color: TechPalette.cyan.withValues(alpha: 0.35)),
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
                Flexible(child: child),
              ],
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
                            padding: const EdgeInsets.symmetric(horizontal: 16),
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
                                  Icon(
                                    Icons.check_circle_rounded,
                                    size: 20,
                                    color: TechPalette.glow,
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
              diameterRatio: 1.6,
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
                            fontFamily: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.fontFamily,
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
