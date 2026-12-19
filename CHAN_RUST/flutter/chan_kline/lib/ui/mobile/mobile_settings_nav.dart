import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:chan_kline/theme/app_palette.dart';

import 'tech_controls.dart';
import '../settings_panel_widgets.dart'
    show SettingsDeskSection, SettingsGroupLabel, SettingsPanelTheme;

/// 安卓设置抽屉的移动端整体导航：主列表 → 分组列表 → 分组设置项子详情。
///
/// 这是按移动端操作习惯做的整体重构，不是桌面 [SettingsDesk] 的局部换皮：
/// 桌面是「常驻左栏/顶部标签 + 单页长列表平铺」，本组件是系统设置 App 式的
/// 三级抽屉导航——点分类、点分组、进具体设置项，每级左上角返回，配合
/// 触摸大目标、整行可点、卡片分组与柔和的图标色块，信息层级更清晰。
///
/// 与 [SettingsDesk] 共用同一份 [SettingsDeskSection] 数据契约（标题/图标/
/// 摘要/搜索词/子项），桌面端渲染逻辑完全不受影响；仅由 [SettingsHomePanel]
/// 在 forMobileSheet 时选用本组件。
class MobileSettingsDrillDown extends StatefulWidget {
  const MobileSettingsDrillDown({
    super.key,
    required this.index,
    required this.onChanged,
    required this.sections,
  });

  /// 当前选中的分类下标（与桌面分区台共用同一个状态，便于下次切回桌面时
  /// 停留在同一分类）。
  final int index;
  final ValueChanged<int> onChanged;
  final List<SettingsDeskSection> sections;

  @override
  State<MobileSettingsDrillDown> createState() =>
      _MobileSettingsDrillDownState();
}

class _MobileSettingsDrillDownState extends State<MobileSettingsDrillDown> {
  final _query = TextEditingController();
  final _scrolls = <int, ScrollController>{};

  /// null = 主列表；非 null = 正在看该下标分类的「分组列表」页。
  int? _drillIndex;

  /// 三级导航：在 [_drillIndex] 分类下，又点进了第几个分组。
  /// null = 还在分组列表页；非 null = 正在看该分组的设置项子详情页。
  int? _subGroupIndex;

  /// 把某分类的 children 按 SettingsGroupLabel 切成若干分组。
  /// 每个分组 = (标题, 该组 widget 列表)。分组标题之前的游离项归入「其它」。
  List<({String title, List<Widget> items})> _groupsOf(int i) {
    final result = <({String title, List<Widget> items})>[];
    var currentTitle = '其它';
    var current = <Widget>[];
    for (final w in widget.sections[i].children) {
      if (w is SettingsGroupLabel) {
        if (current.isNotEmpty) {
          result.add((title: currentTitle, items: List<Widget>.of(current)));
          current = <Widget>[];
        }
        currentTitle = w.text;
      } else {
        current.add(w);
      }
    }
    if (current.isNotEmpty) {
      result.add((title: currentTitle, items: List<Widget>.of(current)));
    }
    return result;
  }

  /// 科技风配色收敛：只用青蓝渐变两端色交替，其余全走中性灰阶，
  /// 不再五色糖果轮换。
  static const List<Color> _tints = [TechPalette.cyan, TechPalette.blue];

  @override
  void initState() {
    super.initState();
    _drillIndex = null;
  }

  @override
  void dispose() {
    _query.dispose();
    for (final c in _scrolls.values) {
      c.dispose();
    }
    super.dispose();
  }

  ScrollController _ctrl(int i) =>
      _scrolls.putIfAbsent(i, ScrollController.new);

  List<int> _hits() {
    final q = _query.text.trim().toLowerCase();
    if (q.isEmpty) {
      return [for (var i = 0; i < widget.sections.length; i++) i];
    }
    final out = <int>[];
    for (var i = 0; i < widget.sections.length; i++) {
      final s = widget.sections[i];
      final blob = '${s.title} ${s.railLabel} ${s.summary} ${s.searchTerms}'
          .toLowerCase();
      if (blob.contains(q)) out.add(i);
    }
    return out;
  }

  void _drillInto(int i) {
    if (SettingsPanelTheme.androidNative) HapticFeedback.selectionClick();
    widget.onChanged(i);
    setState(() {
      _drillIndex = i;
      _subGroupIndex = null;
    });
  }

  /// 进入某分类下的第 g 个分组子详情页。
  void _drillSub(int g) {
    if (SettingsPanelTheme.androidNative) HapticFeedback.selectionClick();
    setState(() => _subGroupIndex = g);
  }

  /// 返回：子详情页 → 分组列表 → 主列表，逐级退回。
  void _back() {
    if (SettingsPanelTheme.androidNative) HapticFeedback.selectionClick();
    setState(() {
      if (_subGroupIndex != null) {
        _subGroupIndex = null;
      } else {
        _drillIndex = null;
      }
    });
  }

  /// 把调用方塞进 children 里占位用的 SizedBox 统一剔除，只留一层间距，
  /// 做法与桌面 SettingsDesk._spaced 一致，避免详情页间距被叠成两倍。
  List<Widget> _spaced(List<Widget> children) {
    final items = <Widget>[
      for (final c in children)
        if (c is! SizedBox) c,
    ];
    return [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0) const SizedBox(height: SettingsPanelTheme.fieldGap + 2),
        items[i],
      ],
    ];
  }

  Color get _hairline => TechPalette.hairline;

  Color _iconTint(Color tint) =>
      Color.lerp(
        tint,
        AppPalette.textPrimary,
        AppPalette.isDark ? 0.05 : 0.30,
      ) ??
      tint;

  /// 玻璃卡片：半透明渐变底 + 顶部高光边 + 深色微弱外发光。
  /// 列表卡（数量少）叠真毛玻璃模糊透出极光；大面积详情卡只用半透明
  /// 降级，避免整屏 BackdropFilter 掉帧。
  Widget _surfaceCard({
    required Widget child,
    EdgeInsetsGeometry? margin,
    EdgeInsetsGeometry? padding,
    double radius = 20,
    bool glassBlur = false,
  }) {
    final card = Container(
      padding: padding,
      decoration: TechPalette.glassCard(radius: radius),
      clipBehavior: Clip.antiAlias,
      child: Material(color: Colors.transparent, child: child),
    );
    return Container(
      margin: margin,
      child: glassBlur
          ? ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: card,
              ),
            )
          : card,
    );
  }

  /// 圆角方形图标块：同类色渐变底 + 细边，比纯色圆形头像更精致。
  Widget _iconTile(IconData icon, Color tint, {double size = 44}) {
    final ink = _iconTint(tint);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.32),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            tint.withValues(alpha: AppPalette.isDark ? 0.30 : 0.26),
            tint.withValues(alpha: AppPalette.isDark ? 0.12 : 0.12),
          ],
        ),
        border: Border.all(color: tint.withValues(alpha: 0.45)),
        boxShadow: [
          BoxShadow(
            color: tint.withValues(alpha: AppPalette.isDark ? 0.30 : 0.16),
            blurRadius: 10,
          ),
        ],
      ),
      child: Icon(icon, size: size * 0.46, color: ink),
    );
  }

  /// 行尾细线箭头。
  Widget _chevron() {
    return Icon(
      Icons.arrow_forward_ios_rounded,
      size: 15,
      color: TechPalette.accentText.withValues(alpha: 0.85),
    );
  }

  @override
  Widget build(BuildContext context) {
    final drillIndex = _drillIndex;
    final subIndex = _subGroupIndex;
    // 抽屉本身是一条 Navigator 路由：子详情页/分组页先拦截返回手势/物理返回键，
    // 逐级退回；只有主列表状态下的返回才真正关掉整个设置抽屉——
    // 三级返回：子详情页 → 分组列表 → 主列表 → 关闭抽屉。
    final atRoot = drillIndex == null;
    return PopScope(
      canPop: atRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !atRoot) _back();
      },
      child: Stack(
        children: [
          const Positioned.fill(child: TechAuroraBackground()),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 320),
            switchInCurve: Curves.easeOutBack,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: Offset(
                    child.key == const ValueKey('list') ? -0.04 : 0.04,
                    0,
                  ),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: atRoot
                ? KeyedSubtree(
                    key: const ValueKey('list'),
                    child: _buildList(context),
                  )
                : (subIndex != null
                      ? KeyedSubtree(
                          key: ValueKey('sub-$drillIndex-$subIndex'),
                          child: _buildSubDetail(context, drillIndex, subIndex),
                        )
                      : KeyedSubtree(
                          key: ValueKey('detail-$drillIndex'),
                          child: _buildDetail(context, drillIndex),
                        )),
          ),
        ],
      ),
    );
  }

  Widget _buildList(BuildContext context) {
    final hits = _hits();
    final query = _query.text.trim();
    return Column(
      key: const ValueKey('list-column'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: TextField(
            key: const Key('mobile-settings-search'),
            controller: _query,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            style: TextStyle(fontSize: 14.5, color: AppPalette.textPrimary),
            decoration: InputDecoration(
              isDense: true,
              hintText: '搜索设置：首框 / 筹码 / 寻优…',
              hintStyle: TextStyle(
                fontSize: 13.5,
                color: AppPalette.textSecondary.withValues(alpha: 0.9),
              ),
              prefixIcon: Padding(
                padding: const EdgeInsets.only(left: 4, right: 2),
                child: Icon(
                  Icons.search_rounded,
                  size: 21,
                  color: AppPalette.textSecondary,
                ),
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 40,
                minHeight: 40,
              ),
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清除搜索',
                      onPressed: () => setState(_query.clear),
                      icon: Icon(
                        Icons.cancel_rounded,
                        size: 18,
                        color: AppPalette.textSecondary,
                      ),
                    ),
              filled: true,
              fillColor: AppPalette.surfaceAlt.withValues(
                alpha: AppPalette.isDark ? 0.38 : 0.6,
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: _hairline),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: _hairline),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: const BorderSide(
                  color: TechPalette.cyan,
                  width: 1.6,
                ),
              ),
            ),
          ),
        ),
        if (query.isNotEmpty && hits.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              '找到 ${hits.length} 个相关分类',
              style: TextStyle(fontSize: 11.5, color: AppPalette.textSecondary),
            ),
          ),
        Expanded(
          child: hits.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(28, 20, 28, 40),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppPalette.surfaceAlt.withValues(
                              alpha: AppPalette.isDark ? 0.35 : 0.55,
                            ),
                          ),
                          child: Icon(
                            Icons.search_off_rounded,
                            size: 26,
                            color: AppPalette.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          '没有找到相关设置',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppPalette.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '没有叫"$query"的设置，试试首框、筹码、寻优、主题。',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.45,
                            color: AppPalette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 20),
                  itemCount: hits.length,
                  itemBuilder: (_, row) {
                    final i = hits[row];
                    final section = widget.sections[i];
                    final tint = _tints[i % _tints.length];
                    return TechStaggerIn(
                      index: row,
                      child: TechPressScale(
                        child: _surfaceCard(
                          glassBlur: true,
                          margin: const EdgeInsets.only(bottom: 10),
                          child: InkWell(
                            splashColor: TechPalette.cyan.withValues(
                              alpha: 0.20,
                            ),
                            highlightColor: Colors.transparent,
                            key: Key('mobile-settings-row-${section.title}'),
                            onTap: () => _drillInto(i),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 74),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  12,
                                  14,
                                  12,
                                ),
                                child: Row(
                                  children: [
                                    _iconTile(section.icon, tint),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            section.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.3,
                                              color: AppPalette.textPrimary,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            section.summary,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              height: 1.25,
                                              color: AppPalette.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    _chevron(),
                                  ],
                                ),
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
    );
  }

  /// 通用页头：圆形返回键 + 分类图标 + 标题（可带副标题）。
  Widget _buildHeader({
    required IconData icon,
    required Color tint,
    required String title,
    String? subtitle,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 16, 10),
      child: Row(
        children: [
          IconButton(
            key: const Key('mobile-settings-back'),
            tooltip: '返回',
            onPressed: _back,
            icon: Icon(
              Icons.arrow_back_rounded,
              size: 20,
              color: AppPalette.textPrimary,
            ),
            style: IconButton.styleFrom(
              fixedSize: const Size(40, 40),
              minimumSize: const Size(40, 40),
              padding: EdgeInsets.zero,
              backgroundColor: AppPalette.surfaceAlt.withValues(
                alpha: AppPalette.isDark ? 0.45 : 0.65,
              ),
              shape: CircleBorder(side: BorderSide(color: _hairline)),
            ),
          ),
          const SizedBox(width: 10),
          _iconTile(icon, tint, size: 38),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.1,
                    color: AppPalette.textPrimary,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.2,
                      color: AppPalette.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 二级页：某分类下的「分组列表」。点分组进入三级子详情页。
  Widget _buildDetail(BuildContext context, int i) {
    final section = widget.sections[i];
    final tint = _tints[i % _tints.length];
    final groups = _groupsOf(i);
    return Column(
      key: const ValueKey('detail-column'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(
          icon: section.icon,
          tint: tint,
          title: section.title,
          subtitle: '${groups.length} 个分组',
        ),
        TechPalette.fadeDivider(),
        if (groups.isEmpty)
          Expanded(
            child: Center(
              child: Text(
                '本分类暂无设置项。',
                style: TextStyle(fontSize: 13, color: AppPalette.textSecondary),
              ),
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: tint.withValues(alpha: AppPalette.isDark ? 0.10 : 0.09),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: tint.withValues(alpha: 0.22)),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.tips_and_updates_outlined,
                    size: 18,
                    color: _iconTint(tint),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      section.summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: AppPalette.textPrimary.withValues(alpha: 0.88),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              key: const Key('mobile-settings-group-scroll'),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
              itemCount: groups.length,
              itemBuilder: (_, g) {
                final group = groups[g];
                return TechStaggerIn(
                  index: g,
                  child: TechPressScale(
                    child: _surfaceCard(
                      glassBlur: true,
                      margin: const EdgeInsets.only(bottom: 10),
                      child: InkWell(
                        splashColor: TechPalette.cyan.withValues(alpha: 0.20),
                        highlightColor: Colors.transparent,
                        key: Key('mobile-settings-group-${section.title}-$g'),
                        onTap: () => _drillSub(g),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 66),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                            child: Row(
                              children: [
                                _iconTile(Icons.tune_rounded, tint, size: 40),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        group.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w700,
                                          color: AppPalette.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${group.items.length} 项设置',
                                        style: TextStyle(
                                          fontFamily: TechPalette.mono,
                                          fontSize: 12,
                                          color: AppPalette.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                _chevron(),
                              ],
                            ),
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
      ],
    );
  }

  /// 三级页：某分组下的具体设置项（原详情页内容）。
  Widget _buildSubDetail(BuildContext context, int i, int g) {
    final section = widget.sections[i];
    final tint = _tints[i % _tints.length];
    final group = _groupsOf(i)[g];
    return Column(
      key: ValueKey('sub-column-$g'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(
          icon: section.icon,
          tint: tint,
          title: group.title,
          subtitle: '${section.title} · ${group.items.length} 项',
        ),
        TechPalette.fadeDivider(),
        Expanded(
          child: SingleChildScrollView(
            key: Key('mobile-settings-sub-scroll-$g'),
            controller: _ctrl(1000 + i * 100 + g),
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 24),
            child: _surfaceCard(
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _spaced(group.items),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
