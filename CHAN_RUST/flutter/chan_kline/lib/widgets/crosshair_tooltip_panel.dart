import 'dart:ui' show FontFeature, ImageFilter;

import 'package:flutter/material.dart';

import '../models/bar_feature_lookup.dart';
import 'package:chan_kline/theme/app_palette.dart';
import 'package:chan_kline/ui/mobile/tech_controls.dart' show TechPalette;

// HUD 画家与面板共用的几何参数（库级常量，供 const 构造使用）。
const double _headerH = 36;
const double _shellRadius = 16;

/// 一个读数片段：前缀标记（B/S/G/O/H/年/月/日/周…）+ 数值。
/// 复合读数按片段拆成多行，前缀单独成列，数字对齐在数值列。
class _CellFragment {
  const _CellFragment(this.tag, this.value);
  final String tag;
  final String value;
}

/// 十字线 tooltip：桌面两列对齐 + 半透明底；安卓横向为双列表格 HUD。
///
/// [axis] = vertical（默认，桌面停靠/悬浮）：每行「标签: 值」两列，纵向滚动，
/// 保持原有扁平样式零变化。
/// [axis] = horizontal（安卓竖屏底部停靠）：按分隔行切成分类列、左右滑切换，
/// 每列是一张「指标名 | 读数」双列表格（行线 / 列线 / 斑马纹 / 列头），
/// 列内独立纵向滚动；外壳走现代科技风 HUD（毛玻璃 / 渐变描边 / 极淡网格 /
/// 角标 / 渐变标题 / LIVE 状态），与轮盘、设置同一套设计语言。
class CrosshairTooltipPanel extends StatelessWidget {
  const CrosshairTooltipPanel({
    super.key,
    required this.rows,
    required this.scrollController,
    required this.maxWidth,
    required this.maxHeight,
    this.onClose,
    this.axis = Axis.vertical,
  });

  final List<CrosshairTooltipRow> rows;
  final ScrollController scrollController;
  final double maxWidth;
  final double maxHeight;
  /// 关闭 tooltip，保留十字线
  final VoidCallback? onClose;
  /// 内容滚动/排列方向。桌面用 vertical；安卓竖屏底部停靠用 horizontal。
  final Axis axis;

  static TextStyle get _labelStyle => TextStyle(
    color: AppPalette.textPrimary,
    fontSize: 11,
    fontWeight: FontWeight.w600,
    fontFamily: 'Consolas',
    height: 1.35,
  );
  static TextStyle get _valueStyle => TextStyle(
    color: AppPalette.textPrimary,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    fontFamily: 'Consolas',
    height: 1.35,
  );
  static TextStyle get _sepStyle => TextStyle(
    color: AppPalette.textSecondary,
    fontSize: 10,
    fontFamily: 'Consolas',
    height: 1.1,
  );

  /// 超量重复后裁切，保证贴齐左右边框（避免 TextPainter 测宽偏短留缝）
  static const _sepRepeat = 256;

  // ─────────── 安卓横向科技风 HUD 参数 ───────────
  static const double _cardRadius = 12;
  static const double _colHeaderH = 26;
  // 内容区留白：header 36 + fadeDivider 1 + 上下 border 2 + 1 防溢出。
  static const double _chromeH = 40;
  static const double _colPadL = 8;
  static const double _colPadR = 8;
  static const double _colGap = 7; // 名称列与数值列之间（竖网格线居中于此）

  @override
  Widget build(BuildContext context) {
    // 安卓横向：科技风 HUD 外壳；桌面纵向保持原扁平样式零变化。
    if (axis == Axis.horizontal) return _buildTechShell(context);
    return Material(
      color: AppPalette.rgb(0x00000000),
      elevation: 4,
      child: Container(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
        decoration: BoxDecoration(
          // 跟主题走：深色主题近黑底，浅色/护眼主题浅底，不再写死纯黑。
          color: AppPalette.overlayBg,
          border: Border.all(color: AppPalette.border, width: 1),
          borderRadius: BorderRadius.circular(2),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 28,
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(left: 8),
                      child: Text(
                        '十字信息',
                        style: TextStyle(
                          color: AppPalette.rgb(0xFF94A3B8),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  if (onClose != null)
                    IconButton(
                      tooltip: '关闭信息框',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 28,
                        height: 28,
                      ),
                      iconSize: 16,
                      onPressed: onClose,
                      icon: Icon(
                        Icons.close,
                        color: AppPalette.textPrimary,
                      ),
                    ),
                ],
              ),
            ),
            Divider(height: 1, color: AppPalette.rgb(0x33FFFFFF)),
            _buildVerticalContent(context),
          ],
        ),
      ),
    );
  }

  // ══════════════════ 安卓横向：现代科技风 HUD ══════════════════

  /// 外壳：毛玻璃 + 渐变描边/角标 + 极淡网格纹理 + 双行渐变标题。
  Widget _buildTechShell(BuildContext context) {
    final itemCount = rows.where((r) => !r.isSeparator && !r.isStar).length;
    return Container(
      constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
      decoration: _shellDecoration(),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          // 真·毛玻璃：把背后的 K 线画面模糊成柔光底。
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(_shellRadius),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          // 极淡科技网格纹理（静态，不干扰读数）。
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _HudTexturePainter(dark: AppPalette.isDark),
              ),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildTechHeader(itemCount),
              TechPalette.fadeDivider(),
              _buildHorizontalContent(context),
            ],
          ),
          // 渐变圆角描边 + 四角 HUD 角标，压在最上层但不吃事件。
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _HudFramePainter(dark: AppPalette.isDark),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static BoxDecoration _shellDecoration() {
    final fill = AppPalette.isDark
        ? const Color(0xEA0C1420)
        : const Color(0xF2FFFFFF);
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.alphaBlend(
            TechPalette.cyan.withValues(alpha: AppPalette.isDark ? 0.09 : 0.05),
            fill,
          ),
          fill,
          Color.alphaBlend(
            TechPalette.blue.withValues(alpha: AppPalette.isDark ? 0.07 : 0.04),
            fill,
          ),
        ],
      ),
      borderRadius: BorderRadius.circular(_shellRadius),
      border: Border.all(color: TechPalette.hairline, width: 1),
      boxShadow: [
        BoxShadow(
          color: AppPalette.isDark
              ? TechPalette.blue.withValues(alpha: 0.16)
              : Colors.black.withValues(alpha: 0.07),
          blurRadius: 20,
          offset: const Offset(0, 6),
        ),
      ],
    );
  }

  /// 标题栏：渐变竖条 + 双行标题 + LIVE 状态胶囊 + 条目数 + 圆角关闭钮。
  Widget _buildTechHeader(int itemCount) {
    return SizedBox(
      height: _headerH,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const SizedBox(width: 12),
          Container(
            width: 3,
            height: 18,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              gradient: TechPalette.gradient,
            ),
          ),
          const SizedBox(width: 8),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ShaderMask(
                shaderCallback: (rect) =>
                    TechPalette.gradient.createShader(rect),
                child: const Text(
                  '十字信息',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    height: 1.1,
                  ),
                ),
              ),
              Text(
                'CROSSHAIR · DATA',
                style: TextStyle(
                  color: AppPalette.textSecondary.withValues(alpha: 0.7),
                  fontSize: 7.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.1,
                  height: 1.3,
                ),
              ),
            ],
          ),
          const SizedBox(width: 9),
          // LIVE 状态：青色呼吸点 + 胶囊底。
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: TechPalette.cyan.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: TechPalette.cyan.withValues(alpha: 0.38),
                width: 0.8,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: TechPalette.cyan,
                    boxShadow: [
                      BoxShadow(
                        color: TechPalette.cyan.withValues(alpha: 0.8),
                        blurRadius: 4,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  'LIVE',
                  style: TextStyle(
                    color: TechPalette.accentText,
                    fontSize: 7.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          Text(
            '$itemCount 项',
            style: TextStyle(
              color: AppPalette.textSecondary,
              fontSize: 9,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 4),
          if (onClose != null)
            Material(
              color: AppPalette.textSecondary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: onClose,
                child: SizedBox(
                  width: 26,
                  height: 26,
                  child: Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: AppPalette.textSecondary,
                  ),
                ),
              ),
            ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  /// 横向内容：按分隔行切成若干「表格列」，外层左右滑切换，列内上下滑。
  Widget _buildHorizontalContent(BuildContext context) {
    final groups = _groups();
    if (groups.isEmpty) return const SizedBox.shrink();

    final contentH = maxHeight > _chromeH + 8 ? maxHeight - _chromeH : maxHeight;

    return SizedBox(
      height: contentH,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: true),
        child: SingleChildScrollView(
          controller: scrollController,
          scrollDirection: Axis.horizontal,
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var gi = 0; gi < groups.length; gi++) ...[
                if (gi > 0) const SizedBox(width: 6),
                SizedBox(
                  height: contentH - 12,
                  child: _buildTableColumn(context, groups[gi], gi),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 按 separator / starSeparator 切成分类块（分隔行本身不单独成列）。
  List<List<CrosshairTooltipRow>> _groups() {
    final groups = <List<CrosshairTooltipRow>>[];
    var cur = <CrosshairTooltipRow>[];
    for (final row in rows) {
      if (row.isSeparator || row.isStar) {
        if (cur.isNotEmpty) {
          groups.add(cur);
          cur = <CrosshairTooltipRow>[];
        }
      } else {
        cur.add(row);
      }
    }
    if (cur.isNotEmpty) groups.add(cur);
    return groups;
  }

  /// 单个分类列 = 一张双列表格卡：列头（序号 / 分类名 / 行数）+ 网格表体。
  Widget _buildTableColumn(
    BuildContext context,
    List<CrosshairTooltipRow> group,
    int index,
  ) {
    // 列宽按内容估算，钳制在紧凑区间，避免左右滑距离过长。
    // 三列：指标名 / 前缀标记 / 数值。
    var maxLabelW = 0.0;
    var maxTagW = 0.0;
    var maxValueW = 0.0;
    for (final r in group) {
      final lw = _tableTextW(r.label);
      if (lw > maxLabelW) maxLabelW = lw;
      for (final f in _fragments(r.value)) {
        final tw = _tableTextW(f.tag);
        // 日期串（2024/07/19）中文/宽体字体下易折行，额外留一段余量。
        final vw = _tableTextW(f.value) +
            (f.tag.isEmpty && f.value.contains('/') ? 12.0 : 0.0);
        if (tw > maxTagW) maxTagW = tw;
        if (vw > maxValueW) maxValueW = vw;
      }
    }
    final labelW = (maxLabelW + 3).clamp(46.0, 88.0);
    final tagW = (maxTagW + 4).clamp(14.0, 30.0);
    final valueW = (maxValueW + 3).clamp(42.0, 96.0);
    final colW = _colPadL + labelW + _colGap + tagW + 4 + valueW + _colPadR;

    return Container(
      key: Key('tooltip-table-col-$index'),
      width: colW,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              Colors.white.withValues(alpha: AppPalette.isDark ? 0.055 : 0.35),
              TechPalette.glassFill,
            ),
            TechPalette.glassFill,
          ],
        ),
        borderRadius: BorderRadius.circular(_cardRadius),
        border: Border.all(color: TechPalette.hairline, width: 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildColumnHeader(group, index),
          // 顶部渐变光条：渐隐 + 右端亮点，标识分类列。
          Container(
            height: 2,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  TechPalette.cyan.withValues(alpha: 0.85),
                  TechPalette.blue.withValues(alpha: 0.55),
                  TechPalette.blue.withValues(alpha: 0.0),
                ],
                stops: const [0, 0.35, 1],
              ),
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                // 固定的竖向网格线（名称列 / 前缀列 / 数值列分界），不随行滚动。
                for (final x in [
                  _colPadL + labelW + _colGap / 2,
                  _colPadL + labelW + _colGap + tagW + 2,
                ])
                  Positioned(
                    left: x,
                    top: 0,
                    bottom: 0,
                    child: Container(
                      width: 1,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            TechPalette.cyan.withValues(alpha: 0.0),
                            TechPalette.hairline,
                            TechPalette.hairline.withValues(alpha: 0.15),
                          ],
                        ),
                      ),
                    ),
                  ),
                // 表体：列内独立纵向滚动，信息再多也能上下滑查看完整内容。
                Positioned.fill(
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context)
                        .copyWith(scrollbars: true),
                    child: SingleChildScrollView(
                      physics: const ClampingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(
                        _colPadL,
                        4,
                        _colPadR,
                        6,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < group.length; i++)
                            _buildTableRow(group[i], i, labelW, tagW, valueW),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 列头：渐变序号胶囊 + 语义分类名（主）+ 层级与行数（副）。
  ///
  /// 层级 K0/K1 不再当标题——它只是「哪一层」，真正该一眼看到的是
  /// 「买卖点 / 分型确认 / 合并框 / 中枢 / 背驰」这类业务语义。
  Widget _buildColumnHeader(List<CrosshairTooltipRow> group, int index) {
    final meta = _groupMeta(group);
    return Container(
      height: _colHeaderH,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            TechPalette.cyan.withValues(alpha: AppPalette.isDark ? 0.13 : 0.10),
            TechPalette.blue.withValues(alpha: 0.02),
          ],
        ),
        border: Border(
          bottom: BorderSide(
            color: TechPalette.hairline.withValues(alpha: 0.7),
            width: 0.8,
          ),
        ),
      ),
      child: Row(
        children: [
          // 序号胶囊：青蓝渐变底 + 白色等宽数字。
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
            decoration: BoxDecoration(
              gradient: TechPalette.gradient,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              _two(index + 1),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 8.5,
                fontWeight: FontWeight.w800,
                height: 1.1,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  meta.title,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppPalette.textPrimary,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
                Text(
                  '${meta.level ?? '综合'} · ${group.length} 项',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppPalette.textSecondary.withValues(alpha: 0.75),
                    fontSize: 7.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 表体一行：指标名列 |（前缀列 | 数值列）× N 个读数片段。
  /// 斑马底色 + 底部细横线构成表格网格；前缀与数值各自独立成列。
  Widget _buildTableRow(
    CrosshairTooltipRow r,
    int i,
    double labelW,
    double tagW,
    double valueW,
  ) {
    final placeholder = _isPlaceholder(r);
    final frags = placeholder
        ? [_CellFragment('', '—')]
        : _fragments(r.value);
    final zebra = i.isEven
        ? (AppPalette.isDark
            ? Colors.white.withValues(alpha: 0.028)
            : Colors.black.withValues(alpha: 0.022))
        : Colors.transparent;

    final valueColor = placeholder
        ? AppPalette.textSecondary.withValues(alpha: 0.38)
        : (AppPalette.isDark ? TechPalette.cyan : TechPalette.accentText);
    TextStyle tagStyle = TextStyle(
      color: placeholder
          ? AppPalette.textSecondary.withValues(alpha: 0.38)
          : AppPalette.textSecondary.withValues(alpha: 0.85),
      fontSize: 9.5,
      fontWeight: FontWeight.w600,
      height: 1.25,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    TextStyle valueStyle = TextStyle(
      color: valueColor,
      fontSize: 10,
      fontWeight: FontWeight.w700,
      height: 1.25,
      // 不绑定单一等宽字体族：中文数值（周一/龙虎榜类别等）能正常回退，
      // 数字仍用 tabularFigures 保持列对齐。
      fontFeatures: const [FontFeature.tabularFigures()],
      shadows: AppPalette.isDark && !placeholder
          ? [
              Shadow(
                color: TechPalette.cyan.withValues(alpha: 0.45),
                blurRadius: 5,
              ),
            ]
          : null,
    );

    return Container(
      decoration: BoxDecoration(
        color: zebra,
        border: Border(
          bottom: BorderSide(
            color: TechPalette.hairline.withValues(alpha: 0.4),
            width: 0.6,
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: labelW,
            child: Text(
              r.label,
              softWrap: true,
              style: TextStyle(
                color: placeholder
                    ? AppPalette.textSecondary.withValues(alpha: 0.45)
                    : AppPalette.textSecondary,
                fontSize: 9.5,
                fontWeight: FontWeight.w500,
                height: 1.25,
              ),
            ),
          ),
          const SizedBox(width: _colGap),
          // 前缀列 + 数值列：每个读数片段一行，前缀与数值对齐成列。
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final f in frags)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: tagW,
                        child: Text(
                          f.tag,
                          textAlign: TextAlign.right,
                          style: tagStyle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          f.value,
                          softWrap: true,
                          textAlign: TextAlign.right,
                          style: valueStyle,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 业务语义规则：指标名里的关键词 → 统一的分类名（同类指标聚到同一分类）。
  /// 顺序即优先级：先具体后宽泛（如「笔数峰」先于「笔数」，否则会误归行情）。
  static const _semanticRules = <(String, String)>[
    ('日期', '日期'),
    ('BS', '买卖点'),
    ('分型确认', '分型确认'),
    ('分型判断', '分型判断'),
    ('分型极点距', '分型极点'),
    ('截断', '分型极点'),
    ('合并', '合并框'),
    ('中枢', '中枢'),
    ('ZG', '中枢'),
    ('ZD', '中枢'),
    ('背驰', '背驰'),
    ('筹码峰', '筹码峰'),
    ('笔数峰', '笔数峰'),
    ('成交量', '行情量能'),
    ('笔数', '行情量能'),
    ('比例', '比例节奏'),
    ('节奏', '比例节奏'),
    ('均线', '均线'),
    ('idx', '索引'),
  ];
  static final _levelPrefixRe = RegExp(r'^(K\d+)');
  static const _sourceNames = ['百度', '东财', '两融', '龙虎榜', 'TV'];

  static String? _semanticOf(String label) {
    for (final (kw, name) in _semanticRules) {
      if (label.contains(kw)) return name;
    }
    return null;
  }

  /// 分类元数据：(语义标题, 层级标记)。
  ///
  /// 层级 K0/K1 只是副信息，主标题必须是业务语义——同类指标（含各层的
  /// K0/K1 买卖点、各层分型确认）都聚到同一个名字下，不再叫「K0 层」。
  static ({String title, String? level}) _groupMeta(
      List<CrosshairTooltipRow> group) {
    if (group.isEmpty) return (title: '其他指标', level: null);

    // 数据源块整体优先：百度 / 东财 / 两融 / 龙虎榜 / TV。
    for (final k in _sourceNames) {
      if (group.every((r) => r.label.startsWith(k))) {
        return (title: k == 'TV' ? 'TV 评级' : k, level: null);
      }
    }

    // 逐级投票：组内命中最多的语义作为分类名。
    final votes = <String, int>{};
    String? level;
    for (final r in group) {
      final m = _levelPrefixRe.firstMatch(r.label);
      if (m != null) level ??= m.group(1);
      final key = _semanticOf(r.label);
      if (key != null) votes[key] = (votes[key] ?? 0) + 1;
    }
    if (votes.isEmpty) return (title: '其他指标', level: level);
    var best = votes.entries.first;
    for (final e in votes.entries) {
      if (e.value > best.value) best = e;
    }
    return (title: best.key, level: level);
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  /// 把原始数值串拆成若干「读数片段」：每段 = (前缀标记, 数值)。
  ///
  /// - `B【30】/S【50】/G【20】` → (B,30)(S,50)(G,20) —— 字母独立成列
  /// - `O【11.89】/H【11.90】` → (O,11.89)(H,11.90)
  /// - `in0.1/out0.2/r0.5/d1` → (in,0.1)(out,0.2)(r,0.5)(d,1)
  /// - `2024/07/19     周一` → ('',2024/07/19)('',周一) —— 日期与星期分行
  /// - 普通 `【3】` → ('',3)
  static final _dateTimeRe = RegExp(r'^(\d{4}[/-]\d{1,2}[/-]\d{1,2})\s+(.+)$');
  static final _tagNumRe = RegExp(r'^([A-Za-z]+)\s*([-+]?\d.*)$');

  static List<_CellFragment> _fragments(String raw) {
    final plain = raw.replaceAll('【', '').replaceAll('】', '');
    if (plain.isEmpty) return const [];

    // 日期时间：日期一行、星期（或时段）一行。
    final dm = _dateTimeRe.firstMatch(plain);
    if (dm != null) {
      return [
        _CellFragment('', dm.group(1)!),
        _CellFragment('', dm.group(2)!.trim()),
      ];
    }

    // 复合读数：按 / 拆，每段「字母前缀 + 数字」独立成片段。
    if (plain.contains('/')) {
      final parts = plain.split('/').map((e) => e.trim()).toList();
      if (parts.length > 1 && parts.every(_isTaggedNumber)) {
        return [for (final p in parts) _splitTagNumber(p)];
      }
    }

    // 单个带前缀读数（无斜杠）。
    if (_isTaggedNumber(plain)) return [_splitTagNumber(plain)];

    return [_CellFragment('', plain)];
  }

  /// 是否为「字母前缀 + 数字」读数（B30 / O11.89 / in0.1 …）。
  static bool _isTaggedNumber(String s) {
    final m = _tagNumRe.firstMatch(s);
    return m != null;
  }

  static _CellFragment _splitTagNumber(String s) {
    final m = _tagNumRe.firstMatch(s);
    if (m != null) return _CellFragment(m.group(1)!, m.group(2)!);
    return _CellFragment('', s);
  }

  /// 是否为「无数据」占位行（value 为 boxNum(null) = 【—】）。
  static bool _isPlaceholder(CrosshairTooltipRow r) =>
      !r.isSeparator && !r.isStar && r.value == '【—】';

  /// 表格字体下的粗略文本宽：中文/全角 9.5px，ASCII 字母数字 5.4px，其余 4.5px。
  static double _tableTextW(String s) {
    var w = 0.0;
    for (final c in s.runes) {
      if (c > 0x2E80) {
        w += 9.5;
      } else if ((c >= 48 && c <= 57) ||
          (c >= 65 && c <= 90) ||
          (c >= 97 && c <= 122)) {
        w += 5.4;
      } else {
        w += 4.5;
      }
    }
    return w;
  }

  /// 纵向内容（桌面停靠/悬浮）：每行「标签: 值」两列，纵向滚动，原样保留。
  Widget _buildVerticalContent(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxHeight > 40 ? maxHeight - 32 : maxHeight,
      ),
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: true),
        child: SingleChildScrollView(
          controller: scrollController,
          physics: const ClampingScrollPhysics(),
          // 仅上下内边距；左右内边距下放到各数据行，使分隔线铺满 tooltip 边框
          padding: const EdgeInsets.only(top: 4, bottom: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final row in rows)
                if (row.isSeparator || row.isStar)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: SizedBox(
                      width: double.infinity,
                      child: ClipRect(
                        child: Text(
                          row.isSeparator
                              ? '=' * _sepRepeat
                              : '-。-' * _sepRepeat,
                          style: _sepStyle,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.clip,
                        ),
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 1,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 108,
                          child: Text(
                            '${row.label}:',
                            style: _labelStyle,
                            softWrap: false,
                            overflow: TextOverflow.clip,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            row.value,
                            style: _valueStyle,
                            textAlign: TextAlign.right,
                          ),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// HUD 底纹：极淡的科技网格（竖线）+ 顶部一线青蓝光晕，静态不干扰读数。
class _HudTexturePainter extends CustomPainter {
  const _HudTexturePainter({required this.dark});
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final grid = Paint()
      ..color = TechPalette.cyan.withValues(alpha: dark ? 0.035 : 0.025)
      ..strokeWidth = 0.5;
    for (var x = 24.0; x < w; x += 24) {
      canvas.drawLine(Offset(x, _headerH), Offset(x, h), grid);
    }
    final glow = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          TechPalette.cyan.withValues(alpha: dark ? 0.10 : 0.06),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, 46));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, 46), glow);
  }

  @override
  bool shouldRepaint(covariant _HudTexturePainter old) => old.dark != dark;
}

/// 渐变圆角描边 + 四角 HUD 角标，压在外壳最上层。
class _HudFramePainter extends CustomPainter {
  const _HudFramePainter({required this.dark});
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.8),
      const Radius.circular(_shellRadius),
    );
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..shader = TechPalette.gradientAlpha(
        dark ? 0.8 : 0.55,
        dark ? 0.4 : 0.3,
      ).createShader(rect);
    canvas.drawRRect(rrect, border);

    final p = Paint()
      ..color = TechPalette.cyan.withValues(alpha: dark ? 0.75 : 0.5)
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const len = 9.0, inset = 4.0;
    void corner(double x, double y, double dx, double dy) {
      canvas.drawLine(Offset(x, y), Offset(x + dx * len, y), p);
      canvas.drawLine(Offset(x, y), Offset(x, y + dy * len), p);
    }
    corner(inset, inset, 1, 1);
    corner(size.width - inset, inset, -1, 1);
    corner(inset, size.height - inset, 1, -1);
    corner(size.width - inset, size.height - inset, -1, -1);
  }

  @override
  bool shouldRepaint(covariant _HudFramePainter old) => old.dark != dark;
}
