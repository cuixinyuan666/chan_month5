import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:chan_kline/theme/app_palette.dart';

import '../settings_panel_widgets.dart'
    show SettingsDeskSection, SettingsGroupLabel, SettingsPanelTheme;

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
        if (i > 0) const SizedBox(height: SettingsPanelTheme.fieldGap),
        items[i],
      ],
    ];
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
        child: atRoot
            ? KeyedSubtree(key: const ValueKey('list'), child: _buildList(context))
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

  /// 通用页头：返回按钮 + 分类图标 + 标题（可带副标题）。
  Widget _buildHeader({
    required IconData icon,
    required Color tint,
    required String title,
    String? subtitle,
  }) {
    return Padding(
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
            child: Icon(icon, size: 15, color: tint),
          ),
          const SizedBox(width: 10),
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
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.textPrimary,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: AppPalette.textSecondary,
                    ),
                  ),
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
        Divider(height: 1, color: AppPalette.border.withValues(alpha: 0.6)),
        Expanded(
          child: groups.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    '本分类暂无设置项。',
                    style: TextStyle(fontSize: 13, color: AppPalette.textSecondary),
                  ),
                )
              : ListView.separated(
                  key: const Key('mobile-settings-group-scroll'),
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: groups.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    thickness: 0.6,
                    indent: 72,
                    color: AppPalette.border.withValues(alpha: 0.5),
                  ),
                  itemBuilder: (_, g) {
                    final group = groups[g];
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: Key('mobile-settings-group-${section.title}-$g'),
                        onTap: () => _drillSub(g),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 60),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 18,
                                  backgroundColor: tint.withValues(alpha: 0.16),
                                  child: Icon(
                                    Icons.tune,
                                    size: 18,
                                    color: tint,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        group.title,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: AppPalette.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${group.items.length} 项设置',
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
        Divider(height: 1, color: AppPalette.border.withValues(alpha: 0.6)),
        Expanded(
          child: SingleChildScrollView(
            key: Key('mobile-settings-sub-scroll-$g'),
            controller: _ctrl(1000 + i * 100 + g),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _spaced(group.items),
            ),
          ),
        ),
      ],
    );
  }
}
