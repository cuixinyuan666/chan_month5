import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:chan_kline/theme/app_palette.dart';

import '../settings_panel_widgets.dart' show SettingsDeskSection, SettingsPanelTheme;

/// 安卓设置抽屉的移动端整体导航：主列表 + 抽屉内二级详情页。
///
/// 这是按移动端操作习惯做的整体重构，不是桌面 [SettingsDesk] 的局部换皮：
/// 桌面是「常驻左栏/顶部标签 + 单页长列表平铺」，本组件是系统设置 App 式的
/// 「点一个分类进详情页、详情页左上角返回」两级抽屉导航——触摸操作更符合
/// 安卓用户习惯（大触摸目标、整行可点、滑动返回），信息密度也更克制
/// （一屏只看一类设置，不必在十几屏内容里找路）。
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

  /// null = 主列表；非 null = 正在看该下标分类的详情页。
  int? _drillIndex;

  /// 分类图标底色轮换色板：按序号区分色块，列表一眼可扫；按位置轮换而非
  /// 绑死标题文案，分类增删也不会错位——呼应轮盘的鲜亮青春配色基调。
  static const List<Color> _tints = [
    Color(0xFF2FE6D8), // 薄荷青
    Color(0xFF6C8CFF), // 鸢尾蓝
    Color(0xFFFF9452), // 蜜桃橙
    Color(0xFFFF6FA3), // 樱花粉
    Color(0xFFFFCB4D), // 暖金黄
  ];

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

  ScrollController _ctrl(int i) => _scrolls.putIfAbsent(i, ScrollController.new);

  List<int> _hits() {
    final q = _query.text.trim().toLowerCase();
    if (q.isEmpty) {
      return [for (var i = 0; i < widget.sections.length; i++) i];
    }
    final out = <int>[];
    for (var i = 0; i < widget.sections.length; i++) {
      final s = widget.sections[i];
      final blob =
          '${s.title} ${s.railLabel} ${s.summary} ${s.searchTerms}'.toLowerCase();
      if (blob.contains(q)) out.add(i);
    }
    return out;
  }

  void _drillInto(int i) {
    if (SettingsPanelTheme.androidNative) HapticFeedback.selectionClick();
    widget.onChanged(i);
    setState(() => _drillIndex = i);
  }

  void _back() {
    if (SettingsPanelTheme.androidNative) HapticFeedback.selectionClick();
    setState(() => _drillIndex = null);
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
        if (i > 0) const SizedBox(height: SettingsPanelTheme.fieldGap),
        items[i],
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final drillIndex = _drillIndex;
    // 抽屉本身是一条 Navigator 路由：详情页内先拦截返回手势/物理返回键，
    // 退回主列表；只有主列表状态下的返回才真正关掉整个设置抽屉——
    // 这是系统设置 App 的标准两级返回行为。
    return PopScope(
      canPop: drillIndex == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && drillIndex != null) _back();
      },
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 160),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: Offset(child.key == const ValueKey('list') ? -0.04 : 0.04, 0),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: drillIndex == null
            ? KeyedSubtree(key: const ValueKey('list'), child: _buildList(context))
            : KeyedSubtree(
                key: ValueKey('detail-$drillIndex'),
                child: _buildDetail(context, drillIndex),
              ),
      ),
    );
  }

  Widget _buildList(BuildContext context) {
    final hits = _hits();
    return Column(
      key: const ValueKey('list-column'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: TextField(
            key: const Key('mobile-settings-search'),
            controller: _query,
            onChanged: (_) => setState(() {}),
            style: TextStyle(fontSize: 14, color: AppPalette.textPrimary),
            decoration: InputDecoration(
              isDense: true,
              hintText: '搜索设置：首框 / 筹码 / 寻优…',
              hintStyle: TextStyle(fontSize: 13, color: AppPalette.textSecondary),
              prefixIcon: Icon(Icons.search, size: 20, color: AppPalette.textSecondary),
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清除搜索',
                      onPressed: () => setState(_query.clear),
                      icon: Icon(Icons.close, size: 16, color: AppPalette.textSecondary),
                    ),
              filled: true,
              fillColor: AppPalette.surfaceAlt.withValues(
                alpha: AppPalette.isDark ? 0.45 : 0.9,
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: BorderSide(color: AppPalette.accent, width: 1.4),
              ),
            ),
          ),
        ),
        Expanded(
          child: hits.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    '没有叫"${_query.text.trim()}"的设置，试试首框、筹码、寻优、主题。',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: AppPalette.textSecondary,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: hits.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    thickness: 0.6,
                    indent: 72,
                    color: AppPalette.border.withValues(alpha: 0.5),
                  ),
                  itemBuilder: (_, row) {
                    final i = hits[row];
                    final section = widget.sections[i];
                    final tint = _tints[i % _tints.length];
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: Key('mobile-settings-row-${section.title}'),
                        onTap: () => _drillInto(i),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 68),
                          child: Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 20,
                                  backgroundColor: tint.withValues(alpha: 0.18),
                                  child: Icon(section.icon, size: 20, color: tint),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        section.title,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: AppPalette.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        section.summary,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: AppPalette.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right,
                                  size: 20,
                                  color: AppPalette.textSecondary,
                                ),
                              ],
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

  Widget _buildDetail(BuildContext context, int i) {
    final section = widget.sections[i];
    final tint = _tints[i % _tints.length];
    return Column(
      key: const ValueKey('detail-column'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 16, 10),
          child: Row(
            children: [
              SizedBox(
                width: 48,
                height: 48,
                child: IconButton(
                  key: const Key('mobile-settings-back'),
                  tooltip: '返回',
                  onPressed: _back,
                  icon: Icon(Icons.arrow_back, color: AppPalette.textSecondary),
                ),
              ),
              CircleAvatar(
                radius: 15,
                backgroundColor: tint.withValues(alpha: 0.18),
                child: Icon(section.icon, size: 15, color: tint),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  section.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: AppPalette.border.withValues(alpha: 0.6)),
        Expanded(
          child: SingleChildScrollView(
            key: const Key('mobile-settings-detail-scroll'),
            controller: _ctrl(i),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _spaced(section.children),
            ),
          ),
        ),
      ],
    );
  }
}
